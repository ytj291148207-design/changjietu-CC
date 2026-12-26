#import <ReplayKit/ReplayKit.h>
#import <Foundation/Foundation.h>
#import <CoreImage/CoreImage.h>
#import <CoreVideo/CoreVideo.h>
#import <CoreMedia/CoreMedia.h>
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>

// Broadcast Upload Extension (Plan A):
// While a ReplayKit system broadcast is running, this extension watches the
// screen sample buffers. It stores a JPEG frame whenever the page actually
// changes (cheap 36x78 green-channel thumbnail diff, checked at most 10x/s).
// Stitching is done later in the main app (which has a much larger memory
// budget than the 50 MB extension limit). Everything is shared through the
// App Group container: <group>/BroadcastCapture/frame_###.jpg + manifest.json

static NSString * const kSBCaptureDirName = @"BroadcastCapture";
static const NSInteger kSBMaxFrames = 80;
static const NSTimeInterval kSBCheckInterval = 0.1;
static const int kSBThumbW = 36;
static const int kSBThumbH = 78;

@interface SampleHandler : RPBroadcastSampleHandler {
    CIContext *_ciContext;
    CGColorSpaceRef _colorSpace;
    NSString *_captureDir;
    NSString *_captureID;
    NSTimeInterval _startedAt;
    NSInteger _savedFrames;
    CFTimeInterval _lastCheckTime;
    uint8_t _lastThumb[kSBThumbW * kSBThumbH];
    BOOL _hasLastThumb;
    BOOL _finalized;
    NSInteger _frameWidth;
    NSInteger _frameHeight;
}
@end

@implementation SampleHandler

- (void)broadcastStartedWithSetupInfo:(NSDictionary<NSString *, NSObject *> *)setupInfo {
    _ciContext = [CIContext contextWithOptions:nil];
    if (!_colorSpace) _colorSpace = CGColorSpaceCreateDeviceRGB();
    _savedFrames = 0;
    _hasLastThumb = NO;
    _finalized = NO;
    _lastCheckTime = 0;
    _frameWidth = 0;
    _frameHeight = 0;
    _startedAt = [NSDate date].timeIntervalSince1970;
    _captureID = [NSString stringWithFormat:@"%.0f", _startedAt * 1000.0];

    NSURL *group = [[NSFileManager defaultManager] containerURLForSecurityApplicationGroupIdentifier:@"group.com.ntonia.scrollshot"];
    if (!group) {
        NSLog(@"[ScrollshotBroadcast] App Group container unavailable (group.com.ntonia.scrollshot); capture disabled");
        _captureDir = nil;
        return;
    }
    _captureDir = [group.path stringByAppendingPathComponent:kSBCaptureDirName];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:_captureDir error:nil];
    [fm createDirectoryAtPath:_captureDir withIntermediateDirectories:YES attributes:nil error:nil];
    [self writeManifestFinished:NO];
    NSLog(@"[ScrollshotBroadcast] started dir=%@ id=%@", _captureDir, _captureID);
}

- (void)writeManifestFinished:(BOOL)finished {
    if (_captureDir.length == 0) return;
    NSMutableDictionary *manifest = [@{
        @"version": @1,
        @"id": _captureID ?: @"",
        @"startedAt": @(_startedAt),
        @"finished": @(finished),
        @"frames": @(_savedFrames),
        @"width": @(_frameWidth),
        @"height": @(_frameHeight)
    } mutableCopy];
    if (finished) manifest[@"finishedAt"] = @([NSDate date].timeIntervalSince1970);
    NSData *data = [NSJSONSerialization dataWithJSONObject:manifest options:0 error:NULL];
    if (data) [data writeToFile:[_captureDir stringByAppendingPathComponent:@"manifest.json"] atomically:YES];
}

- (void)broadcastPaused {
    NSLog(@"[ScrollshotBroadcast] paused");
}

- (void)broadcastResumed {
    NSLog(@"[ScrollshotBroadcast] resumed");
}

- (void)processSampleBuffer:(CMSampleBufferRef)sampleBuffer withType:(RPSampleBufferType)sampleBufferType {
    if (sampleBufferType != RPSampleBufferTypeVideo) return;
    if (_captureDir.length == 0 || _finalized) return;
    CVImageBufferRef imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (!imageBuffer) return;
    CVPixelBufferRef pixelBuffer = (CVPixelBufferRef)imageBuffer;

    CFTimeInterval now = CACurrentMediaTime();
    if (now - _lastCheckTime < kSBCheckInterval) return;
    _lastCheckTime = now;

    int width = (int)CVPixelBufferGetWidth(pixelBuffer);
    int height = (int)CVPixelBufferGetHeight(pixelBuffer);
    if (width < 200 || height < 400) return;
    if (_frameWidth == 0) { _frameWidth = width; _frameHeight = height; }

    // Quick change detection on 32BGRA buffers (the common ReplayKit format).
    OSType format = CVPixelBufferGetPixelFormatType(pixelBuffer);
    if (format == kCVPixelFormatType_32BGRA) {
        uint8_t thumb[kSBThumbW * kSBThumbH];
        CVPixelBufferLockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
        const uint8_t *base = (const uint8_t *)CVPixelBufferGetBaseAddress(pixelBuffer);
        size_t bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer);
        BOOL sampled = (base != NULL);
        if (sampled) {
            for (int ty = 0; ty < kSBThumbH; ty++) {
                int sy = (int)(((double)ty + 0.5) * (double)height / (double)kSBThumbH);
                if (sy >= height) sy = height - 1;
                for (int tx = 0; tx < kSBThumbW; tx++) {
                    int sx = (int)(((double)tx + 0.5) * (double)width / (double)kSBThumbW);
                    if (sx >= width) sx = width - 1;
                    thumb[ty * kSBThumbW + tx] = base[(size_t)sy * bytesPerRow + (size_t)sx * 4 + 1];
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
        if (sampled) {
            if (_hasLastThumb) {
                double difference = 0.0;
                int count = kSBThumbW * kSBThumbH;
                for (int i = 0; i < count; i++) difference += fabs((double)thumb[i] - (double)_lastThumb[i]);
                difference /= (double)count;
                if (difference < 1.1) return; // page has not moved
            }
            memcpy(_lastThumb, thumb, sizeof(thumb));
            _hasLastThumb = YES;
        }
    }

    if (_savedFrames >= kSBMaxFrames) return;

    CIImage *image = [CIImage imageWithCVPixelBuffer:pixelBuffer];
    if (!image) return;
    NSString *name = [NSString stringWithFormat:@"frame_%03ld.jpg", (long)(_savedFrames + 1)];
    NSURL *url = [[NSURL fileURLWithPath:_captureDir] URLByAppendingPathComponent:name];
    BOOL written = NO;
    @try {
        written = [_ciContext writeJPEGRepresentationOfImage:image
                                                       toURL:url
                                                  colorSpace:_colorSpace
                                                     options:@{ (id)kCGImageDestinationLossyCompressionQuality: @0.9 }
                                                       error:NULL];
    } @catch (__unused NSException *exception) {
        written = NO;
    }
    if (!written) {
        NSLog(@"[ScrollshotBroadcast] JPEG write failed for %@", name);
        return;
    }
    _savedFrames++;
    [self writeManifestFinished:NO];
    if (_savedFrames == 1 || _savedFrames % 10 == 0) {
        NSLog(@"[ScrollshotBroadcast] saved %ld frames", (long)_savedFrames);
    }
}

- (void)finalizeCapture {
    if (_finalized) return;
    _finalized = YES;
    [self writeManifestFinished:YES];
    NSLog(@"[ScrollshotBroadcast] finished frames=%ld size=%ldx%ld", (long)_savedFrames, (long)_frameWidth, (long)_frameHeight);
}

- (void)broadcastFinished {
    [self finalizeCapture];
}

- (void)finishBroadcastWithError:(NSError *)error {
    [self finalizeCapture];
    [super finishBroadcastWithError:error];
}

@end
