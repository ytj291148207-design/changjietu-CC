#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// High-resolution vertical-scroll stitcher adapted from ScrollShotCC 0.1.3.
@interface SSScrollStitcher : NSObject
@property (nonatomic, readonly) NSUInteger frameCount;
@property (nonatomic, readonly) NSInteger contentDistance;
/// Vertical offset matched for the most recent frame (0 when unmatched).
@property (nonatomic, readonly) NSInteger lastDelta;
- (BOOL)appendImage:(UIImage *)image;
- (BOOL)appendPixels:(const uint8_t *)pixels bytesPerRow:(size_t)bytesPerRow width:(int)width height:(int)height;
- (nullable UIImage *)previewImageWithMaxSize:(CGSize)size; // downsampled immutable preview; does not finish stitching
- (nullable UIImage *)finish;
@end

NS_ASSUME_NONNULL_END