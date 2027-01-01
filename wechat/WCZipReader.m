#import "WCZipReader.h"
#import <zlib.h>
#import <string.h>

static uint16_t WCRd16(const uint8_t *p) {
    return (uint16_t)((uint8_t)p[0] | ((uint8_t)p[1] << 8));
}
static uint32_t WCRd32(const uint8_t *p) {
    return (uint32_t)((uint8_t)p[0] | ((uint8_t)p[1] << 8) | ((uint8_t)p[2] << 16) | ((uint8_t)p[3] << 24));
}
static NSError *WCZipError(NSString *message) {
    return [NSError errorWithDomain:@"ScrollshotCCWeChat.Zip" code:1
                           userInfo:@{ NSLocalizedDescriptionKey: message ?: @"解压失败" }];
}

BOOL WCUnzipFile(NSString *zipPath, NSString *destination, NSError **error) {
    NSData *data = [NSData dataWithContentsOfFile:zipPath];
    if (data.length < 22) {
        if (error) *error = WCZipError(@"不是有效的 zip 文件");
        return NO;
    }
    const uint8_t *bytes = data.bytes;
    NSUInteger len = data.length;

    // Locate the End Of Central Directory record (scan backward, max comment 64K).
    NSInteger eocd = -1;
    NSUInteger lowest = len > 65557 ? len - 65557 : 0;
    for (NSInteger i = (NSInteger)len - 22; i >= (NSInteger)lowest; i--) {
        if (WCRd32(bytes + i) == 0x06054b50) { eocd = i; break; }
    }
    if (eocd < 0) {
        if (error) *error = WCZipError(@"找不到 zip 目录记录");
        return NO;
    }
    uint16_t total = WCRd16(bytes + eocd + 10);
    uint32_t cdOffset = WCRd32(bytes + eocd + 16);
    if ((NSUInteger)cdOffset >= len) {
        if (error) *error = WCZipError(@"zip 目录偏移无效");
        return NO;
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm createDirectoryAtPath:destination withIntermediateDirectories:YES attributes:nil error:error]) return NO;

    NSUInteger p = cdOffset;
    NSUInteger extracted = 0;
    for (uint16_t i = 0; i < total; i++) {
        if (p + 46 > len || WCRd32(bytes + p) != 0x02014b50) break;
        uint16_t method = WCRd16(bytes + p + 10);
        uint32_t compSize = WCRd32(bytes + p + 20);
        uint32_t uncompSize = WCRd32(bytes + p + 24);
        uint16_t nameLen = WCRd16(bytes + p + 28);
        uint16_t extraLen = WCRd16(bytes + p + 30);
        uint16_t commentLen = WCRd16(bytes + p + 32);
        uint32_t localOffset = WCRd32(bytes + p + 42);
        if (p + 46 + nameLen > len) break;
        NSString *name = [[NSString alloc] initWithBytes:bytes + p + 46 length:nameLen encoding:NSUTF8StringEncoding];
        p += 46 + nameLen + extraLen + commentLen;
        if (name.length == 0) continue;
        // Reject absolute paths and parent traversal.
        if ([name hasPrefix:@"/"] || [name rangeOfString:@".."].location != NSNotFound) continue;
        NSString *outPath = [destination stringByAppendingPathComponent:name];
        if ([name hasSuffix:@"/"]) {
            [fm createDirectoryAtPath:outPath withIntermediateDirectories:YES attributes:nil error:NULL];
            continue;
        }
        if ((NSUInteger)localOffset + 30 > len || WCRd32(bytes + localOffset) != 0x04034b50) continue;
        uint16_t lNameLen = WCRd16(bytes + localOffset + 26);
        uint16_t lExtraLen = WCRd16(bytes + localOffset + 28);
        NSUInteger dataStart = (NSUInteger)localOffset + 30 + lNameLen + lExtraLen;
        if (dataStart + compSize > len) continue;
        const uint8_t *src = bytes + dataStart;
        NSData *outData = nil;
        if (method == 0) {
            outData = [NSData dataWithBytes:src length:compSize];
        } else if (method == 8) {
            if (uncompSize == 0) {
                outData = [NSData data];
            } else {
                NSMutableData *out = [NSMutableData dataWithLength:uncompSize];
                if (!out) continue;
                z_stream strm;
                memset(&strm, 0, sizeof(strm));
                strm.next_in = (Bytef *)src;
                strm.avail_in = compSize;
                strm.next_out = (Bytef *)out.mutableBytes;
                strm.avail_out = uncompSize;
                if (inflateInit2(&strm, -15) != Z_OK) continue;
                int rc = inflate(&strm, Z_FINISH);
                inflateEnd(&strm);
                if (rc != Z_STREAM_END && rc != Z_OK) continue;
                outData = out;
            }
        } else {
            continue; // unsupported compression method
        }
        NSString *dir = [outPath stringByDeletingLastPathComponent];
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        if ([outData writeToFile:outPath atomically:YES]) extracted++;
    }
    if (extracted == 0) {
        if (error) *error = WCZipError(@"压缩包为空或格式不受支持");
        return NO;
    }
    return YES;
}

#pragma mark - deb (ar + tar) extraction

#import <compression.h>

// Inflate a whole gzip stream (zlib windowBits 31) in chunks.
static NSData *WCGunzipData(const uint8_t *src, NSUInteger srcLen) {
    NSMutableData *out = [NSMutableData dataWithCapacity:srcLen * 3];
    z_stream strm;
    memset(&strm, 0, sizeof(strm));
    strm.next_in = (Bytef *)src;
    strm.avail_in = (uInt)srcLen;
    if (inflateInit2(&strm, 31) != Z_OK) return nil;
    uint8_t chunk[65536];
    int rc = Z_OK;
    while (rc == Z_OK) {
        strm.next_out = chunk;
        strm.avail_out = sizeof(chunk);
        rc = inflate(&strm, Z_NO_FLUSH);
        NSUInteger produced = sizeof(chunk) - strm.avail_out;
        if (produced) [out appendBytes:chunk length:produced];
        if (out.length > 512 * 1024 * 1024) { inflateEnd(&strm); return nil; }
    }
    inflateEnd(&strm);
    return rc == Z_STREAM_END ? out : nil;
}

// Decode an xz/lzma stream via the system Compression framework.
static NSData *WCLzmaDecodeData(const uint8_t *src, NSUInteger srcLen) {
    NSMutableData *out = [NSMutableData dataWithCapacity:srcLen * 3];
    compression_stream stream;
    memset(&stream, 0, sizeof(stream));
    if (compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_LZMA) != COMPRESSION_STATUS_OK)
        return nil;
    stream.src_ptr = src;
    stream.src_size = srcLen;
    uint8_t chunk[65536];
    compression_status status = COMPRESSION_STATUS_OK;
    while (status == COMPRESSION_STATUS_OK) {
        stream.dst_ptr = chunk;
        stream.dst_size = sizeof(chunk);
        status = compression_stream_process(&stream, COMPRESSION_STREAM_FINALIZE);
        NSUInteger produced = sizeof(chunk) - stream.dst_size;
        if (produced) [out appendBytes:chunk length:produced];
        if (out.length > 512 * 1024 * 1024) { compression_stream_destroy(&stream); return nil; }
    }
    compression_stream_destroy(&stream);
    return status == COMPRESSION_STATUS_END ? out : nil;
}

static uint64_t WCTarOctal(const uint8_t *p, NSUInteger len) {
    uint64_t value = 0;
    for (NSUInteger i = 0; i < len; i++) {
        uint8_t c = p[i];
        if (c < '0' || c > '7') {
            if (value == 0 && (c == ' ' || c == 0)) continue;
            break;
        }
        value = value * 8 + (uint64_t)(c - '0');
    }
    return value;
}

static NSString *WCTarFieldString(const uint8_t *p, NSUInteger len) {
    NSUInteger n = 0;
    while (n < len && p[n]) n++;
    return [[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding] ?: @"";
}

// Extract a tar archive (ustar + GNU longname + pax path) into destination.
// Regular files and directories only; absolute paths and traversal rejected.
static BOOL WCExtractTarData(NSData *tar, NSString *destination, NSError **error) {
    const uint8_t *bytes = tar.bytes;
    NSUInteger len = tar.length;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm createDirectoryAtPath:destination withIntermediateDirectories:YES attributes:nil error:error])
        return NO;
    NSUInteger extracted = 0;
    uint64_t totalBytes = 0;
    NSString *pendingLongName = nil;
    NSUInteger offset = 0;
    while (offset + 512 <= len) {
        const uint8_t *header = bytes + offset;
        BOOL empty = YES;
        for (int i = 0; i < 512; i++) if (header[i]) { empty = NO; break; }
        if (empty) break;
        NSString *name = WCTarFieldString(header, 100);
        NSString *prefix = WCTarFieldString(header + 345, 155);
        if (prefix.length) name = [NSString stringWithFormat:@"%@/%@", prefix, name];
        uint64_t size = WCTarOctal(header + 124, 12);
        char type = (char)header[156];
        offset += 512;
        if (offset + size > len) break;
        const uint8_t *payload = bytes + offset;
        offset += (NSUInteger)((size + 511) / 512) * 512;
        if (type == 'L') { // GNU longname
            pendingLongName = WCTarFieldString(payload, (NSUInteger)size);
            continue;
        }
        if (type == 'x' || type == 'g') { // pax extended header: look for path=
            NSString *text = [[NSString alloc] initWithBytes:payload length:(NSUInteger)size
                                                    encoding:NSUTF8StringEncoding];
            for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
                NSRange eq = [line rangeOfString:@" path="];
                if (eq.location != NSNotFound)
                    pendingLongName = [line substringFromIndex:eq.location + eq.length];
            }
            continue;
        }
        if (pendingLongName.length) { name = pendingLongName; pendingLongName = nil; }
        while ([name hasPrefix:@"./"]) name = [name substringFromIndex:2];
        if (!name.length || [name hasPrefix:@"/"] ||
            [name rangeOfString:@".."].location != NSNotFound) continue;
        NSString *outPath = [destination stringByAppendingPathComponent:name];
        if (type == '5' || [name hasSuffix:@"/"]) {
            [fm createDirectoryAtPath:outPath withIntermediateDirectories:YES attributes:nil error:NULL];
            continue;
        }
        if (type != '0' && type != 0) continue; // links/devices/etc. skipped
        if (size > 256 * 1024 * 1024) continue;
        totalBytes += size;
        if (totalBytes > 512 * 1024 * 1024) {
            if (error) *error = WCZipError(@"素材包解压后过大");
            return NO;
        }
        [fm createDirectoryAtPath:outPath.stringByDeletingLastPathComponent
      withIntermediateDirectories:YES attributes:nil error:NULL];
        NSData *data = [NSData dataWithBytes:payload length:(NSUInteger)size];
        if ([data writeToFile:outPath atomically:YES]) extracted++;
    }
    if (extracted == 0) {
        if (error) *error = WCZipError(@"deb 里没有可解出的文件");
        return NO;
    }
    return YES;
}

BOOL WCExtractDebFile(NSString *debPath, NSString *destination, NSError **error) {
    NSData *data = [NSData dataWithContentsOfFile:debPath];
    const uint8_t *bytes = data.bytes;
    NSUInteger len = data.length;
    if (len < 8 || memcmp(bytes, "!<arch>\n", 8) != 0) {
        if (error) *error = WCZipError(@"不是有效的 deb 文件");
        return NO;
    }
    // Walk the ar members and pick data.tar.* (the payload).
    NSString *payloadName = nil;
    NSUInteger payloadOffset = 0, payloadSize = 0;
    NSUInteger offset = 8;
    while (offset + 60 <= len) {
        const uint8_t *header = bytes + offset;
        if (header[58] != '`' || header[59] != '\n') break;
        NSString *name = [WCTarFieldString(header, 16)
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        uint64_t size = 0;
        for (int i = 48; i < 58; i++) {
            uint8_t c = header[i];
            if (c >= '0' && c <= '9') size = size * 10 + (uint64_t)(c - '0');
        }
        NSUInteger bodyOffset = offset + 60;
        NSUInteger nameSkip = 0;
        if ([name hasPrefix:@"#1/"]) { // BSD long name stored at body start
            nameSkip = (NSUInteger)[[name substringFromIndex:3] integerValue];
            if (bodyOffset + nameSkip <= len)
                name = WCTarFieldString(bytes + bodyOffset, nameSkip);
        }
        if ([name hasSuffix:@"/"]) name = [name substringToIndex:name.length - 1];
        if ([name hasPrefix:@"data.tar"]) {
            payloadName = name;
            payloadOffset = bodyOffset + nameSkip;
            payloadSize = (NSUInteger)size - nameSkip;
            break;
        }
        offset = bodyOffset + (NSUInteger)size + ((size & 1) ? 1 : 0);
    }
    if (!payloadName || payloadOffset + payloadSize > len) {
        if (error) *error = WCZipError(@"deb 里找不到 data.tar 素材数据");
        return NO;
    }
    const uint8_t *payload = bytes + payloadOffset;
    NSData *tar = nil;
    if ([payloadName isEqualToString:@"data.tar"]) {
        tar = [NSData dataWithBytes:payload length:payloadSize];
    } else if ([payloadName hasSuffix:@".gz"]) {
        tar = WCGunzipData(payload, payloadSize);
    } else if ([payloadName hasSuffix:@".xz"] || [payloadName hasSuffix:@".lzma"]) {
        tar = WCLzmaDecodeData(payload, payloadSize);
    } else {
        if (error) *error = WCZipError([NSString stringWithFormat:
            @"暂不支持 %@ 压缩的 deb，请用 gzip/xz/lzma 压缩的素材包 deb 或 zip", payloadName]);
        return NO;
    }
    if (!tar) {
        if (error) *error = WCZipError(@"deb 素材数据解压失败");
        return NO;
    }
    return WCExtractTarData(tar, destination, error);
}
