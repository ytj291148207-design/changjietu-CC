#import "SSFrameRenderer.h"
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>

static NSString *gSSMockupRoot = nil;
static BOOL gSSMockupRootChecked = NO;
static NSDictionary *gSSManifest = nil;
static NSArray<NSDictionary *> *gSSMockupList = nil;

static NSCache *SSMaskCache(void);
void SSMockupInvalidate(void) {
    [SSMaskCache() removeAllObjects];
    gSSMockupRootChecked = NO;
    gSSMockupRoot = nil;
    gSSManifest = nil;
    gSSMockupList = nil;
}


// 素材目录（注入版）：优先统一目录 /var/mobile/ScreenshotTools/滚动长截图
// 素材（与截图工具、越狱版同一个，越狱装素材包三边共用）；没越狱时宿主
// App 沙盒读不到/写不了统一目录，回落宿主容器 Documents/滚动长截图素材
// （导入落这里、清单读这里，本 App 内可用，每个 App 各导入一次）。
// 旧地址/旧位置一律不认。两种布局都认：
// ① manifest.json + 平铺 PNG + thumbs/（长截图素材包）；
// ② 素材名文件夹/frame.png+frame.cfg（截图工具 cfg 布局，quad 屏幕区）。
static NSString *const kSSSharedMockupDir = @"/var/mobile/ScreenshotTools/滚动长截图素材";
static NSArray<NSString *> *SSMockupDirs(void);

NSString *SSMockupSharedDirectory(void) {
    return kSSSharedMockupDir;
}

NSString *SSMockupContainerDirectory(void) {
    NSString *documents = NSSearchPathForDirectoriesInDomains(
        NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return documents.length
        ? [documents stringByAppendingPathComponent:@"滚动长截图素材"] : nil;
}

static NSString *SSMockupRoot(void);
static NSDictionary *SSManifest(void);

static BOOL SSParseCfgScreenRect(NSString *cfgPath, CGSize pngSize, CGRect *outRect,
                                 NSArray<NSNumber *> **outQuad) {
    NSString *text = [NSString stringWithContentsOfFile:cfgPath
                                               encoding:NSUTF8StringEncoding error:nil];
    if (!text.length || pngSize.width < 16 || pngSize.height < 16) return NO;
    // 去注释（# 与 // 到行尾），与截图工具 STParseCFG 同口径。
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByCharactersInSet:
                            [NSCharacterSet newlineCharacterSet]]) {
        NSString *s = line;
        NSRange hash = [s rangeOfString:@"#"];
        if (hash.location != NSNotFound) s = [s substringToIndex:hash.location];
        NSRange slash = [s rangeOfString:@"//"];
        if (slash.location != NSNotFound) s = [s substringToIndex:slash.location];
        [lines addObject:s];
    }
    NSString *clean = [lines componentsJoinedByString:@"\n"];
    double minX = 0, minY = 0, maxX = 0, maxY = 0;
    NSArray<NSNumber *> *quad = nil; // cfg quad 四角（tl tr br bl，壳像素）
    BOOL ok = NO;
    NSRegularExpression *re = [NSRegularExpression
        regularExpressionWithPattern:@"([A-Za-z_]+)\\s*[=:]\\s*([0-9]+(?:\\.[0-9]*)?)(?:\\s*[, ]\\s*([0-9]+(?:\\.[0-9]*)?))?"
                             options:0 error:nil];
    NSArray<NSTextCheckingResult *> *matches =
        [re matchesInString:clean options:0 range:NSMakeRange(0, clean.length)];
    if (matches.count) {
        NSMutableDictionary<NSString *, NSArray<NSNumber *> *> *fields = [NSMutableDictionary dictionary];
        for (NSTextCheckingResult *m in matches) {
            NSString *key = [[clean substringWithRange:[m rangeAtIndex:1]]
                             stringByReplacingOccurrencesOfString:@"_" withString:@""].lowercaseString;
            double v1 = [clean substringWithRange:[m rangeAtIndex:2]].doubleValue;
            NSMutableArray<NSNumber *> *vals = [NSMutableArray arrayWithObject:@(v1)];
            if ([m rangeAtIndex:3].location != NSNotFound)
                [vals addObject:@([clean substringWithRange:[m rangeAtIndex:3]].doubleValue)];
            fields[key] = vals;
        }
        NSArray<NSNumber *> *tl = fields[@"tl"] ?: fields[@"topleft"] ?: fields[@"lt"];
        NSArray<NSNumber *> *tr = fields[@"tr"] ?: fields[@"topright"] ?: fields[@"rt"];
        NSArray<NSNumber *> *br = fields[@"br"] ?: fields[@"bottomright"] ?: fields[@"rb"];
        NSArray<NSNumber *> *bl = fields[@"bl"] ?: fields[@"bottomleft"] ?: fields[@"lb"];
        if (tl.count == 2 && tr.count == 2 && br.count == 2 && bl.count == 2) {
            // 长图合成按轴对齐屏幕区走，取 quad 包围矩形；开口形状由透明
            // 通道蒙版跟壳，透视素材近似处理。
            minX = MIN(MIN(tl[0].doubleValue, tr[0].doubleValue),
                       MIN(br[0].doubleValue, bl[0].doubleValue));
            maxX = MAX(MAX(tl[0].doubleValue, tr[0].doubleValue),
                       MAX(br[0].doubleValue, bl[0].doubleValue));
            minY = MIN(MIN(tl[1].doubleValue, tr[1].doubleValue),
                       MIN(br[1].doubleValue, bl[1].doubleValue));
            maxY = MAX(MAX(tl[1].doubleValue, tr[1].doubleValue),
                       MAX(br[1].doubleValue, bl[1].doubleValue));
            quad = @[@(tl[0].doubleValue), @(tl[1].doubleValue),
                     @(tr[0].doubleValue), @(tr[1].doubleValue),
                     @(br[0].doubleValue), @(br[1].doubleValue),
                     @(bl[0].doubleValue), @(bl[1].doubleValue)];
            ok = YES;
        } else if (fields[@"x"].count && fields[@"y"].count &&
                   (fields[@"width"].count || fields[@"w"].count) &&
                   (fields[@"height"].count || fields[@"h"].count)) {
            minX = fields[@"x"][0].doubleValue;
            minY = fields[@"y"][0].doubleValue;
            maxX = minX + (fields[@"width"] ?: fields[@"w"])[0].doubleValue;
            maxY = minY + (fields[@"height"] ?: fields[@"h"])[0].doubleValue;
            ok = YES;
        }
    } else {
        // 裸 8 数：tl tr br bl 依次 x,y。
        NSRegularExpression *numRe = [NSRegularExpression
            regularExpressionWithPattern:@"[0-9]+(?:\\.[0-9]*)?" options:0 error:nil];
        NSArray<NSTextCheckingResult *> *nums =
            [numRe matchesInString:clean options:0 range:NSMakeRange(0, clean.length)];
        if (nums.count == 8) {
            double v[8];
            for (NSInteger i = 0; i < 8; i++)
                v[i] = [clean substringWithRange:nums[(NSUInteger)i].range].doubleValue;
            minX = MIN(MIN(v[0], v[2]), MIN(v[4], v[6]));
            maxX = MAX(MAX(v[0], v[2]), MAX(v[4], v[6]));
            minY = MIN(MIN(v[1], v[3]), MIN(v[5], v[7]));
            maxY = MAX(MAX(v[1], v[3]), MAX(v[5], v[7]));
            quad = @[@(v[0]), @(v[1]), @(v[2]), @(v[3]),
                     @(v[4]), @(v[5]), @(v[6]), @(v[7])];
            ok = YES;
        }
    }
    if (!ok) return NO;
    minX = MAX(0, MIN(minX, pngSize.width - 1));
    minY = MAX(0, MIN(minY, pngSize.height - 1));
    maxX = MAX(minX + 1, MIN(maxX, pngSize.width));
    maxY = MAX(minY + 1, MIN(maxY, pngSize.height));
    if (maxX - minX < 16 || maxY - minY < 16) return NO;
    if (outRect) *outRect = CGRectMake(minX, minY, maxX - minX, maxY - minY);
    if (outQuad) *outQuad = quad;
    return YES;
}

static CGSize SSPNGPixelSize(NSString *path) {
    CGImageSourceRef src = CGImageSourceCreateWithURL(
        (__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!src) return CGSizeZero;
    NSDictionary *info = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, 0, NULL));
    CFRelease(src);
    return CGSizeMake([info[(__bridge NSString *)kCGImagePropertyPixelWidth] doubleValue],
                      [info[(__bridge NSString *)kCGImagePropertyPixelHeight] doubleValue]);
}

// 扫描各候选目录下的 cfg 布局素材（素材名文件夹/png+cfg），按目录优先级
// 先到先得、同名文件夹不重复。返回 key=「文件夹/PNG名」-> 合成 manifest 项。
static NSDictionary<NSString *, NSDictionary *> *SSCfgMockupItems(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary<NSString *, NSDictionary *> *items = [NSMutableDictionary dictionary];
    NSMutableSet<NSString *> *seenFolders = [NSMutableSet set];
    for (NSString *dir in SSMockupDirs()) {
        NSArray<NSString *> *entries = [[fm contentsOfDirectoryAtPath:dir error:nil]
            sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
        for (NSString *folder in entries) {
            if ([folder hasPrefix:@"."] || [folder isEqualToString:@"thumbs"]) continue;
            if ([seenFolders containsObject:folder]) continue;
            NSString *folderPath = [dir stringByAppendingPathComponent:folder];
            BOOL isDir = NO;
            if (![fm fileExistsAtPath:folderPath isDirectory:&isDir] || !isDir) continue;
            NSMutableArray<NSString *> *pngs = [NSMutableArray array];
            NSMutableArray<NSString *> *cfgs = [NSMutableArray array];
            for (NSString *name in [[fm contentsOfDirectoryAtPath:folderPath error:nil]
                                     sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
                if ([name hasPrefix:@"."]) continue;
                NSString *ext = name.pathExtension.lowercaseString;
                if ([ext isEqualToString:@"png"]) [pngs addObject:name];
                else if ([ext isEqualToString:@"cfg"]) [cfgs addObject:name];
            }
            if (!pngs.count || !cfgs.count) continue;
            // 配对口径同截图工具：frame.png/frame.cfg 优先，其次同名，最后首个。
            NSString *pngName = nil, *cfgName = nil;
            if ([pngs containsObject:@"frame.png"] && [cfgs containsObject:@"frame.cfg"]) {
                pngName = @"frame.png"; cfgName = @"frame.cfg";
            }
            if (!pngName) {
                for (NSString *p in pngs) {
                    for (NSString *c in cfgs) {
                        if ([c.stringByDeletingPathExtension
                                isEqualToString:p.stringByDeletingPathExtension]) {
                            pngName = p; cfgName = c; break;
                        }
                    }
                    if (pngName) break;
                }
            }
            if (!pngName) { pngName = pngs.firstObject; cfgName = cfgs.firstObject; }
            NSString *pngPath = [folderPath stringByAppendingPathComponent:pngName];
            CGSize size = SSPNGPixelSize(pngPath);
            CGRect screen = CGRectZero;
            NSArray<NSNumber *> *cfgQuad = nil;
            if (!SSParseCfgScreenRect([folderPath stringByAppendingPathComponent:cfgName],
                                      size, &screen, &cfgQuad)) continue;
            [seenFolders addObject:folder];
            NSString *family = [folder containsString:@"iPad"] ? @"iPad"
                : ([folder containsString:@"iPhone"] ? @"iPhone" : @"");
            NSString *key = [folder stringByAppendingPathComponent:pngName];
            NSMutableDictionary *cfgItem = [@{
                @"model": folder, @"color": @"", @"family": family,
                @"size": @[@((NSInteger)lrint(size.width)), @((NSInteger)lrint(size.height))],
                @"screen": @[@((NSInteger)lrint(CGRectGetMinX(screen))),
                             @((NSInteger)lrint(CGRectGetMinY(screen))),
                             @((NSInteger)lrint(CGRectGetMaxX(screen))),
                             @((NSInteger)lrint(CGRectGetMaxY(screen)))],
                @"path": pngPath, @"cfg": @YES,
            } mutableCopy];
            if (cfgQuad.count == 8) cfgItem[@"quad"] = cfgQuad;
            items[key] = cfgItem;
        }
    }
    return items;
}

// manifest 布局项补绝对路径并并入 merged（先到先得：统一目录优先于
// 宿主容器，同名素材不重复）；cfg 布局项在 SSManifest 里最后合并。
static void SSMergeManifestInto(NSMutableDictionary *merged,
                                NSDictionary *manifest, NSString *root) {
    for (NSString *key in manifest) {
        if (merged[key]) continue;
        id value = manifest[key];
        if (![value isKindOfClass:[NSDictionary class]]) continue;
        NSMutableDictionary *item = [value mutableCopy];
        if (root.length) {
            item[@"path"] = [root stringByAppendingPathComponent:key];
            item[@"thumbPath"] = [[root stringByAppendingPathComponent:@"thumbs"]
                                  stringByAppendingPathComponent:key];
        }
        merged[key] = item;
    }
}

static NSString *SSMockupFramePath(NSString *fileName) {
    NSDictionary *item = SSManifest()[fileName];
    NSString *path = [item[@"path"] isKindOfClass:[NSString class]] ? item[@"path"] : nil;
    if (path.length) return path;
    NSString *root = SSMockupRoot();
    return root.length ? [root stringByAppendingPathComponent:fileName] : nil;
}

static NSArray<NSString *> *SSMockupDirs(void) {
    NSString *container = SSMockupContainerDirectory();
    return container.length ? @[kSSSharedMockupDir, container]
                            : @[kSSSharedMockupDir];
}

// manifest 布局根目录：第一个有 manifest.json 的目录（统一目录优先，
// 沙盒读不到时自然落到宿主容器）。
static NSString *SSMockupRoot(void) {
    if (!gSSMockupRootChecked) {
        gSSMockupRootChecked = YES;
        for (NSString *dir in SSMockupDirs()) {
            if ([[NSFileManager defaultManager] fileExistsAtPath:[dir stringByAppendingPathComponent:@"manifest.json"]]) {
                gSSMockupRoot = dir;
                break;
            }
        }
    }
    return gSSMockupRoot;
}

BOOL SSMockupPackInstalled(void) {
    return SSManifest().count > 0;
}

static NSDictionary *SSManifest(void) {
    if (!gSSManifest) {
        // 统一目录 + 宿主容器两份 manifest 合并读（统一目录优先）：
        // 越狱共用一份照常读；没越狱导入落容器也读得到；统一目录
        // 可读但写不了时导入落容器，新素材同样出现在清单里。
        NSMutableDictionary *merged = [NSMutableDictionary dictionary];
        for (NSString *dir in SSMockupDirs()) {
            NSString *path = [dir stringByAppendingPathComponent:@"manifest.json"];
            NSData *data = [NSData dataWithContentsOfFile:path];
            id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
            if ([json isKindOfClass:[NSDictionary class]])
                SSMergeManifestInto(merged, json, dir);
        }
        NSDictionary *cfgItems = SSCfgMockupItems();
        for (NSString *key in cfgItems)
            if (!merged[key]) merged[key] = cfgItems[key];
        gSSManifest = merged;
    }
    return gSSManifest;
}

NSArray<NSDictionary *> *SSMockupList(void) {
    if (!gSSMockupList) {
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
        gSSMockupList = items;
    }
    return gSSMockupList;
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
    NSDictionary *item = SSManifest()[fileName];
    NSString *path = [item[@"thumbPath"] isKindOfClass:[NSString class]] ? item[@"thumbPath"] : nil;
    UIImage *img = path.length ? [UIImage imageWithContentsOfFile:path] : nil;
    if (!img) {
        // cfg 布局无 thumbs：用 ImageIO 现场生成缩略图，不整图解码。
        NSString *framePath = SSMockupFramePath(fileName);
        CGImageSourceRef src = framePath.length ? CGImageSourceCreateWithURL(
            (__bridge CFURLRef)[NSURL fileURLWithPath:framePath], NULL) : NULL;
        if (src) {
            NSDictionary *opts = @{
                (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @240,
            };
            CGImageRef thumb = CGImageSourceCreateThumbnailAtIndex(
                src, 0, (__bridge CFDictionaryRef)opts);
            if (thumb) {
                img = [UIImage imageWithCGImage:thumb];
                CGImageRelease(thumb);
            }
            CFRelease(src);
        }
    }
    if (img) [cache setObject:img forKey:fileName];
    return img;
}

UIImage *SSMockupShellImage(NSString *fileName, CGFloat maxPixel) {
    if (fileName.length == 0) return nil;
    NSString *path = SSMockupFramePath(fileName);
    if (!path.length) return SSMockupThumbnail(fileName);
    CGImageSourceRef src = CGImageSourceCreateWithURL(
        (__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!src) return SSMockupThumbnail(fileName);
    NSDictionary *opts = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @(MAX(240.0, maxPixel)),
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
    };
    CGImageRef img = CGImageSourceCreateThumbnailAtIndex(
        src, 0, (__bridge CFDictionaryRef)opts);
    CFRelease(src);
    if (!img) return SSMockupThumbnail(fileName);
    UIImage *result = [UIImage imageWithCGImage:img];
    CGImageRelease(img);
    return result;
}

static UIImage *SSMockupFrame(NSString *fileName) {
    UIImage *cached = [SSFrameCache() objectForKey:fileName];
    if (cached) return cached;
    NSString *path = SSMockupFramePath(fileName);
    UIImage *img = path.length ? [UIImage imageWithContentsOfFile:path] : nil;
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
// 蒙版按素材缓存内存 + 落盘（偏好目录共享，沙盒写不了落容器
// Library/Caches），重装插件不丢、不重算；素材文件
// 大小/mtime 变了自动换新缓存并清同壳旧缓存。
static NSString *SSMaskCacheDirectory(void) {
    static NSString *dir = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        // 优先偏好目录共享缓存（越狱时各宿主共用一份）；没越狱沙盒
        // 写不了就落宿主容器 Library/Caches（系统可清，清了自动重算）。
        // 必须探写：目录存在但写不了时选它，蒙版/预缓存标记全落空。
        NSString *caches = NSSearchPathForDirectoriesInDomains(
            NSCachesDirectory, NSUserDomainMask, YES).firstObject;
        NSMutableArray<NSString *> *candidates = [NSMutableArray arrayWithObject:
            @"/var/mobile/Library/Preferences/ScrollshotCCGlobal/MaskCache"];
        if (caches.length)
            [candidates addObject:[[caches stringByAppendingPathComponent:@"ScrollshotCC"]
                                   stringByAppendingPathComponent:@"MaskCache"]];
        for (NSString *candidate in candidates) {
            [fm createDirectoryAtPath:candidate withIntermediateDirectories:YES
                           attributes:nil error:NULL];
            NSString *probe = [candidate stringByAppendingPathComponent:@".ss-write-probe"];
            if ([[NSData data] writeToFile:probe atomically:YES]) {
                [fm removeItemAtPath:probe error:nil];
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
    NSString *base = [fileName stringByDeletingPathExtension];
    base = [base stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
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
    NSString *framePath = SSMockupFramePath(fileName);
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

#pragma mark - 套壳素材后台预缓存（夕熙定版）

// 安装/注销后后台把没缓存的素材逐个解码+生成蒙版落盘；全齐写完成标记
// （素材清单指纹），之后启动只做 stat 级核对、不再解码。清单变化（新装
// 素材包/导入/文件大小 mtime 变）指纹变、只补缺的。后台串行队列 +
// BACKGROUND QoS + 逐个 autoreleasepool 释放 + 间隔让步，不抢采集 60fps/
// 预览；内存告警立刻暂停并清内存缓存，120 秒后自动续补。跨进程 flock
// 防注入版多个宿主 App 同时扫同一份缓存。
#import <sys/file.h>
#import <fcntl.h>
#import <unistd.h>

static BOOL gSSPrecacheRunning = NO;
static BOOL gSSPrecachePending = NO;
static volatile BOOL gSSPrecacheMemoryPaused = NO;

static dispatch_queue_t SSPrecacheQueue(void) {
    static dispatch_queue_t queue = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.ntonia.scrollshot.precache",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,
                                                   QOS_CLASS_BACKGROUND, 0));
    });
    return queue;
}

static void SSPrecacheRun(void) {
    NSArray<NSDictionary *> *list = SSMockupList();
    NSString *dir = SSMaskCacheDirectory();
    if (!list.count || !dir.length) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    // 跨进程互斥：注入版每个宿主都会调，谁拿到锁谁扫，其余直接退，
    // 完成标记由持锁进程写。进程被杀 flock 自动释放，不留死锁。
    NSString *lockPath = [dir stringByAppendingPathComponent:@".precache.lock"];
    int lockFd = open(lockPath.fileSystemRepresentation, O_CREAT | O_RDWR, 0644);
    if (lockFd < 0) return;
    if (flock(lockFd, LOCK_EX | LOCK_NB) != 0) { close(lockFd); return; }

    NSMutableString *fingerprint = [NSMutableString string];
    NSMutableArray<NSDictionary *> *missing = [NSMutableArray array];
    for (NSDictionary *item in list) {
        NSString *file = item[@"file"];
        NSString *path = SSMockupFramePath(file);
        NSArray *screenArr = item[@"screen"];
        if (!file.length || !path.length || screenArr.count != 4) continue;
        NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
        if (!attrs) continue;
        CGSize pngSize = SSPNGPixelSize(path);
        if (pngSize.width < 1 || pngSize.height < 1) continue;
        [fingerprint appendFormat:@"%@|%@|%lux%lu|%@|%llu|%lld\n", file, path,
         (unsigned long)pngSize.width, (unsigned long)pngSize.height,
         [screenArr componentsJoinedByString:@","],
         [attrs[NSFileSize] unsignedLongLongValue],
         (long long)[attrs[NSFileModificationDate] timeIntervalSince1970]];
        NSString *key = SSMaskCacheKey(file, path,
                                       (size_t)pngSize.width, (size_t)pngSize.height);
        NSString *maskPath = [[dir stringByAppendingPathComponent:key]
                              stringByAppendingPathExtension:@"png"];
        // 无透明开口的素材生成不了蒙版，落 .nomask 标记算已处理，
        // 不然每次启动都对它重解码一遍；文件变了 key 变、自动重试。
        NSString *noMaskPath = [[dir stringByAppendingPathComponent:key]
                                stringByAppendingPathExtension:@"nomask"];
        if ([fm fileExistsAtPath:maskPath] || [fm fileExistsAtPath:noMaskPath])
            continue;
        [missing addObject:@{@"file": file, @"path": path,
                             @"screen": screenArr, @"noMask": noMaskPath}];
    }

    NSString *markerPath = [dir stringByAppendingPathComponent:@"precache-complete.txt"];
    if (!missing.count) {
        // 全齐：指纹对上就什么都不做；对不上（清单变过但缓存恰好齐）
        // 更新标记，之后停止检查。
        NSString *done = [NSString stringWithContentsOfFile:markerPath
                                                   encoding:NSUTF8StringEncoding error:nil];
        if (![done isEqualToString:fingerprint])
            [fingerprint writeToFile:markerPath atomically:YES
                            encoding:NSUTF8StringEncoding error:nil];
        flock(lockFd, LOCK_UN); close(lockFd);
        return;
    }

    BOOL completed = YES;
    for (NSDictionary *job in missing) {
        if (gSSPrecacheMemoryPaused) { completed = NO; break; }
        @autoreleasepool {
            // 本地解码不进壳图内存缓存，逐个释放；蒙版生成内部绘制
            // 强制整图解码并落盘，内存缓存只留最近 4 张（NSCache 上限）。
            UIImage *frame = [UIImage imageWithContentsOfFile:job[@"path"]];
            NSArray *s = job[@"screen"];
            UIImage *mask = frame.CGImage
                ? SSMockupEraseMask(job[@"file"], frame.CGImage,
                                    [s[0] intValue], [s[1] intValue],
                                    [s[2] intValue], [s[3] intValue])
                : nil;
            if (!mask)
                [[NSData data] writeToFile:job[@"noMask"] atomically:YES];
        }
        usleep(30000); // 让步 30ms：后台补缓存不跟采集/预览抢 CPU 与 IO
    }
    if (completed)
        [fingerprint writeToFile:markerPath atomically:YES
                        encoding:NSUTF8StringEncoding error:nil];
    flock(lockFd, LOCK_UN); close(lockFd);
}

void SSMockupPrecacheAll(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
                        object:nil queue:nil
                    usingBlock:^(__unused NSNotification *note) {
            gSSPrecacheMemoryPaused = YES;
            [SSFrameCache() removeAllObjects];
            [SSMaskCache() removeAllObjects];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_SEC),
                           SSPrecacheQueue(), ^{
                gSSPrecacheMemoryPaused = NO;
                SSMockupPrecacheAll();
            });
        }];
    });
    @synchronized (SSPrecacheQueue()) {
        if (gSSPrecacheRunning) { gSSPrecachePending = YES; return; }
        gSSPrecacheRunning = YES;
    }
    dispatch_async(SSPrecacheQueue(), ^{
        SSPrecacheRun();
        BOOL pending = NO;
        @synchronized (SSPrecacheQueue()) {
            gSSPrecacheRunning = NO;
            pending = gSSPrecachePending;
            gSSPrecachePending = NO;
        }
        if (pending) SSMockupPrecacheAll();
    });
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
    // 内容四边外扩 2px 到壳边框底下（Duo 宽屏自适应白边盖缝，同截图
    // 工具）：屏幕区落点分数像素时边缘列半格覆盖+壳内缘半透叠不满，
    // 白底透出白细线。外扩后边缘列满 alpha，蒙版擦壳外/圆角外、壳段
    // 盖住外扩部分，内容仅拉伸 4px 不可察、壳不变形。
    CGContextSaveGState(ctx);
    CGRect contentRect = CGRectInset(CGRectMake(x0, footH, screenW, longH),
                                     -2.0, -2.0);
    CGContextClipToRect(ctx, contentRect);
    CGContextDrawImage(ctx, contentRect, shot);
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

        // 内容外扩 2 输出像素盖缝（Duo 白边，同全图口径）。
        CGRect hole = CGRectInset(CGRectMake(x0 * scale, y0 * scale,
                                             screenW * scale, longH * scale),
                                  -2.0, -2.0);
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

BOOL SSMockupGeometry(NSString *fileName, CGSize sourceSize,
                      CGRect * _Nullable outHoleNormalized,
                      CGSize * _Nullable outFramedSize) {
    if (fileName.length == 0 || sourceSize.width <= 0 || sourceSize.height <= 0)
        return NO;
    NSDictionary *item = SSManifest()[fileName];
    if (![item isKindOfClass:[NSDictionary class]]) return NO;
    NSArray *sizeArr = item[@"size"], *screenArr = item[@"screen"];
    if (sizeArr.count != 2 || screenArr.count != 4) return NO;
    CGFloat W = [sizeArr[0] doubleValue], H = [sizeArr[1] doubleValue];
    CGFloat x0 = [screenArr[0] doubleValue], y0 = [screenArr[1] doubleValue];
    CGFloat x1 = [screenArr[2] doubleValue], y1 = [screenArr[3] doubleValue];
    CGFloat screenW = x1 - x0;
    if (W <= 0 || H <= 0 || screenW <= 0 || y1 <= y0) return NO;
    // 与 SSApplyMockupFrame 同式：开口高 = 原图高 × screenW/原图宽，
    // 输出高 = 顶带 y0 + 开口高 + 底带 (H-y1)。
    CGFloat longH = lrint(sourceSize.height * screenW / sourceSize.width);
    CGFloat outH = y0 + longH + (H - y1);
    if (longH <= 0 || outH <= 0) return NO;
    if (outHoleNormalized)
        *outHoleNormalized = CGRectMake(x0 / W, y0 / outH,
                                        screenW / W, longH / outH);
    if (outFramedSize) *outFramedSize = CGSizeMake(W, outH);
    return YES;
}

// 面纱几何四角：cfg 素材跟 cfg quad、长截图素材跟 manifest screen
// 矩形，归一化到输出图。合成是顶带+侧轨拉伸+底带、内容方框满屏
// 进屏幕区再蒙版擦开口外，不是透视拉伸 quad：quad 斜边只在顶/底
// 带原样保留，绝不能按延伸带比例纵向拉伸——斜壳顶角会被拉到长图
// 中段、面纱形状跟实际开口对不上（矩形角探出压背景/缺角压不到）。
// 故 quad 点按所在端映射：顶端点 y 原样、底端点 y 平移到底带，
// 中间侧边由编辑器开口蒙版（壳 alpha）严格把关，只压屏幕区原图。
BOOL SSMockupQuadNormalized(NSString *fileName, CGSize sourceSize,
                            NSArray<NSNumber *> *_Nullable *_Nullable outQuad) {
    CGRect hole; CGSize framed;
    if (!SSMockupGeometry(fileName, sourceSize, &hole, &framed))
        return NO;
    NSDictionary *item = SSManifest()[fileName];
    NSArray *sizeArr = item[@"size"], *screenArr = item[@"screen"];
    NSArray *quad = item[@"quad"];
    if (sizeArr.count != 2 || screenArr.count != 4) return NO;
    CGFloat W = [sizeArr[0] doubleValue], H = [sizeArr[1] doubleValue];
    CGFloat x0 = [screenArr[0] doubleValue], y0 = [screenArr[1] doubleValue];
    CGFloat x1 = [screenArr[2] doubleValue], y1 = [screenArr[3] doubleValue];
    CGFloat topCut = item[@"topCut"] ? [item[@"topCut"] doubleValue] : y0;
    CGFloat bottomCut = item[@"bottomCut"] ? [item[@"bottomCut"] doubleValue] : y1;
    if (topCut < y0 || topCut > y1) topCut = y0;
    if (bottomCut < topCut || bottomCut > y1) bottomCut = y1;
    CGFloat outH = framed.height;
    CGFloat railBottom = outH - (H - bottomCut);
    double pts[8];
    if ([quad isKindOfClass:[NSArray class]] && quad.count == 8) {
        for (int i = 0; i < 8; i++) pts[i] = [quad[i] doubleValue];
    } else {
        pts[0] = x0; pts[1] = y0; pts[2] = x1; pts[3] = y0;
        pts[4] = x1; pts[5] = y1; pts[6] = x0; pts[7] = y1;
    }
    NSMutableArray<NSNumber *> *nums = [NSMutableArray arrayWithCapacity:8];
    for (int i = 0; i < 4; i++) {
        double px = pts[2 * i], py = pts[2 * i + 1];
        double oy;
        if (py <= topCut) oy = py;
        else if (py >= bottomCut) oy = py + (outH - H);
        else if (py - topCut <= bottomCut - py) oy = py; // 顶端斜边原样
        else oy = railBottom - (bottomCut - py);        // 底端斜边原样
        [nums addObject:@(px / W)];
        [nums addObject:@(oy / outH)];
    }
    if (outQuad) *outQuad = [nums copy];
    return YES;
}

UIImage *_Nullable SSMockupShellCanvasImage(NSString *fileName, CGSize sourceSize,
                                  CGSize maxSize) {
    if (fileName.length == 0 || sourceSize.width <= 0 || sourceSize.height <= 0)
        return nil;
    // 透明原图走同一合成管线：开口/壳外保持透明，只剩壳本体（顶/底
    // 带+侧轨拉伸与真套壳逐像素同几何）。透明图按比例缩小不改开口
    // 高占比，省内存；maxSize 与预览合成同口径，壳图与预览底图对齐，
    // 全图渲染时按归一化拉伸色调图仍对齐。
    CGFloat factor = MIN(1.0, 512.0 / sourceSize.width);
    CGSize clearSize = CGSizeMake(MAX(1.0, floor(sourceSize.width * factor)),
                                  MAX(1.0, floor(sourceSize.height * factor)));
    UIGraphicsImageRendererFormat *format =
        [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0; format.opaque = NO;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer =
        [[UIGraphicsImageRenderer alloc] initWithSize:clearSize format:format];
    UIImage *clear = [renderer imageWithActions:
        ^(UIGraphicsImageRendererContext *ctx) { (void)ctx; }];
    if (!clear.CGImage) return nil;
    UIImage *shell = maxSize.width > 0
        ? SSMockupPreviewImage(clear, fileName, maxSize)
        : SSApplyMockupFrame(clear, fileName);
    return (shell && shell != clear) ? shell : nil;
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

#pragma mark - 长按放大单开展示（原生弹窗式过渡，松手关闭）

// 旧版选择列表根本没有长按代码：长按落到系统表格拖放/上下文菜单交互，
// 在设置（Preferences 导航栈）/宿主 App 里与宿主交互打架闪退；搜索重排
// 时 indexPath 还可能越界。现在长按由自有手势接管，系统拖放/上下文菜单
// 关死，所有 indexPath 先验界，预览 overlay 不拦截触摸保证松手能关闭。
static UIView *gSSPreviewOverlay = nil;
static UIView *gSSPreviewCard = nil;
static CGRect gSSPreviewSourceRect;
static NSUInteger gSSPreviewToken = 0;
static BOOL gSSPreviewDismissing = NO;

void SSMockupPreviewHide(void) {
    if (!gSSPreviewOverlay || gSSPreviewDismissing) return;
    gSSPreviewDismissing = YES;
    gSSPreviewToken++;
    UIView *overlay = gSSPreviewOverlay;
    UIView *card = gSSPreviewCard;
    CGRect source = gSSPreviewSourceRect;
    gSSPreviewOverlay = nil;
    gSSPreviewCard = nil;
    [UIView animateWithDuration:0.28 delay:0
        usingSpringWithDamping:0.9 initialSpringVelocity:0.2
        options:UIViewAnimationOptionBeginFromCurrentState |
                UIViewAnimationOptionAllowUserInteraction
        animations:^{
            overlay.alpha = 0.0;
            if (!CGRectIsEmpty(source) && card.bounds.size.width > 1) {
                CGFloat sc = MIN(source.size.width / card.bounds.size.width,
                                 source.size.height / card.bounds.size.height);
                card.transform = CGAffineTransformMakeScale(MAX(sc, 0.05), MAX(sc, 0.05));
                card.center = CGPointMake(CGRectGetMidX(source), CGRectGetMidY(source));
            }
            card.alpha = 0.0;
        } completion:^(__unused BOOL finished) {
            [overlay removeFromSuperview];
            gSSPreviewDismissing = NO;
        }];
}

void SSMockupPreviewShowFromView(UIView *sourceView, NSDictionary *item) {
    if (!sourceView || ![item isKindOfClass:[NSDictionary class]]) return;
    NSString *file = [item[@"file"] isKindOfClass:[NSString class]] ? item[@"file"] : nil;
    if (!file.length) return;
    UIWindow *window = sourceView.window;
    if (!window) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows)
                if (w.isKeyWindow) { window = w; break; }
            if (window) break;
        }
    }
    if (!window) return;
    if (gSSPreviewOverlay) { // 上一张还没退完先硬清，绝不叠两张
        [gSSPreviewOverlay removeFromSuperview];
        gSSPreviewOverlay = nil; gSSPreviewCard = nil; gSSPreviewDismissing = NO;
    }
    NSUInteger token = ++gSSPreviewToken;
    CGRect bounds = window.bounds;
    CGRect sourceRect = [sourceView convertRect:sourceView.bounds toView:window];
    gSSPreviewSourceRect = sourceRect;

    UIView *overlay = [[UIView alloc] initWithFrame:bounds];
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth |
                               UIViewAutoresizingFlexibleHeight;
    overlay.userInteractionEnabled = NO; // 松手事件必须回到长按手势
    overlay.alpha = 0.0;
    UIVisualEffectView *blur = [[UIVisualEffectView alloc]
        initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    blur.frame = bounds;
    blur.autoresizingMask = overlay.autoresizingMask;
    [overlay addSubview:blur];

    UIImage *thumb = SSMockupThumbnail(file);
    CGSize imageSize = thumb.size;
    if (imageSize.width < 1 || imageSize.height < 1) imageSize = CGSizeMake(3, 4);
    // 整个机壳完整显示：四边留边距，绝不铺满裁切。
    CGFloat maxW = bounds.size.width - 96.0;
    CGFloat maxH = bounds.size.height * 0.70;
    CGFloat scale = MIN(maxW / imageSize.width, maxH / imageSize.height);
    CGSize fitted = CGSizeMake(imageSize.width * scale, imageSize.height * scale);
    CGFloat cardW = fitted.width + 36.0;
    CGFloat cardH = fitted.height + 36.0 + 40.0;
    CGRect finalFrame = CGRectMake((bounds.size.width - cardW) / 2.0,
                                   (bounds.size.height - cardH) / 2.0,
                                   cardW, cardH);

    UIView *card = [[UIView alloc] initWithFrame:finalFrame];
    // 用 transform 整体缩放动画，子视图布局不动，避免 autoresizing 拉伸溢出裁切。
    CGFloat startScale = 0.1;
    if (!CGRectIsEmpty(sourceRect))
        startScale = MAX(MIN(sourceRect.size.width / cardW,
                             sourceRect.size.height / cardH), 0.05);
    card.center = CGPointMake(CGRectGetMidX(sourceRect), CGRectGetMidY(sourceRect));
    card.transform = CGAffineTransformMakeScale(startScale, startScale);
    card.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    card.layer.cornerRadius = 28.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.shadowColor = UIColor.blackColor.CGColor;
    card.layer.shadowOpacity = 0.28;
    card.layer.shadowRadius = 30.0;
    card.layer.shadowOffset = CGSizeMake(0, 12);
    card.clipsToBounds = NO;
    UIImageView *imageView = [[UIImageView alloc]
        initWithFrame:CGRectMake(18, 18, fitted.width, fitted.height)];
    imageView.contentMode = UIViewContentModeScaleAspectFit;
    imageView.image = thumb;
    [card addSubview:imageView];
    UILabel *name = [[UILabel alloc]
        initWithFrame:CGRectMake(12, cardH - 40.0, cardW - 24.0, 28.0)];
    name.text = SSMockupDisplayName(item);
    name.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    name.textColor = UIColor.labelColor;
    name.textAlignment = NSTextAlignmentCenter;
    name.lineBreakMode = NSLineBreakByTruncatingTail;
    [card addSubview:name];
    [overlay addSubview:card];
    [window addSubview:overlay];
    gSSPreviewOverlay = overlay;
    gSSPreviewCard = card;

    // 先缩略图弹簧放大（原生弹窗手感），大图后台解码好再无缝换上。
    [UIView animateWithDuration:0.45 delay:0
        usingSpringWithDamping:0.82 initialSpringVelocity:0.6
        options:UIViewAnimationOptionAllowUserInteraction
        animations:^{
            overlay.alpha = 1.0;
            card.transform = CGAffineTransformIdentity;
            card.center = CGPointMake(CGRectGetMidX(finalFrame),
                                      CGRectGetMidY(finalFrame));
        } completion:nil];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *full = SSMockupShellImage(file, 1400.0);
        if (!full) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token == gSSPreviewToken && gSSPreviewOverlay == overlay)
                imageView.image = full;
        });
    });
}

