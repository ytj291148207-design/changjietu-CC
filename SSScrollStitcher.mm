#import "SSScrollStitcher.h"
#import <algorithm>
#import <cmath>
#import <cstring>
#import <vector>

// ScrollshotCC stitcher v2 (2026-12-27 rewrite).
// Goals: fast flings never stall, both directions, hard-stitch fallback.
// Matching runs on a 192px-wide grayscale copy; canvas stays full-res.

static void SSProviderRelease(void *info, const void *data, size_t size) {
    (void)data; (void)size;
    if (info) CFRelease((CFTypeRef)info);
}

static const int kMatchW = 192;

// 安全区（开发者模式可调，配置层实现，带缓存防抖）：
// 0 上写入% 1 下写入% 2 右% 3 左% 4 匹配带上% 5 匹配带下%
extern "C" double SSSafeZonePercent(NSInteger which);

struct Gray {
    std::vector<uint8_t> px;
    int w = 0, h = 0;
};

static Gray SSGray(const uint8_t *src, int w, int h) {
    Gray g;
    g.w = kMatchW;
    g.h = std::max(1, (int)lrint((double)h * kMatchW / w));
    g.px.resize((size_t)g.w * g.h);
    for (int y = 0; y < g.h; y++) {
        int sy = (int)((double)y * h / g.h);
        const uint8_t *row = src + (size_t)sy * w * 4;
        for (int x = 0; x < g.w; x++) {
            int sx = (int)((double)x * w / g.w);
            const uint8_t *p = row + (size_t)sx * 4; // BGRA
            g.px[(size_t)y * g.w + x] = (uint8_t)((p[2] * 77 + p[1] * 150 + p[0] * 29) >> 8);
        }
    }
    return g;
}

// ZNCC of b shifted by dy rows against a, content band only.
static double SSZNCC(const Gray &a, const Gray &b, int dy) {
    int top = (int)(a.h * SSSafeZonePercent(4) / 100.0);
    int bottom = (int)(a.h * SSSafeZonePercent(5) / 100.0);
    int lo = std::max(top, top - dy), hi = std::min(bottom, bottom - dy);
    if (hi - lo < 24) return -2.0;
    double sa = 0, sb = 0, saa = 0, sbb = 0, sab = 0;
    long n = 0;
    for (int y = lo; y < hi; y += 2) {
        const uint8_t *ra = &a.px[(size_t)y * a.w];
        const uint8_t *rb = &b.px[(size_t)(y + dy) * b.w];
        int x0 = std::max(8, (int)(a.w * SSSafeZonePercent(3) / 100.0));
        int x1 = std::min(a.w - 8, a.w - (int)(a.w * SSSafeZonePercent(2) / 100.0));
        for (int x = x0; x < x1; x += 2) {
            double va = ra[x], vb = rb[x];
            sa += va; sb += vb; saa += va * va; sbb += vb * vb; sab += va * vb; n++;
        }
    }
    if (!n) return -2.0;
    double ma = sa / n, mb = sb / n;
    double va = saa / n - ma * ma, vb = sbb / n - mb * mb;
    if (va < 4.0 || vb < 4.0) return -2.0;
    return (sab / n - ma * mb) / sqrt(va * vb);
}

@interface SSScrollStitcher ()
@property(nonatomic, strong) NSMutableData *canvas;
@property(nonatomic, strong) NSData *lastFrame;
@property(nonatomic) Gray lastGray;
@property(nonatomic) NSInteger width, height, distance, totalRows, count;
@property(nonatomic) double velocity; // full-res rows per frame, EMA
@property(nonatomic) BOOL started, finished;
@end

@implementation SSScrollStitcher
- (NSUInteger)frameCount { return (NSUInteger)self.count; }
- (NSInteger)contentDistance { return self.distance; }

- (BOOL)appendImage:(UIImage *)image {
    if (self.finished || !image.CGImage) return NO;
    CGImageRef cg = image.CGImage;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    NSMutableData *data = [NSMutableData dataWithLength:w * h * 4];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(data.mutableBytes, w, h, 8, w * 4, cs,
                                             kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(cs);
    if (!ctx) return NO;
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
    CGContextRelease(ctx);
    return [self appendFrame:data width:(int)w height:(int)h];
}

- (BOOL)appendPixels:(const uint8_t *)pixels bytesPerRow:(size_t)bpr width:(int)w height:(int)h {
    if (self.finished || !pixels || w < 1 || h < 1 || bpr < (size_t)w * 4) return NO;
    NSMutableData *frame = [NSMutableData dataWithLength:(size_t)w * h * 4];
    uint8_t *dst = (uint8_t *)frame.mutableBytes;
    for (int y = 0; y < h; y++) memcpy(dst + (size_t)y * w * 4, pixels + (size_t)y * bpr, (size_t)w * 4);
    return [self appendFrame:frame width:w height:h];
}

- (BOOL)appendFrame:(NSData *)frame width:(int)w height:(int)h {
    if (!self.started) {
        self.width = w; self.height = h;
        self.canvas = [frame mutableCopy];
        {   // 首帧左右安全区用相邻列填充，去掉滚动条
            uint8_t *cb = (uint8_t *)self.canvas.mutableBytes;
            int lx = (int)(w * SSSafeZonePercent(3) / 100.0);
            int rx = w - (int)(w * SSSafeZonePercent(2) / 100.0);
            for (int y = 0; y < h; y++) {
                uint8_t *row = cb + (size_t)y * w * 4;
                for (int x = 0; x < lx && lx < w; x++) memcpy(row + (size_t)x * 4, row + (size_t)lx * 4, 4);
                for (int x = rx; x < w && rx > 0; x++) memcpy(row + (size_t)x * 4, row + (size_t)(rx - 1) * 4, 4);
            }
        }
        self.lastFrame = frame;
        self.lastGray = SSGray((const uint8_t *)frame.bytes, w, h);
        self.distance = 0; self.totalRows = h; self.count = 1;
        self.velocity = 0; self.started = YES;
        return YES;
    }
    if (w != self.width || h != self.height) return NO;
    Gray gray = SSGray((const uint8_t *)frame.bytes, w, h);
    double scale = (double)h / gray.h; // gray rows -> full rows
    int maxD = gray.h * 62 / 100;
    int predicted = (int)lrint(-self.velocity / scale); // dy sign is opposite scroll delta

    // Coarse search: window around prediction first, full range fallback.
    auto search = [&](int center, int radius, int step, double &bestQ) {
        int best = center; bestQ = -2.0;
        for (int d = std::max(-maxD, center - radius); d <= std::min(maxD, center + radius); d += step) {
            double q = SSZNCC(self.lastGray, gray, d);
            // Slight preference for predicted motion breaks repeated-row ties.
            double adj = q - 0.0004 * std::abs(d - predicted);
            if (adj > bestQ) { bestQ = adj; best = d; }
        }
        return best;
    };
    double q = -2.0;
    int dy = search(predicted, std::max(24, gray.h / 8), 2, q);
    if (q < 0.72) {
        double q2; int dy2 = search(0, maxD, 3, q2);
        if (q2 > q) { q = q2; dy = dy2; }
    }
    double qf; dy = search(dy, 3, 1, qf); q = std::max(q, qf);

    NSInteger delta;
    if (q >= 0.45) {
        delta = (NSInteger)lrint(-dy * scale);
        // Full-res refinement: gray rows quantize delta to ~6px steps,
        // which ghosts text at seams. Search +-8 full rows by row diff.
        const uint8_t *fa = (const uint8_t *)self.lastFrame.bytes;
        const uint8_t *fb = (const uint8_t *)frame.bytes;
        NSInteger bestDelta = delta; double bestErr = 1e18;
        for (NSInteger cand = delta - 8; cand <= delta + 8; cand++) {
            double err = 0; long n = 0;
            int top = h * 20 / 100, bottom = h * 80 / 100;
            for (int y = top; y < bottom; y += 6) {
                NSInteger by = y - cand;
                if (by < 0 || by >= h) continue;
                const uint8_t *ra = fa + (size_t)y * w * 4;
                const uint8_t *rb = fb + (size_t)by * w * 4;
                int rx0 = std::max(40, (int)(w * SSSafeZonePercent(3) / 100.0));
                int rx1 = std::min(w - 40, w - (int)(w * SSSafeZonePercent(2) / 100.0));
                for (int x = rx0; x < rx1; x += 24) {
                    err += std::abs((int)ra[x * 4 + 1] - (int)rb[x * 4 + 1]);
                    n++;
                }
            }
            if (n && err / n < bestErr) { bestErr = err / n; bestDelta = cand; }
        }
        delta = bestDelta;
    } else if (std::abs(self.velocity) > 2.0) {
        // Hard stitch: matcher lost it (too fast / blank), trust velocity.
        delta = (NSInteger)lrint(std::max(-0.62 * h, std::min(0.62 * h, self.velocity)));
    } else {
        return NO; // genuinely static or unmatchable with no motion
    }
    if (std::abs(delta) < 2) { self.lastGray = gray; self.lastFrame = frame; return NO; }

    self.velocity = self.velocity * 0.55 + (double)delta * 0.45;
    NSInteger next = self.distance + delta;
    size_t rowBytes = (size_t)w * 4;
    NSInteger maxRows = (NSInteger)(320.0 * 1024 * 1024 / rowBytes);
    if (next < 0) { // prepend
        NSInteger add = -next;
        if (self.totalRows + add > maxRows) return NO;
        NSMutableData *grown = [NSMutableData dataWithLength:(size_t)(self.totalRows + add) * rowBytes];
        memcpy((uint8_t *)grown.mutableBytes + (size_t)add * rowBytes, self.canvas.bytes,
               (size_t)self.totalRows * rowBytes);
        self.canvas = grown;
        self.totalRows += add;
        next = 0;
    }
    if (next + h > maxRows) return NO;
    if (next + h > self.totalRows) {
        self.canvas.length = (size_t)(next + h) * rowBytes;
        self.totalRows = next + h;
    }
    // Write content band only; fixed top/bottom chrome comes from edges.
    NSInteger top = (NSInteger)(h * SSSafeZonePercent(0) / 100.0);
    NSInteger bottom = h - (NSInteger)(h * SSSafeZonePercent(1) / 100.0);
    uint8_t *dst = (uint8_t *)self.canvas.mutableBytes;
    const uint8_t *src = (const uint8_t *)frame.bytes;
    if (next == 0) top = 0;
    if (next + h >= self.totalRows) bottom = h;
    if (bottom > top) {
        int lx = (int)(w * SSSafeZonePercent(3) / 100.0);
        int rx = w - (int)(w * SSSafeZonePercent(2) / 100.0);
        if (lx < 0) lx = 0; if (rx > w) rx = w; if (rx <= lx) { lx = 0; rx = w; }
        for (NSInteger y = top; y < bottom; y++) {
            uint8_t *drow = dst + (size_t)(next + y) * rowBytes;
            const uint8_t *srow = src + (size_t)y * rowBytes;
            memcpy(drow + (size_t)lx * 4, srow + (size_t)lx * 4, (size_t)(rx - lx) * 4);
            for (int x = 0; x < lx; x++) memcpy(drow + (size_t)x * 4, drow + (size_t)lx * 4, 4);
            for (int x = rx; x < w; x++) memcpy(drow + (size_t)x * 4, drow + (size_t)(rx - 1) * 4, 4);
        }
    }
    self.distance = next;
    self.lastFrame = frame;
    self.lastGray = gray;
    self.count++;
    return YES;
}

- (UIImage *)imageFromCanvasRows:(NSInteger)rows {
    size_t rowBytes = (size_t)self.width * 4;
    if (rows > (NSInteger)(self.canvas.length / rowBytes)) rows = self.canvas.length / rowBytes;
    if (rows < 1) return nil;
    NSData *data = self.canvas;
    CFTypeRef owner = (__bridge_retained CFTypeRef)data;
    CGDataProviderRef provider = CGDataProviderCreateWithData((void *)owner, data.bytes,
                                                              (size_t)rows * rowBytes, SSProviderRelease);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGImageRef cg = CGImageCreate((size_t)self.width, (size_t)rows, 8, 32, rowBytes, cs,
                                  kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little,
                                  provider, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(cs); CGDataProviderRelease(provider);
    if (!cg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg scale:1 orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    return img;
}

- (UIImage *)previewImageWithMaxSize:(CGSize)maxSize {
    if (!self.started || self.finished || maxSize.width <= 0 || maxSize.height <= 0) return nil;
    // Sample canvas directly into the thumbnail: never materialize a
    // full-size image per frame, that was stalling capture at 60fps.
    CGFloat s = MIN(maxSize.width / self.width, maxSize.height / self.totalRows);
    if (s > 1) s = 1;
    int outW = std::max(1, (int)floor(self.width * s));
    int outH = std::max(1, (int)floor(self.totalRows * s));
    NSMutableData *thumb = [NSMutableData dataWithLength:(size_t)outW * outH * 4];
    const uint8_t *src = (const uint8_t *)self.canvas.bytes;
    uint8_t *dst = (uint8_t *)thumb.mutableBytes;
    size_t rowBytes = (size_t)self.width * 4;
    NSInteger availRows = self.canvas.length / rowBytes;
    for (int y = 0; y < outH; y++) {
        NSInteger sy = std::min<NSInteger>(availRows - 1, (NSInteger)(y / s));
        const uint8_t *srow = src + (size_t)sy * rowBytes;
        uint8_t *drow = dst + (size_t)y * outW * 4;
        for (int x = 0; x < outW; x++) {
            NSInteger sx = std::min<NSInteger>(self.width - 1, (NSInteger)(x / s));
            memcpy(drow + (size_t)x * 4, srow + (size_t)sx * 4, 4);
        }
    }
    CFTypeRef owner = (__bridge_retained CFTypeRef)thumb;
    CGDataProviderRef provider = CGDataProviderCreateWithData((void *)owner, thumb.bytes,
                                                              thumb.length, SSProviderRelease);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGImageRef cg = CGImageCreate((size_t)outW, (size_t)outH, 8, 32, (size_t)outW * 4, cs,
                                  kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little,
                                  provider, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(cs); CGDataProviderRelease(provider);
    if (!cg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg scale:1 orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    return img;
}

- (UIImage *)finish {
    if (!self.started) return nil;
    self.finished = YES;
    return [self imageFromCanvasRows:self.totalRows];
}
@end
