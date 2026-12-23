#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// High-resolution vertical-scroll stitcher adapted from ScrollShotCC 0.1.3.
@interface SSScrollStitcher : NSObject
@property (nonatomic, readonly) NSUInteger frameCount;
@property (nonatomic, readonly) NSInteger contentDistance;
@property (nonatomic) NSTimeInterval idleTimeout; // default 2.3 seconds
- (BOOL)appendImage:(UIImage *)image;
- (BOOL)shouldAutoStop;
- (void)resumeAfterPauseForDuration:(NSTimeInterval)duration;
- (nullable UIImage *)previewImageWithMaxSize:(CGSize)size; // downsampled immutable preview; does not finish stitching
- (nullable UIImage *)finish;
@end

NS_ASSUME_NONNULL_END