#import "SBase.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFrameSettingsController : SBaseController <UIDocumentPickerDelegate>
@property (nonatomic, strong) SRowControl *mockupRow;
@property (nonatomic, copy) NSArray<SRowControl *> *templateRows;
@property (nonatomic, copy) NSArray<UIImageView *> *templateChecks;
@property (nonatomic) NSInteger selectedTemplate;
@end

@interface SAboutController : SBaseController
@end

NS_ASSUME_NONNULL_END
