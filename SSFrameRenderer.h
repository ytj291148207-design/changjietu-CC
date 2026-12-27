#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SSFrameTemplate) {
    SSFrameTemplateNone = 0,
    SSFrameTemplateCard = 1,
    SSFrameTemplateNeon = 2,
    SSFrameTemplatePaper = 3,
    SSFrameTemplateCount = 4
};

NSString *SSFrameTemplateName(NSInteger templateIndex);
UIImage *SSApplyFrameTemplate(UIImage *screenshot, NSInteger templateIndex);

/// True when the optional mockup resource pack (or legacy bundled mockups) is installed.
BOOL SSMockupPackInstalled(void);
/// Sorted manifest entries of the real (decrypted) Picsew device mockups.
NSArray<NSDictionary *> *SSMockupList(void);
NSString *SSMockupDisplayName(NSDictionary *item);
UIImage *_Nullable SSMockupThumbnail(NSString *fileName);
/// Applies a real device mockup. The frame is stretched vertically so a long
/// screenshot fits inside the screen cut-out without distortion.
UIImage *SSApplyMockupFrame(UIImage *screenshot, NSString *fileName);
UIImage *_Nullable SSMockupPreviewImage(UIImage *screenshot, NSString *fileName, CGSize maxSize);
/// Preload frame PNG/manifest/radius so first preview composites instantly.
void SSWarmMockupCache(NSString *fileName);

NS_ASSUME_NONNULL_END