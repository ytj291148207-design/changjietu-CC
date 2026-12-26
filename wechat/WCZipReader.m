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
