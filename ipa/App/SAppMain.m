#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#import <ReplayKit/ReplayKit.h>
#import <QuartzCore/QuartzCore.h>
#import "SBase.h"
#import "WCConfig.h"
#import "SSScrollStitcher.h"
#import "SSFrameRenderer.h"
#import "SAppSettings.h"

static NSString * const kSCaptureDirectoryName = @"BroadcastCapture";
static NSString * const kSBroadcastExtensionID = @"com.ntonia.scrollshot.broadcast";
static NSString * const kSPasteboardMarkerType = @"com.ntonia.scrollshot.capture";

@interface SAppHomeController : SBaseController
@end

#pragma mark - App delegate

@interface SAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    SAppHomeController *home = [SAppHomeController new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:home];
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
    return YES;
}

- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    // scrollshot://start just opens the app to the home screen.
    NSLog(@"[ScrollshotIPA] openURL %@", url.absoluteString);
    return YES;
}

@end

#pragma mark - Home

@implementation SAppHomeController {
    UIStackView *_resultCard;
    UIImageView *_resultPreview;
    UILabel *_resultStatus;
    UIButton *_copyButton;
    UIButton *_saveButton;
    UIButton *_discardButton;
    SRowControl *_frameRow;
    SRowControl *_aboutRow;
    BOOL _processing;
    NSString *_pendingCaptureID;
    UIImage *_pendingResult;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SAppDisplayName;

    [self.stack addArrangedSubview:[self makeHeaderView]];
    [self buildResultCard];
    [self buildRecordCard];
    [self buildFeatureCard];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appWillEnterForeground:)
                                                 name:UIApplicationWillEnterForegroundNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadFrameSubtitle];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self scanForCaptureIfNeeded];
}

- (void)appWillEnterForeground:(NSNotification *)note {
    [self scanForCaptureIfNeeded];
}

#pragma mark building

- (void)buildResultCard {
    _resultCard = [self addCard];
    [_resultCard addArrangedSubview:[self captionView:@"待保存结果"]];

    _resultPreview = [UIImageView new];
    _resultPreview.contentMode = UIViewContentModeScaleAspectFit;
    _resultPreview.backgroundColor = UIColor.secondarySystemFillColor;
    _resultPreview.layer.cornerRadius = 12.0;
    _resultPreview.layer.cornerCurve = kCACornerCurveContinuous;
    _resultPreview.clipsToBounds = YES;
    _resultPreview.translatesAutoresizingMaskIntoConstraints = NO;
    [_resultPreview.heightAnchor constraintEqualToConstant:340.0].active = YES;
    [_resultCard addArrangedSubview:[self insetView:_resultPreview horizontal:8.0 vertical:8.0]];

    _resultStatus = [UILabel new];
    _resultStatus.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
    _resultStatus.textColor = UIColor.secondaryLabelColor;
    _resultStatus.numberOfLines = 0;
    [_resultCard addArrangedSubview:[self insetView:_resultStatus horizontal:8.0 vertical:4.0]];

    _copyButton = [self actionButton:@"复制" symbol:@"doc.on.doc" tint:[UIColor colorWithRed:0.07 green:0.58 blue:0.65 alpha:1.0] action:@selector(copyTapped)];
    _saveButton = [self actionButton:@"保存" symbol:@"square.and.arrow.down" tint:UIColor.systemBlueColor action:@selector(saveTapped)];
    _discardButton = [self actionButton:@"删除" symbol:@"trash" tint:UIColor.systemRedColor action:@selector(discardTapped)];
    UIStackView *buttons = [[UIStackView alloc] initWithArrangedSubviews:@[ _copyButton, _saveButton, _discardButton ]];
    buttons.axis = UILayoutConstraintAxisHorizontal;
    buttons.distribution = UIStackViewDistributionFillEqually;
    buttons.alignment = UIStackViewAlignmentFill;
    buttons.spacing = 8.0;
    _copyButton.translatesAutoresizingMaskIntoConstraints = NO;
    _saveButton.translatesAutoresizingMaskIntoConstraints = NO;
    _discardButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_copyButton.heightAnchor constraintEqualToConstant:40.0].active = YES;
    [_resultCard addArrangedSubview:[self insetView:buttons horizontal:8.0 vertical:8.0]];

    _resultCard.superview.hidden = YES;
}

- (UIButton *)actionButton:(NSString *)title symbol:(NSString *)symbol tint:(UIColor *)tint action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *config = [UIButtonConfiguration grayButtonConfiguration];
    config.title = title;
    config.image = [UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightSemibold]];
    config.imagePadding = 4.0;
    config.contentInsets = NSDirectionalEdgeInsetsMake(8.0, 6.0, 8.0, 6.0);
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.baseForegroundColor = tint;
    config.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
        NSMutableDictionary<NSAttributedStringKey, id> *out = [incoming mutableCopy];
        out[NSFontAttributeName] = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
        return out;
    };
    button.configuration = config;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)buildRecordCard {
    UIStackView *card = [self addCard];
    [card addArrangedSubview:[self captionView:@"开始录制"]];

    RPSystemBroadcastPickerView *picker = [[RPSystemBroadcastPickerView alloc] initWithFrame:CGRectMake(0.0, 0.0, 44.0, 44.0)];
    picker.preferredExtension = kSBroadcastExtensionID;
    picker.showsMicrophoneButton = NO;
    picker.translatesAutoresizingMaskIntoConstraints = NO;
    [picker.widthAnchor constraintEqualToConstant:44.0].active = YES;
    [picker.heightAnchor constraintEqualToConstant:44.0].active = YES;

    SRowControl *recordRow = [self rowWithSymbol:@"record.circle"
                                           title:@"启动系统录屏"
                                        subtitle:@"在弹出的系统面板里选「滚动长截图」"
                                       accessory:picker
                                         chevron:NO];
    [card addArrangedSubview:recordRow];
    [card addArrangedSubview:[self hintView:@"点右侧录屏按钮 → 在系统面板里选「滚动长截图」→ 切到要截的 App 滚动页面 → 在控制中心停止录屏 → 回到本 App，结果会出现在顶部。录制期间状态栏有红点；本 App 不显示悬浮预览。"]];

    NSURL *group = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:SAppGroupIdentifier];
    if (!group) {
        [card addArrangedSubview:[self hintView:@"⚠️ 当前签名没有 App Group（group.com.ntonia.scrollshot）权限：已自动切换「剪贴板降级通道」——录屏结束后打开本 App 即可取回结果（约 600 宽，可套壳；如弹「允许粘贴」请点允许）。想要完整画质请用支持 App Group 的签名（付费开发者证书 / TrollStore）。"]];
    }
}

- (void)buildFeatureCard {
    UIStackView *card = [self addCard];
    _frameRow = [self rowWithSymbol:@"photo.on.rectangle.angled"
                              title:@"长截图套壳"
                           subtitle:@" "
                          accessory:nil
                            chevron:YES];
    [_frameRow addTarget:self action:@selector(openFrame) forControlEvents:UIControlEventTouchUpInside];
    [card addArrangedSubview:_frameRow];

    _aboutRow = [self rowWithSymbol:@"info.circle"
                              title:@"关于"
                           subtitle:@" "
                          accessory:nil
                            chevron:YES];
    [_aboutRow addTarget:self action:@selector(openAbout) forControlEvents:UIControlEventTouchUpInside];
    [card addArrangedSubview:_aboutRow];
}

- (void)reloadFrameSubtitle {
    NSString *mockup = WCConfigString(@"frameMockup", @"");
    if (mockup.length && SSMockupPackInstalled()) {
        NSString *display = nil;
        for (NSDictionary *item in SSMockupList()) {
            if ([item[@"file"] isEqualToString:mockup]) { display = SSMockupDisplayName(item); break; }
        }
        _frameRow.subtitleLabel.text = display.length ? [NSString stringWithFormat:@"真机套壳：%@", display] : @"真机套壳";
    } else if (mockup.length && !SSMockupPackInstalled()) {
        _frameRow.subtitleLabel.text = @"真机套壳（未导入素材包）";
    } else {
        NSInteger template = WCConfigInteger(@"frameTemplate", SSFrameTemplateNone);
        if (template < 0 || template >= SSFrameTemplateCount) template = SSFrameTemplateNone;
        _frameRow.subtitleLabel.text = [NSString stringWithFormat:@"风格模板：%@%@", SSFrameTemplateName(template), SSMockupPackInstalled() ? @"" : @" · 未导入素材包"];
    }
    _aboutRow.subtitleLabel.text = [NSString stringWithFormat:@"v%@ · 独立 App（IPA）", SAppVersionString];
}

- (void)openFrame { [self.navigationController pushViewController:[SFrameSettingsController new] animated:YES]; }
- (void)openAbout { [self.navigationController pushViewController:[SAboutController new] animated:YES]; }

#pragma mark Capture scanning & stitching

- (NSURL *)captureDirectoryURL {
    NSURL *group = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:SAppGroupIdentifier];
    if (!group) return nil;
    return [group URLByAppendingPathComponent:kSCaptureDirectoryName isDirectory:YES];
}

- (void)scanForCaptureIfNeeded {
    if (_processing) return;
    NSURL *dirURL = [self captureDirectoryURL];
    if (!dirURL) {
        [self consumePasteboardResultIfNeeded];
        return;
    }
    NSString *dir = dirURL.path;
    NSString *manifestPath = [dir stringByAppendingPathComponent:@"manifest.json"];
    NSData *data = [NSData dataWithContentsOfFile:manifestPath];
    if (!data) return;
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![json isKindOfClass:NSDictionary.class]) return;
    NSDictionary *manifest = json;
    NSString *ident = [NSString stringWithFormat:@"%@", manifest[@"id"] ?: @""];
    if (ident.length == 0) return;
    BOOL finished = [manifest[@"finished"] boolValue];
    NSInteger frameCount = [self frameCountInDirectory:dir];

    if (_pendingResult && [_pendingCaptureID isEqualToString:ident]) return;

    if (finished && frameCount > 0) {
        [self beginStitchForCaptureID:ident directory:dir frameCount:frameCount];
    } else if (!finished && frameCount > 0) {
        [self showResultCardWithPreview:nil
                                 status:[NSString stringWithFormat:@"正在录屏中（已采集 %ld 帧）… 停止录屏后回到本 App 会自动拼接生成。", (long)frameCount]
                                canSave:NO];
    }
}

// Fallback channel when the signing has no App Group: the broadcast extension
// stitches a reduced-resolution copy inside the extension and publishes it on
// the system pasteboard. We pick it up the next time the app becomes active.
- (void)consumePasteboardResultIfNeeded {
    UIPasteboard *pasteboard = UIPasteboard.generalPasteboard;
    NSArray<NSString *> *types = pasteboard.pasteboardTypes;
    if (![types containsObject:kSPasteboardMarkerType]) return;
    NSInteger seenChangeCount = WCConfigInteger(@"pasteboardChangeCount", -1);
    if ((NSInteger)pasteboard.changeCount == seenChangeCount) return;
    if (_pendingResult && [_pendingCaptureID isEqualToString:@"pasteboard"]) return;
    UIImage *image = pasteboard.image;
    if (!image) {
        // Most likely the paste-permission prompt was denied; keep the recorded
        // changeCount untouched so the next foreground/scan can ask again.
        NSLog(@"[ScrollshotIPA] pasteboard result present but unreadable (paste permission denied?)");
        return;
    }
    WCConfigSetObject(@"pasteboardChangeCount", @((NSInteger)pasteboard.changeCount));
    NSInteger template = WCConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (template < 0 || template >= SSFrameTemplateCount) template = SSFrameTemplateNone;
    NSString *mockup = WCConfigString(@"frameMockup", @"");
    if (!SSMockupPackInstalled()) mockup = @"";
    UIImage *output = image;
    if (mockup.length) output = SSApplyMockupFrame(image, mockup) ?: image;
    else if (template != SSFrameTemplateNone) output = SSApplyFrameTemplate(image, template) ?: image;
    _pendingCaptureID = @"pasteboard";
    _pendingResult = output;
    [self showResultCardWithPreview:SDownsampleForDisplay(output, CGSizeMake(1200.0, 2600.0))
                             status:[NSString stringWithFormat:@"来自剪贴板（降级模式，约 600 宽）%ld×%ld", (long)output.size.width, (long)output.size.height]
                            canSave:YES];
}

- (NSInteger)frameCountInDirectory:(NSString *)dir {
    NSArray<NSString *> *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
    NSInteger count = 0;
    for (NSString *name in names) {
        if ([name hasPrefix:@"frame_"] && [name hasSuffix:@".jpg"]) count++;
    }
    return count;
}

- (NSArray<NSString *> *)framePathsInDirectory:(NSString *)dir {
    NSArray<NSString *> *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
    NSMutableArray<NSString *> *frames = [NSMutableArray array];
    for (NSString *name in names) {
        if ([name hasPrefix:@"frame_"] && [name hasSuffix:@".jpg"]) [frames addObject:name];
    }
    [frames sortUsingSelector:@selector(compare:)];
    NSMutableArray<NSString *> *paths = [NSMutableArray arrayWithCapacity:frames.count];
    for (NSString *name in frames) [paths addObject:[dir stringByAppendingPathComponent:name]];
    return paths;
}

static UIImage *SDownsampleForDisplay(UIImage *image, CGSize maximum) {
    if (!image.CGImage) return image;
    size_t w = CGImageGetWidth(image.CGImage), h = CGImageGetHeight(image.CGImage);
    if (!w || !h) return image;
    CGFloat scale = MIN(1.0, MIN(maximum.width / (CGFloat)w, maximum.height / (CGFloat)h));
    if (scale >= 0.999) return image;
    CGSize size = CGSizeMake(MAX(1.0, floor((CGFloat)w * scale)), MAX(1.0, floor((CGFloat)h * scale)));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0;
    format.opaque = NO;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextSetInterpolationQuality(context.CGContext, kCGInterpolationHigh);
        [image drawInRect:CGRectMake(0.0, 0.0, size.width, size.height)];
    }];
}

- (void)beginStitchForCaptureID:(NSString *)ident directory:(NSString *)dir frameCount:(NSInteger)frameCount {
    _processing = YES;
    _pendingCaptureID = ident;
    [self showResultCardWithPreview:nil
                             status:[NSString stringWithFormat:@"正在拼接… 0/%ld", (long)frameCount]
                            canSave:NO];

    NSInteger template = WCConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (template < 0 || template >= SSFrameTemplateCount) template = SSFrameTemplateNone;
    NSString *mockup = WCConfigString(@"frameMockup", @"");
    if (!SSMockupPackInstalled()) mockup = @"";
    NSString *dirCopy = [dir copy];
    NSArray<NSString *> *paths = [self framePathsInDirectory:dir];
    NSInteger total = (NSInteger)paths.count;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SSScrollStitcher *stitcher = [SSScrollStitcher new];
        NSInteger done = 0;
        for (NSString *path in paths) {
            @autoreleasepool {
                UIImage *frame = [UIImage imageWithContentsOfFile:path];
                if (frame) [stitcher appendImage:frame];
            }
            done++;
            if (done % 4 == 0 || done == total) {
                NSInteger pct = total > 0 ? (done * 100 / total) : 100;
                NSString *status = [NSString stringWithFormat:@"正在拼接… %ld/%ld (%ld%%)", (long)done, (long)total, (long)pct];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (![self->_pendingCaptureID isEqualToString:ident] || !self->_processing) return;
                    self->_resultStatus.text = status;
                });
            }
        }
        UIImage *output = [stitcher finish];
        if (output) {
            if (mockup.length) output = SSApplyMockupFrame(output, mockup) ?: output;
            else if (template != SSFrameTemplateNone) output = SSApplyFrameTemplate(output, template) ?: output;
        }
        UIImage *display = output ? SDownsampleForDisplay(output, CGSizeMake(1200.0, 2600.0)) : nil;
        (void)dirCopy;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![self->_pendingCaptureID isEqualToString:ident]) return;
            self->_processing = NO;
            if (!output) {
                [self showResultCardWithPreview:nil status:@"拼接失败：没有可用帧" canSave:NO];
                return;
            }
            self->_pendingResult = output;
            [self showResultCardWithPreview:display
                                     status:[NSString stringWithFormat:@"已生成长图 %ld×%ld", (long)output.size.width, (long)output.size.height]
                                    canSave:YES];
        });
    });
}

#pragma mark Result UI & actions

- (void)showResultCardWithPreview:(UIImage *)preview status:(NSString *)status canSave:(BOOL)canSave {
    _resultCard.superview.hidden = NO;
    _resultPreview.image = preview;
    _resultStatus.text = status;
    _copyButton.enabled = canSave;
    _saveButton.enabled = canSave;
    _discardButton.enabled = YES;
    _copyButton.alpha = canSave ? 1.0 : 0.42;
    _saveButton.alpha = canSave ? 1.0 : 0.42;
    _discardButton.alpha = 1.0;
}

- (void)toast:(NSString *)message {
    if (message.length == 0) return;
    UIView *host = self.navigationController.view ?: self.view;
    UILabel *label = [UILabel new];
    label.text = message;
    label.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
    label.textColor = UIColor.whiteColor;
    label.textAlignment = NSTextAlignmentCenter;
    label.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.8];
    label.layer.cornerRadius = 15.0;
    label.layer.masksToBounds = YES;
    label.numberOfLines = 0;
    CGSize textSize = [message sizeWithAttributes:@{ NSFontAttributeName: label.font }];
    CGFloat w = MIN(CGRectGetWidth(host.bounds) - 48.0, ceil(textSize.width) + 32.0);
    CGFloat h = textSize.height > 22.0 ? 56.0 : 34.0;
    label.frame = CGRectMake((CGRectGetWidth(host.bounds) - w) / 2.0, CGRectGetHeight(host.bounds) * 0.74, w, h);
    label.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin;
    label.alpha = 0.0;
    [host addSubview:label];
    [UIView animateWithDuration:0.2 animations:^{ label.alpha = 1.0; } completion:^(__unused BOOL finished) {
        [UIView animateWithDuration:0.3 delay:1.4 options:0 animations:^{ label.alpha = 0.0; } completion:^(__unused BOOL done) {
            [label removeFromSuperview];
        }];
    }];
}

- (void)finishResult {
    NSString *ident = _pendingCaptureID;
    _pendingResult = nil;
    _pendingCaptureID = nil;
    _processing = NO;
    if (ident.length) WCConfigSetObject(@"lastCaptureID", ident);
    _resultCard.superview.hidden = YES;
    _resultPreview.image = nil;
    _resultStatus.text = nil;
    NSURL *dirURL = [self captureDirectoryURL];
    if (dirURL) [NSFileManager.defaultManager removeItemAtURL:dirURL error:nil];
}

- (void)copyTapped {
    if (!_pendingResult) return;
    UIPasteboard.generalPasteboard.image = _pendingResult;
    [self finishResult];
    [self toast:@"已复制到剪贴板"];
}

- (void)saveTapped {
    UIImage *image = _pendingResult;
    if (!image) return;
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
        if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self toast:@"没有照片添加权限"]; });
            return;
        }
        NSData *png = UIImagePNGRepresentation(image);
        if (!png) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self toast:@"PNG 编码失败"]; });
            return;
        }
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            PHAssetCreationRequest *request = [PHAssetCreationRequest creationRequestForAsset];
            [request addResourceWithType:PHAssetResourceTypePhoto data:png options:nil];
        } completionHandler:^(BOOL success, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!success) {
                    NSLog(@"[ScrollshotIPA] Photos save failed: %@", error);
                    [self toast:@"保存失败"];
                    return;
                }
                BOOL alsoCopy = WCConfigInteger(@"copyToPasteboard", 1) != 0;
                if (alsoCopy) UIPasteboard.generalPasteboard.image = image;
                [self finishResult];
                [self toast:alsoCopy ? @"已保存并复制到剪贴板" : @"已保存到相册"];
            });
        }];
    }];
}

- (void)discardTapped {
    if (!_pendingResult && !_pendingCaptureID) {
        // recording in progress (not finished): just hide the status card.
        _resultCard.superview.hidden = YES;
        return;
    }
    [self finishResult];
    [self toast:@"已删除"];
}

@end

#pragma mark - main

int main(int argc, char * argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([SAppDelegate class]));
    }
}
