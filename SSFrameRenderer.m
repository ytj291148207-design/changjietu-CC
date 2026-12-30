#import "SSFrameRenderer.h"
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>

static NSString *const kSSMockupDir = @"Mockups";

static NSString *SSMockupRoot(void) {
    static NSString *root = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray<NSString *> *dirs = [NSMutableArray array];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSArray<NSString *> *classNames = @[@"PicsewCC", @"PCWSettingsController"];
        for (NSString *name in classNames) {
            Class cls = NSClassFromString(name);
            if (!cls) continue;   // class not loaded in this process
            NSString *bundlePath = [NSBundle bundleForClass:cls].bundlePath;
            if (bundlePath.length == 0) continue;
            // Legacy layout (1.1.2): Mockups shipped inside the bundle.
            [dirs addObject:[bundlePath stringByAppendingPathComponent:kSSMockupDir]];
            // Resource pack layout: <jbroot>/Library/Application Support/ScrollshotCC/Mockups
            NSRange cc = [bundlePath rangeOfString:@"/Library/ControlCenter/Bundles/"];
            NSRange prefs = [bundlePath rangeOfString:@"/Library/PreferenceBundles/"];
            NSRange marker = cc.location != NSNotFound ? cc : prefs;
            if (marker.location != NSNotFound) {
                NSString *jbroot = [bundlePath substringToIndex:marker.location];
                [dirs addObject:[jbroot stringByAppendingPathComponent:@"Library/Application Support/ScrollshotCC/Mockups"]];
            }
        }
        NSString *mainRes = [NSBundle mainBundle].resourcePath;
        if (mainRes.length) [dirs addObject:[mainRes stringByAppendingPathComponent:kSSMockupDir]];
        // roothide randomized jbroot directories.
        NSArray<NSString *> *parents = @[ @"/var/containers/Bundle/Application", @"/private/var/containers/Bundle/Application" ];
        for (NSString *parent in parents) {
            NSArray<NSString *> *entries = [fm contentsOfDirectoryAtPath:parent error:nil];
            for (NSString *entry in entries) {
                if (![entry hasPrefix:@".jbroot"]) continue;
                NSString *base = [parent stringByAppendingPathComponent:entry];
                [dirs addObject:[base stringByAppendingPathComponent:@"Library/Application Support/ScrollshotCC/Mockups"]];
            }
        }
        // 偏好目录缓存副本：素材包 deb 重装/卸载间隙也能用，重装不丢。
        [dirs addObject:@"/var/mobile/Library/Preferences/ScrollshotCC/Mockups"];
        [dirs addObjectsFromArray:@[
            @"/var/jb/Library/Application Support/ScrollshotCC/Mockups",
            @"/Library/Application Support/ScrollshotCC/Mockups"
        ]];
        for (NSString *dir in dirs) {
            if ([fm fileExistsAtPath:[dir stringByAppendingPathComponent:@"manifest.json"]]) {
                root = dir;
                break;
            }
        }
    });
    return root;
}

BOOL SSMockupPackInstalled(void) {
    return SSMockupRoot().length > 0;
}

static NSDictionary *SSManifest(void) {
    static NSDictionary *manifest = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *root = SSMockupRoot();
        NSString *path = root.length ? [root stringByAppendingPathComponent:@"manifest.json"] : nil;
        NSData *data = path ? [NSData dataWithContentsOfFile:path] : nil;
        id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        manifest = [json isKindOfClass:[NSDictionary class]] ? json : @{};
    });
    return manifest;
}

NSArray<NSDictionary *> *SSMockupList(void) {
    static NSArray *list = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *manifest = SSManifest();
        NSMutableArray *items = [NSMutableArray arrayWithCapacity:manifest.count];
        for (NSString *key in manifest) {
            NSMutableDictionary *item = [manifest[key] mutableCopy];
            item[@"file"] = key;
            [items addObject:item];
        }
        [items sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            NSInteger fa = [a[@"family"] isEqualToString:@"iPhone"] ? 0 : ([a[@"family"] isEqualToString:@"iPad"] ? 1 : 2);
            NSInteger fb = [b[@"family"] isEqualToString:@"iPhone"] ? 0 : ([b[@"family"] isEqualToString:@"iPad"] ? 1 : 2);
            if (fa != fb) return fa < fb ? NSOrderedAscending : NSOrderedDescending;
            NSComparisonResult r = [a[@"model"] compare:b[@"model"] options:NSNumericSearch];
            if (r != NSOrderedSame) return r;
            return [a[@"color"] compare:b[@"color"]];
        }];
        list = items;
    });
    return list;
}

NSString *SSMockupDisplayName(NSDictionary *item) {
    NSString *model = item[@"model"] ?: @"";
    NSString *color = item[@"color"] ?: @"";
    return color.length ? [NSString stringWithFormat:@"%@ · %@", model, color] : model;
}

static NSCache *SSFrameCache(void) {
    static NSCache *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 6;
    });
    return cache;
}

UIImage *SSMockupThumbnail(NSString *fileName) {
    if (fileName.length == 0) return nil;
    static NSCache *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 220;
    });
    UIImage *cached = [cache objectForKey:fileName];
    if (cached) return cached;
    NSString *root = SSMockupRoot();
    NSString *path = root.length ? [[root stringByAppendingPathComponent:@"thumbs"] stringByAppendingPathComponent:fileName] : nil;
    UIImage *img = path ? [UIImage imageWithContentsOfFile:path] : nil;
    if (img) [cache setObject:img forKey:fileName];
    return img;
}

static UIImage *SSMockupFrame(NSString *fileName) {
    UIImage *cached = [SSFrameCache() objectForKey:fileName];
    if (cached) return cached;
    NSString *root = SSMockupRoot();
    NSString *path = root.length ? [root stringByAppendingPathComponent:fileName] : nil;
    UIImage *img = path ? [UIImage imageWithContentsOfFile:path] : nil;
    if (img) [SSFrameCache() setObject:img forKey:fileName];
    return img;
}

static CGImageRef SSCrop(CGImageRef image, CGRect rect) {
    return CGImageCreateWithImageInRect(image, rect);
}

#pragma mark - 透明通道蒙版（方壳满屏 / 圆壳跟壳）

// 壳图 PNG 的屏幕开口是透明的，机身轮廓外也是透明的，单看 alpha 分不清；
// 从屏幕中心在 manifest 屏幕矩形内对 alpha<128 做连通域填充，填到的才是
// 真开口（刘海/灵动岛不透明，自然被排除）。擦除蒙版 alpha：开口内 = 壳图
// alpha（抗锯齿边缘半透保留），开口外一律 255。合成时原图先方框满屏画进
// 屏幕区，再用蒙版 destination-out 擦掉开口外部分，最后壳图盖上——方壳
// 开口是方的就满屏，圆壳开口是圆的就跟壳，不再猜圆角半径、不用滑杆。
// 蒙版按素材缓存内存 + 偏好目录落盘，重装插件不丢、不重算；素材文件
// 大小/mtime 变了自动换新缓存并清同壳旧缓存。
static NSString *SSMaskCacheDirectory(void) {
    static NSString *dir = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSArray<NSString *> *candidates = @[@"/var/mobile/Library/Preferences/ScrollshotCC/MaskCache"];
        for (NSString *candidate in candidates) {
            if ([fm createDirectoryAtPath:candidate withIntermediateDirectories:YES attributes:nil error:NULL] ||
                [fm fileExistsAtPath:candidate]) {
                dir = candidate;
                break;
            }
        }
    });
    return dir;
}

static NSCache *SSMaskCache(void) {
    static NSCache *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 4;
    });
    return cache;
}

static NSString *SSMaskCacheKey(NSString *fileName, NSString *framePath, size_t w, size_t h) {
    NSDictionary *attrs = framePath.length
        ? [[NSFileManager defaultManager] attributesOfItemAtPath:framePath error:nil] : nil;
    unsigned long long size = [attrs[NSFileSize] unsignedLongLongValue];
    long long mtime = (long long)[attrs[NSFileModificationDate] timeIntervalSince1970];
    NSString *base = [[fileName lastPathComponent] stringByDeletingPathExtension];
    NSMutableString *safe = [NSMutableString string];
    for (NSUInteger i = 0; i < base.length; i++) {
        unichar c = [base characterAtIndex:i];
        BOOL ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                  (c >= '0' && c <= '9') || c == '-' || c == '_';
        [safe appendFormat:@"%C", (unichar)(ok ? c : '_')];
    }
    return [NSString stringWithFormat:@"%@__%lux%lu_%llu_%lld", safe,
            (unsigned long)w, (unsigned long)h, size, mtime];
}

// 生成擦除蒙版（与壳图同尺寸，黑 + alpha）。开口连通域太小（壳图无透明
// 开口/开口被半透玻璃盖住 alpha>=128）时返回 NULL，调用方回退方框满屏、
// 靠壳图覆盖边框，不猜半径。
static CGImageRef SSCreateEraseMask(CGImageRef frame, int x0, int y0, int x1, int y1) {
    size_t W = CGImageGetWidth(frame), H = CGImageGetHeight(frame);
    if (!W || !H || x1 <= x0 || y1 <= y0 ||
        x0 < 0 || y0 < 0 || x1 > (int)W || y1 > (int)H) return NULL;
    size_t screenArea = (size_t)(x1 - x0) * (size_t)(y1 - y0);
    uint8_t *buf = calloc(W * H * 4, 1);
    uint8_t *visited = calloc(W * H, 1);
    uint32_t *stack = malloc(screenArea * sizeof(uint32_t));
    if (!buf || !visited || !stack) {
        free(buf); free(visited); free(stack);
        return NULL;
    }
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(buf, W, H, 8, W * 4, cs,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!ctx) { free(buf); free(visited); free(stack); return NULL; }
    // bitmap buffer 首行 = 壳图顶行（与旧实测代码同一约定，不翻转）。
    CGContextDrawImage(ctx, CGRectMake(0, 0, (CGFloat)W, (CGFloat)H), frame);
    CGContextRelease(ctx);

    int seedX = (x0 + x1) / 2, seedY = (y0 + y1) / 2;
    if (buf[((size_t)seedY * W + (size_t)seedX) * 4 + 3] >= 128) {
        seedX = -1;
        int midY = (y0 + y1) / 2, midX = (x0 + x1) / 2;
        for (int x = x0; x < x1 && seedX < 0; x++)
            if (buf[((size_t)midY * W + (size_t)x) * 4 + 3] < 128) { seedX = x; seedY = midY; }
        for (int y = y0; y < y1 && seedX < 0; y++)
            if (buf[((size_t)y * W + (size_t)midX) * 4 + 3] < 128) { seedX = midX; seedY = y; }
        if (seedX < 0) { free(buf); free(visited); free(stack); return NULL; }
    }
    size_t sp = 0, count = 0;
    size_t seed = (size_t)seedY * W + (size_t)seedX;
    visited[seed] = 1;
    stack[sp++] = (uint32_t)seed;
    while (sp > 0) {
        size_t idx = stack[--sp];
        count++;
        long x = (long)(idx % W), y = (long)(idx / W);
        const long dx[4] = {1, -1, 0, 0}, dy[4] = {0, 0, 1, -1};
        for (int i = 0; i < 4; i++) {
            long nx = x + dx[i], ny = y + dy[i];
            // 只在屏幕矩形内填充：轮廓外透明区永远填不到，不会漏角。
            if (nx < x0 || nx >= x1 || ny < y0 || ny >= y1) continue;
            size_t n = (size_t)ny * W + (size_t)nx;
            if (visited[n] || buf[n * 4 + 3] >= 128) continue;
            visited[n] = 1;
            stack[sp++] = (uint32_t)n;
        }
    }
    free(stack);
    if (count < screenArea / 5) { free(buf); free(visited); return NULL; }
    for (size_t i = 0; i < W * H; i++) {
        uint8_t a = buf[i * 4 + 3];
        buf[i * 4] = 0; buf[i * 4 + 1] = 0; buf[i * 4 + 2] = 0;
        buf[i * 4 + 3] = visited[i] ? a : 255;
    }
    free(visited);
    cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef outCtx = CGBitmapContextCreate(buf, W, H, 8, W * 4, cs,
                                                kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!outCtx) { free(buf); return NULL; }
    CGImageRef mask = CGBitmapContextCreateImage(outCtx);
    CGContextRelease(outCtx);
    free(buf);
    return mask;
}

static UIImage *SSMockupEraseMask(NSString *fileName, CGImageRef frame,
                                  int x0, int y0, int x1, int y1) {
    if (!frame || fileName.length == 0) return nil;
    size_t W = CGImageGetWidth(frame), H = CGImageGetHeight(frame);
    NSString *root = SSMockupRoot();
    NSString *framePath = root.length ? [root stringByAppendingPathComponent:fileName] : nil;
    NSString *key = SSMaskCacheKey(fileName, framePath, W, H);
    UIImage *cached = [SSMaskCache() objectForKey:key];
    if (cached) return cached;
    NSString *dir = SSMaskCacheDirectory();
    NSString *path = dir.length
        ? [[dir stringByAppendingPathComponent:key] stringByAppendingPathExtension:@"png"] : nil;
    UIImage *img = path ? [UIImage imageWithContentsOfFile:path] : nil;
    if (img && (size_t)CGImageGetWidth(img.CGImage) == W &&
        (size_t)CGImageGetHeight(img.CGImage) == H) {
        [SSMaskCache() setObject:img forKey:key];
        return img;
    }
    CGImageRef mask = SSCreateEraseMask(frame, x0, y0, x1, y1);
    if (!mask) return nil;
    img = [UIImage imageWithCGImage:mask scale:1.0 orientation:UIImageOrientationUp];
    CGImageRelease(mask);
    if (!img) return nil;
    [SSMaskCache() setObject:img forKey:key];
    if (path) {
        NSData *png = UIImagePNGRepresentation(img);
        if (png && [png writeToFile:path atomically:YES]) {
            // 清同壳旧缓存（素材更新后大小/mtime 变了留下的）。
            NSFileManager *fm = [NSFileManager defaultManager];
            NSString *prefix = [[key componentsSeparatedByString:@"__"] firstObject];
            prefix = [prefix stringByAppendingString:@"__"];
            for (NSString *name in [fm contentsOfDirectoryAtPath:dir error:nil]) {
                if ([name hasPrefix:prefix] &&
                    ![name isEqualToString:[path lastPathComponent]])
                    [fm removeItemAtPath:[dir stringByAppendingPathComponent:name] error:nil];
            }
        }
    }
    return img;
}

// 全图合成（raw bitmap，左下原点）：蒙版块 destination-out 擦原图。
static void SSEraseWithMaskPiece(CGContextRef ctx, CGImageRef mask,
                                 CGRect srcRect, CGRect dstRect) {
    if (!mask || srcRect.size.width < 1 || srcRect.size.height < 1 ||
        dstRect.size.width < 1 || dstRect.size.height < 1) return;
    CGImageRef piece = SSCrop(mask, srcRect);
    if (!piece) return;
    CGContextSaveGState(ctx);
    CGContextSetBlendMode(ctx, kCGBlendModeDestinationOut);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, dstRect, piece);
    CGContextRestoreGState(ctx);
    CGImageRelease(piece);
}

// 预览合成（UIKit 左上原点）：同上，走 UIImage 绘制防翻转。
static void SSErasePreviewPiece(CGContextRef cg, CGImageRef mask,
                                CGRect srcRect, CGRect dstRect) {
    if (!mask || srcRect.size.width < 1 || srcRect.size.height < 1 ||
        dstRect.size.width < 1 || dstRect.size.height < 1) return;
    CGImageRef piece = SSCrop(mask, srcRect);
    if (!piece) return;
    CGContextSaveGState(cg);
    CGContextSetInterpolationQuality(cg, kCGInterpolationHigh);
    // 必须用带 blendMode 的绘制：普通 drawInRect: 忽略上下文混合模式、
    // 按 normal 画，黑+alpha255 的蒙版会被直接涂成黑色矩形（壳外发黑，
    // 初次预览黑、编辑返回走全图缩放才透明就是这个原因）。
    [[UIImage imageWithCGImage:piece scale:1.0 orientation:UIImageOrientationUp]
        drawInRect:dstRect blendMode:kCGBlendModeDestinationOut alpha:1.0];
    CGContextRestoreGState(cg);
    CGImageRelease(piece);
}
UIImage *SSApplyMockupFrame(UIImage *screenshot, NSString *fileName) {
    if (!screenshot || fileName.length == 0) return screenshot;
    NSDictionary *item = SSManifest()[fileName];
    if (![item isKindOfClass:[NSDictionary class]]) return screenshot;
    UIImage *frameImage = SSMockupFrame(fileName);
    if (!frameImage) return screenshot;
    CGImageRef frame = frameImage.CGImage;
    if (!frame) return screenshot;

    NSArray *sizeArr = item[@"size"], *screenArr = item[@"screen"];
    if (sizeArr.count != 2 || screenArr.count != 4) return screenshot;
    int W = [sizeArr[0] intValue], H = [sizeArr[1] intValue];
    int x0 = [screenArr[0] intValue], y0 = [screenArr[1] intValue];
    int x1 = [screenArr[2] intValue], y1 = [screenArr[3] intValue];
    int screenW = x1 - x0, screenH = y1 - y0;
    if (W <= 0 || H <= 0 || screenW <= 0 || screenH <= 0) return screenshot;

    CGImageRef shot = screenshot.CGImage;
    if (!shot) return screenshot;
    CGFloat shotW = CGImageGetWidth(shot), shotH = CGImageGetHeight(shot);
    if (shotW < 1 || shotH < 1) return screenshot;

    CGFloat scale = (CGFloat)screenW / shotW;
    NSInteger longH = (NSInteger)lrint(shotH * scale);
    NSInteger outH = y0 + longH + (H - y1);
    if (outH <= 0) return screenshot;

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, (size_t)W, (size_t)outH, 8, (size_t)W * 4, cs,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!ctx) return screenshot;

    // CoreGraphics bitmap context: origin bottom-left, y grows upward.
    // Layout is computed in top-left output coordinates and converted:
    //   frame rows 0..topCut          -> static top band (rounded corners + notch)
    //   frame rows topCut..bottomCut  -> rail strip vertically stretched
    //   frame rows bottomCut..H       -> static bottom band (rounded corners)
    NSInteger topCut = item[@"topCut"] ? [item[@"topCut"] integerValue] : y0;
    NSInteger bottomCut = item[@"bottomCut"] ? [item[@"bottomCut"] integerValue] : y1;
    if (topCut < y0 || topCut > y1) topCut = y0;
    if (bottomCut < topCut || bottomCut > y1) bottomCut = y1;

    // Picsew device frames have transparent corner/screen cut-outs. Keep the
    // output transparent outside the device silhouette instead of filling white.
    CGContextClearRect(ctx, CGRectMake(0, 0, W, outH));
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);

    CGFloat footH = (CGFloat)(H - y1);
    // 1. 原图方框满屏画进屏幕区，再用透明通道蒙版擦掉开口外（方壳满屏、
    // 圆壳跟壳）；蒙版拿不到时只方框满屏，靠壳图盖边框，不猜圆角。
    UIImage *maskImage = SSMockupEraseMask(fileName, frame, x0, y0, x1, y1);
    CGImageRef mask = maskImage.CGImage;
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, CGRectMake(x0, footH, screenW, longH));
    CGContextDrawImage(ctx, CGRectMake(x0, footH, screenW, longH), shot);
    CGContextRestoreGState(ctx);

    // 2. Side rails: stretch a clean straight strip from the frame's middle.
    NSInteger stripY = item[@"stripY"] ? [item[@"stripY"] integerValue] : (topCut + bottomCut) / 2;
    if (stripY < topCut || stripY + 12 > bottomCut) stripY = MAX(topCut, (topCut + bottomCut) / 2 - 6);
    NSInteger stripH = MIN(12, bottomCut - stripY);
    if (stripH < 2) stripH = 2;
    NSInteger railTopY = (NSInteger)(outH - (H - bottomCut)); // top-left coord of bottom band
    NSInteger railL = railTopY - topCut;
    if (railL > 0) {
        SSEraseWithMaskPiece(ctx, mask, CGRectMake(0, stripY, W, stripH),
                             CGRectMake(0, (CGFloat)(H - bottomCut), W, (CGFloat)railL));
        CGImageRef rails = SSCrop(frame, CGRectMake(0, stripY, W, stripH));
        CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);
        CGContextDrawImage(ctx, CGRectMake(0, (CGFloat)(H - bottomCut), W, (CGFloat)railL), rails);
        CGImageRelease(rails);
        CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    }

    // 3. Static top band over the screenshot: rounded corners + notch / Dynamic Island.
    if (topCut > 0) {
        SSEraseWithMaskPiece(ctx, mask, CGRectMake(0, 0, W, topCut),
                             CGRectMake(0, (CGFloat)(outH - topCut), W, (CGFloat)topCut));
        CGImageRef top = SSCrop(frame, CGRectMake(0, 0, W, topCut));
        CGContextDrawImage(ctx, CGRectMake(0, (CGFloat)(outH - topCut), W, (CGFloat)topCut), top);
        CGImageRelease(top);
    }

    // 4. Static bottom band (rounded corners + home indicator).
    NSInteger bottomH = H - bottomCut;
    if (bottomH > 0) {
        SSEraseWithMaskPiece(ctx, mask, CGRectMake(0, bottomCut, W, bottomH),
                             CGRectMake(0, 0, W, (CGFloat)bottomH));
        CGImageRef bottom = SSCrop(frame, CGRectMake(0, bottomCut, W, bottomH));
        CGContextDrawImage(ctx, CGRectMake(0, 0, W, (CGFloat)bottomH), bottom);
        CGImageRelease(bottom);
    }

    (void)maskImage; // 保活蒙版图到擦除全部完成，防 ARC 提前释放
    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!out) return screenshot;
    UIImage *result = [UIImage imageWithCGImage:out scale:1.0 orientation:UIImageOrientationUp];
    CGImageRelease(out);
    return result;
}

UIImage *SSMockupPreviewImage(UIImage *screenshot, NSString *fileName, CGSize maxSize) {
    if (!screenshot.CGImage || fileName.length == 0) return screenshot;
    NSDictionary *item = SSManifest()[fileName];
    UIImage *frameImage = SSMockupFrame(fileName);
    CGImageRef frame = frameImage.CGImage;
    NSArray *sizeArr = item[@"size"], *screenArr = item[@"screen"];
    if (!frame || sizeArr.count != 2 || screenArr.count != 4) return screenshot;
    NSInteger W = [sizeArr[0] integerValue], H = [sizeArr[1] integerValue];
    NSInteger x0 = [screenArr[0] integerValue], y0 = [screenArr[1] integerValue];
    NSInteger x1 = [screenArr[2] integerValue], y1 = [screenArr[3] integerValue];
    NSInteger screenW = x1 - x0;
    NSInteger screenH = y1 - y0;
    if (W <= 0 || H <= 0 || screenW <= 0 || screenH <= 0) return screenshot;
    CGFloat shotScale = (CGFloat)screenW / CGImageGetWidth(screenshot.CGImage);
    NSInteger longH = (NSInteger)lrint(screenshot.size.height * shotScale);
    NSInteger topCut = item[@"topCut"] ? [item[@"topCut"] integerValue] : y0;
    NSInteger bottomCut = item[@"bottomCut"] ? [item[@"bottomCut"] integerValue] : y1;
    if (topCut < y0 || topCut > y1) topCut = y0;
    if (bottomCut < topCut || bottomCut > y1) bottomCut = y1;
    NSInteger outRows = y0 + longH + (H - y1);
    if (outRows <= 0) return screenshot;
    CGFloat scale = MIN(1.0, MIN(maxSize.width / W, maxSize.height / outRows));
    if (scale <= 0) return screenshot;
    CGSize out = CGSizeMake(MAX(1.0, ceil(W * scale)), MAX(1.0, ceil(outRows * scale)));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0; format.opaque = NO;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:out format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef cg = ctx.CGContext;
        // Mirror SSApplyMockupFrame's piecewise geometry and draw order. Crop
        // top/bottom bands, stretch the rail strip, and clip the image to the
        // screen cut-out; do not stretch the frame PNG as a whole.
        CGFloat topH = topCut * scale;
        CGFloat bottomH = (H - bottomCut) * scale;
        CGFloat stripY = item[@"stripY"] ? [item[@"stripY"] doubleValue] : (topCut + bottomCut) / 2.0;
        NSInteger stripIY = (NSInteger)stripY;
        if (stripIY < topCut || stripIY + 12 > bottomCut) stripIY = MAX(topCut, (topCut + bottomCut) / 2 - 6);
        NSInteger stripIH = MIN(12, bottomCut - stripIY);
        if (stripIH < 2) stripIH = 2;

        CGRect hole = CGRectMake(x0 * scale, y0 * scale, screenW * scale, longH * scale);
        // 与全图同一蒙版：原图方框满屏，蒙版擦开口外（方壳满屏/圆壳跟壳）。
        UIImage *maskImage = SSMockupEraseMask(fileName, frame,
                                               (int)x0, (int)y0, (int)x1, (int)y1);
        CGImageRef mask = maskImage.CGImage;
        CGContextSaveGState(cg);
        CGContextClipToRect(cg, hole);
        CGContextSetInterpolationQuality(cg, kCGInterpolationLow);
        [screenshot drawInRect:hole];
        CGContextRestoreGState(cg);

        CGFloat railBottom = out.height - bottomH;
        if (railBottom > topH) {
            SSErasePreviewPiece(cg, mask, CGRectMake(0, stripIY, W, stripIH),
                                CGRectMake(0, topH, out.width, railBottom - topH));
            CGImageRef rails = SSCrop(frame, CGRectMake(0, stripIY, W, stripIH));
            if (rails) {
                CGContextSetInterpolationQuality(cg, kCGInterpolationNone);
                [[UIImage imageWithCGImage:rails scale:1.0 orientation:UIImageOrientationUp]
                    drawInRect:CGRectMake(0, topH, out.width, railBottom - topH)];
                CGImageRelease(rails);
            }
        }
        if (topCut > 0) {
            SSErasePreviewPiece(cg, mask, CGRectMake(0, 0, W, topCut),
                                CGRectMake(0, 0, out.width, topH));
            CGImageRef top = SSCrop(frame, CGRectMake(0, 0, W, topCut));
            if (top) {
                [[UIImage imageWithCGImage:top scale:1.0 orientation:UIImageOrientationUp]
                    drawInRect:CGRectMake(0, 0, out.width, topH)];
                CGImageRelease(top);
            }
        }
        if (H - bottomCut > 0) {
            SSErasePreviewPiece(cg, mask, CGRectMake(0, bottomCut, W, H - bottomCut),
                                CGRectMake(0, out.height - bottomH, out.width, bottomH));
            CGImageRef bottom = SSCrop(frame, CGRectMake(0, bottomCut, W, H - bottomCut));
            if (bottom) {
                [[UIImage imageWithCGImage:bottom scale:1.0 orientation:UIImageOrientationUp]
                    drawInRect:CGRectMake(0, out.height - bottomH, out.width, bottomH)];
                CGImageRelease(bottom);
            }
        }
        (void)maskImage; // 保活蒙版图到擦除全部完成
        CGContextSetInterpolationQuality(cg, kCGInterpolationHigh);
    }];
}

#pragma mark - Synthetic (non-device) templates

static UIImage *SSRenderCanvas(CGSize size, void (^draw)(CGContextRef ctx)) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.opaque = YES;
    format.scale = 1.0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *rc) {
        draw(rc.CGContext);
    }];
}

NSString *SSFrameTemplateName(NSInteger templateIndex) {
    switch (templateIndex) {
        case SSFrameTemplateNone: return @"无套壳";
        case SSFrameTemplateCard: return @"极简卡片";
        case SSFrameTemplateNeon: return @"霓虹暗夜";
        case SSFrameTemplatePaper: return @"柔光纸感";
        default: return @"无套壳";
    }
}

UIImage *SSApplyFrameTemplate(UIImage *screenshot, NSInteger templateIndex) {
    if (!screenshot || templateIndex <= SSFrameTemplateNone) return screenshot;
    CGFloat w = screenshot.size.width, h = screenshot.size.height;
    if (w < 1 || h < 1) return screenshot;
    CGFloat pad = MAX(24.0, round(w * 0.045));
    CGFloat radius = MAX(18.0, round(w * 0.028));

    switch (templateIndex) {
        case SSFrameTemplateCard: {
            CGSize size = CGSizeMake(w + pad * 2, h + pad * 2);
            return SSRenderCanvas(size, ^(CGContextRef ctx) {
                CGContextSetRGBFillColor(ctx, 0.93, 0.94, 0.96, 1.0);
                CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));
                CGContextSetShadowWithColor(ctx, CGSizeMake(0, 6), 18,
                                            [UIColor colorWithWhite:0 alpha:0.18].CGColor);
                CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
                UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(pad, pad, w, h)
                                                                cornerRadius:radius];
                CGContextAddPath(ctx, p.CGPath);
                CGContextFillPath(ctx);
                CGContextSetShadowWithColor(ctx, CGSizeZero, 0, NULL);
                CGContextSaveGState(ctx);
                CGContextAddPath(ctx, p.CGPath);
                CGContextClip(ctx);
                [screenshot drawInRect:CGRectMake(pad, pad, w, h)];
                CGContextRestoreGState(ctx);
            });
        }
        case SSFrameTemplateNeon: {
            CGSize size = CGSizeMake(w + pad * 2, h + pad * 2);
            return SSRenderCanvas(size, ^(CGContextRef ctx) {
                CGContextSetRGBFillColor(ctx, 0.05, 0.06, 0.10, 1.0);
                CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));
                CGContextSetRGBFillColor(ctx, 0.10, 0.55, 0.95, 0.30);
                CGContextFillRect(ctx, CGRectMake(pad - 3, pad - 3, w + 6, h + 6));
                CGContextSetRGBFillColor(ctx, 0.05, 0.06, 0.10, 1.0);
                UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(pad, pad, w, h)
                                                                cornerRadius:radius];
                CGContextAddPath(ctx, p.CGPath);
                CGContextSaveGState(ctx);
                CGContextClip(ctx);
                [screenshot drawInRect:CGRectMake(pad, pad, w, h)];
                CGContextRestoreGState(ctx);
            });
        }
        case SSFrameTemplatePaper: {
            CGSize size = CGSizeMake(w + pad * 2, h + pad * 2);
            return SSRenderCanvas(size, ^(CGContextRef ctx) {
                CGContextSetRGBFillColor(ctx, 0.96, 0.94, 0.90, 1.0);
                CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));
                CGContextSetShadowWithColor(ctx, CGSizeMake(0, 4), 14,
                                            [UIColor colorWithWhite:0.2 alpha:0.22].CGColor);
                CGContextSetRGBFillColor(ctx, 0.99, 0.98, 0.96, 1.0);
                CGRect r = CGRectMake(pad, pad, w, h);
                CGContextFillRect(ctx, r);
                CGContextSetShadowWithColor(ctx, CGSizeZero, 0, NULL);
                [screenshot drawInRect:r];
            });
        }
        default:
            return screenshot;
    }
}