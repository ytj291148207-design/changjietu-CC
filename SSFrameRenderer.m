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

// Alpha run length of a 1-px strip (row or column) from its start.
static NSInteger SSAlphaRun(CGImageRef image, CGRect strip, BOOL horizontal) {
    size_t n = (size_t)(horizontal ? strip.size.width : strip.size.height);
    if (n < 1) return 0;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    uint8_t *buf = calloc(n * 4, 1);
    if (!buf) { CGColorSpaceRelease(cs); return 0; }
    CGContextRef ctx = CGBitmapContextCreate(buf, horizontal ? n : 1, horizontal ? 1 : n,
                                             8, (horizontal ? n : 1) * 4, cs,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!ctx) { free(buf); return 0; }
    CGImageRef crop = SSCrop(image, strip);
    if (crop) {
        CGContextDrawImage(ctx, CGRectMake(0, 0, horizontal ? (CGFloat)n : 1, horizontal ? 1 : (CGFloat)n), crop);
        CGImageRelease(crop);
    }
    CGContextRelease(ctx);
    NSInteger run = 0;
    for (size_t i = 0; i < n; i++) {
        if (buf[i * 4 + 3] >= 128) run = (NSInteger)i + 1;
        else break;
    }
    free(buf);
    return run;
}

// Real transparent opening of the frame, measured from alpha: scan the
// middle row/column for the opaque bezel runs. Manifest screen rects can
// include part of the bezel, which made screenshots leak past the black
// border at the corners (or, with an over-large clip radius, left a white
// ring). Falls back to the manifest rect when measurement looks wrong.
static CGRect SSOpeningRect(NSString *fileName, CGImageRef image, int W, int H,
                            int x0, int y0, int x1, int y1) {
    static NSMutableDictionary<NSString *, NSValue *> *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    if (fileName.length) {
        @synchronized (cache) {
            NSValue *cached = cache[fileName];
            if (cached) return cached.CGRectValue;
        }
    }
    CGRect fallback = CGRectMake(x0, y0, x1 - x0, y1 - y0);
    int midY = (y0 + y1) / 2, midX = (x0 + x1) / 2;
    NSInteger left = SSAlphaRun(image, CGRectMake(0, midY, W / 2, 1), YES);
    // Right run: scan a flipped strip by cropping and reading from the end
    // via a row starting at midX: transparent opening then opaque bezel.
    NSInteger rightBezel = 0;
    {
        size_t n = (size_t)(W - midX);
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        uint8_t *buf = calloc(n * 4, 1);
        CGContextRef ctx = buf ? CGBitmapContextCreate(buf, n, 1, 8, n * 4, cs,
                                                       kCGImageAlphaPremultipliedLast) : NULL;
        CGColorSpaceRelease(cs);
        if (ctx) {
            CGImageRef crop = SSCrop(image, CGRectMake(midX, midY, (CGFloat)n, 1));
            if (crop) { CGContextDrawImage(ctx, CGRectMake(0, 0, (CGFloat)n, 1), crop); CGImageRelease(crop); }
            CGContextRelease(ctx);
            for (NSInteger i = (NSInteger)n - 1; i >= 0; i--) {
                if (buf[i * 4 + 3] >= 128) rightBezel = (NSInteger)n - i;
                else break;
            }
        }
        free(buf);
    }
    int scanX = x0 + (x1 - x0) / 4;
    NSInteger top = SSAlphaRun(image, CGRectMake(scanX, 0, 1, H / 2), NO);
    NSInteger bottomBezel = 0;
    {
        size_t n = (size_t)(H - (y0 + y1) / 2);
        int startY = (y0 + y1) / 2;
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        uint8_t *buf = calloc(n * 4, 1);
        CGContextRef ctx = buf ? CGBitmapContextCreate(buf, 1, n, 8, 4, cs,
                                                       kCGImageAlphaPremultipliedLast) : NULL;
        CGColorSpaceRelease(cs);
        if (ctx) {
            CGImageRef crop = SSCrop(image, CGRectMake(scanX, startY, 1, (CGFloat)n));
            if (crop) { CGContextDrawImage(ctx, CGRectMake(0, 0, 1, (CGFloat)n), crop); CGImageRelease(crop); }
            CGContextRelease(ctx);
            // Bitmap row 0 is the top of the drawn strip.
            for (NSInteger i = (NSInteger)n - 1; i >= 0; i--) {
                if (buf[i * 4 + 3] >= 128) bottomBezel = (NSInteger)n - i;
                else break;
            }
        }
        free(buf);
    }
    CGRect opening = CGRectMake(left, top, W - left - rightBezel, H - top - bottomBezel);
    // Sanity: opening must be close to the manifest rect.
    if (opening.size.width < (x1 - x0) * 0.8 || opening.size.width > (x1 - x0) * 1.05 ||
        opening.size.height < (y1 - y0) * 0.8 || opening.size.height > (y1 - y0) * 1.05) {
        opening = fallback;
    }
    if (fileName.length) {
        @synchronized (cache) { cache[fileName] = [NSValue valueWithCGRect:opening]; }
    }
    return opening;
}

static CGFloat SSHoleRadius(NSString *fileName, CGImageRef image, int x0, int y0, int x1, int holeH) {
    // Inner corner radius of the transparent display opening. Scan the row
    // at the top edge of the screen opening (y = y0) from its left edge:
    // the bezel is opaque there until the corner arc's tangent point at
    // x0 + radius, then the screen opening is transparent. (Scanning the
    // column at x0 instead finds ~nothing: that column is inside the
    // opening for every y > y0, so the radius came out ~0 and screenshot
    // square corners leaked outside the frame silhouette.)
    static NSMutableDictionary<NSString *, NSNumber *> *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    if (fileName.length) {
        @synchronized (cache) {
            NSNumber *cached = cache[fileName];
            if (cached) return cached.doubleValue;
        }
    }
    size_t bw = (size_t)MIN((x1 - x0) / 2, 420);
    if (bw < 1) return 0.0;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    uint8_t *buf = calloc(bw * 4, 1);
    if (!buf) { CGColorSpaceRelease(cs); return 0.0; }
    CGContextRef ctx = CGBitmapContextCreate(buf, bw, 1, 8, bw * 4, cs,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!ctx) { free(buf); return 0.0; }
    CGImageRef row = SSCrop(image, CGRectMake(x0, y0, (CGFloat)bw, 1));
    if (row) {
        CGContextDrawImage(ctx, CGRectMake(0, 0, (CGFloat)bw, 1), row);
        CGImageRelease(row);
    }
    CGContextRelease(ctx);
    NSInteger lastOpaque = -1;
    for (size_t x = 0; x < bw; x++) {
        if (buf[x * 4 + 3] >= 128) lastOpaque = (NSInteger)x;
        else if (lastOpaque >= 0) break;
    }
    free(buf);
    CGFloat radius = lastOpaque >= 0 ? (CGFloat)(lastOpaque + 1) : 0.0;
    radius = MIN(radius, (CGFloat)bw);
    if (fileName.length) {
        @synchronized (cache) { cache[fileName] = @(radius); }
    }
    return radius;
}
static CGFloat SSOuterRadius(CGImageRef image, int W) {
    // First opaque pixel in a near-top row = outer corner radius approx.
    size_t n = (size_t)(W / 2);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    uint8_t *buf = calloc(n * 4, 1);
    if (!buf) { CGColorSpaceRelease(cs); return 0; }
    CGContextRef ctx = CGBitmapContextCreate(buf, n, 1, 8, n * 4, cs,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!ctx) { free(buf); return 0; }
    CGImageRef crop = SSCrop(image, CGRectMake(0, 2, (CGFloat)n, 1));
    if (crop) { CGContextDrawImage(ctx, CGRectMake(0, 0, (CGFloat)n, 1), crop); CGImageRelease(crop); }
    CGContextRelease(ctx);
    CGFloat radius = 0;
    for (size_t i = 0; i < n; i++) {
        if (buf[i * 4 + 3] >= 128) { radius = (CGFloat)i; break; }
    }
    free(buf);
    return radius;
}

static UIImage *SSApplyMockupFrameScaled(UIImage *screenshot, NSString *fileName, CGFloat outScale) {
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

    if (outScale <= 0 || outScale > 1) outScale = 1;
    size_t outWpx = (size_t)MAX(1.0, floor(W * outScale));
    size_t outHpx = (size_t)MAX(1.0, floor(outH * outScale));
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, outWpx, outHpx, 8, outWpx * 4, cs,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!ctx) return screenshot;
    CGContextScaleCTM(ctx, outScale, outScale);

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
    // 1. Screenshot inside the measured opening, clipped to its rounded shape.
    CGRect opening = SSOpeningRect(fileName, frame, W, H, x0, y0, x1, y1);
    CGFloat holeBottom = footH + (y1 - CGRectGetMaxY(opening));
    CGFloat holeH = longH - (opening.origin.y - y0) - (y1 - CGRectGetMaxY(opening));
    if (holeH < 1) holeH = longH;
    CGRect holeRect = CGRectMake(opening.origin.x, holeBottom, opening.size.width, holeH);
    CGContextSaveGState(ctx);
    UIBezierPath *path = [UIBezierPath bezierPathWithRect:holeRect];
    CGContextAddPath(ctx, path.CGPath);
    CGContextClip(ctx);
    CGContextDrawImage(ctx, holeRect, shot);
    CGContextRestoreGState(ctx);

    NSInteger stripY = item[@"stripY"] ? [item[@"stripY"] integerValue] : (topCut + bottomCut) / 2;
    if (stripY < topCut || stripY + 12 > bottomCut) stripY = MAX(topCut, (topCut + bottomCut) / 2 - 6);
    NSInteger stripH = MIN(12, bottomCut - stripY);
    if (stripH < 2) stripH = 2;
    NSInteger railTopY = (NSInteger)(outH - (H - bottomCut));
    NSInteger railL = railTopY - topCut;
    NSInteger bottomH = H - bottomCut;

    // 2. Clip the screenshot to the shell's exact transparent opening:
    // mask = hole rect MINUS frame alpha (destination-out), applied with
    // destination-in. No radius guessing: corners follow the shell art.
    {
        CGColorSpaceRef mcs = CGColorSpaceCreateDeviceRGB();
        CGContextRef mctx = CGBitmapContextCreate(NULL, outWpx, outHpx, 8, outWpx * 4, mcs,
                                                  kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(mcs);
        if (mctx) {
            CGContextScaleCTM(mctx, outScale, outScale);
            CGContextClearRect(mctx, CGRectMake(0, 0, W, outH));
            CGContextSetRGBFillColor(mctx, 1, 1, 1, 1);
            // Silhouette first (outer rounded rect), then subtract shell:
            // mask = opening only, corners outside shell are erased too.
            UIBezierPath *silhouette = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, W, outH)
                                                                  cornerRadius:SSOuterRadius(frame, W)];
            CGContextAddPath(mctx, silhouette.CGPath);
            CGContextFillPath(mctx);
            CGContextSetBlendMode(mctx, kCGBlendModeDestinationOut);
            if (railL > 0) {
                CGImageRef rails = SSCrop(frame, CGRectMake(0, stripY, W, stripH));
                if (rails) { CGContextDrawImage(mctx, CGRectMake(0, (CGFloat)(H - bottomCut), W, (CGFloat)railL), rails); CGImageRelease(rails); }
            }
            if (topCut > 0) {
                CGImageRef top = SSCrop(frame, CGRectMake(0, 0, W, topCut));
                if (top) { CGContextDrawImage(mctx, CGRectMake(0, (CGFloat)(outH - topCut), W, (CGFloat)topCut), top); CGImageRelease(top); }
            }
            if (bottomH > 0) {
                CGImageRef bottom = SSCrop(frame, CGRectMake(0, bottomCut, W, bottomH));
                if (bottom) { CGContextDrawImage(mctx, CGRectMake(0, 0, W, (CGFloat)bottomH), bottom); CGImageRelease(bottom); }
            }
            CGImageRef mask = CGBitmapContextCreateImage(mctx);
            CGContextRelease(mctx);
            if (mask) {
                CGContextSaveGState(ctx);
                CGContextSetBlendMode(ctx, kCGBlendModeDestinationIn);
                CGContextDrawImage(ctx, CGRectMake(0, 0, W, outH), mask);
                CGContextRestoreGState(ctx);
                CGImageRelease(mask);
            }
        }
    }

    // 3. Shell over the clipped screenshot: rails, top and bottom bands.
    if (railL > 0) {
        CGImageRef rails = SSCrop(frame, CGRectMake(0, stripY, W, stripH));
        CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);
        CGContextDrawImage(ctx, CGRectMake(0, (CGFloat)(H - bottomCut), W, (CGFloat)railL), rails);
        CGImageRelease(rails);
        CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    }
    if (topCut > 0) {
        CGImageRef top = SSCrop(frame, CGRectMake(0, 0, W, topCut));
        CGContextDrawImage(ctx, CGRectMake(0, (CGFloat)(outH - topCut), W, (CGFloat)topCut), top);
        CGImageRelease(top);
    }
    if (bottomH > 0) {
        CGImageRef bottom = SSCrop(frame, CGRectMake(0, bottomCut, W, bottomH));
        CGContextDrawImage(ctx, CGRectMake(0, 0, W, (CGFloat)bottomH), bottom);
        CGImageRelease(bottom);
    }

    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!out) return screenshot;
    UIImage *result = [UIImage imageWithCGImage:out scale:1.0 orientation:UIImageOrientationUp];
    CGImageRelease(out);
    return result;
}

UIImage *SSApplyMockupFrame(UIImage *screenshot, NSString *fileName) {
    return SSApplyMockupFrameScaled(screenshot, fileName, 1.0);
}

UIImage *SSMockupPreviewImage(UIImage *screenshot, NSString *fileName, CGSize maxSize) {
    // Compose directly at preview resolution (not full frame size then
    // downsample) so preview can keep up with 60fps capture.
    NSDictionary *item = SSManifest()[fileName];
    NSArray *sizeArr = item[@"size"];
    if (![item isKindOfClass:[NSDictionary class]] || sizeArr.count != 2) return screenshot;
    CGFloat W = [sizeArr[0] doubleValue];
    if (W < 1) return screenshot;
    CGFloat scale = MIN(1.0, maxSize.width / W);
    return SSApplyMockupFrameScaled(screenshot, fileName, scale);
}

void SSWarmMockupCache(NSString *fileName) {
    if (fileName.length == 0) return;
    NSDictionary *item = SSManifest()[fileName];
    UIImage *frameImage = SSMockupFrame(fileName);
    if (![item isKindOfClass:[NSDictionary class]] || !frameImage.CGImage) return;
    NSArray *screenArr = item[@"screen"];
    if (screenArr.count != 4) return;
    int x0 = [screenArr[0] intValue], y0 = [screenArr[1] intValue];
    int x1 = [screenArr[2] intValue], y1 = [screenArr[3] intValue];
    (void)SSHoleRadius(fileName, frameImage.CGImage, x0, y0, x1, y1 - y0);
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