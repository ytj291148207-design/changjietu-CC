#import "SBase.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "WCConfig.h"
#import "WCZipReader.h"
#import "SSFrameRenderer.h"
#import "SSMockupPicker.h"

@interface SFrameSettingsController : SBaseController <UIDocumentPickerDelegate>
@property (nonatomic, strong) SRowControl *mockupRow;
@property (nonatomic, copy) NSArray<SRowControl *> *templateRows;
@property (nonatomic, copy) NSArray<UIImageView *> *templateChecks;
@property (nonatomic) NSInteger selectedTemplate;
@end

@interface SAboutController : SBaseController
@end

#pragma mark - Frame settings page

@implementation SFrameSettingsController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"长截图套壳";

    UIStackView *mockCard = [self addCard];
    self.mockupRow = [self rowWithSymbol:@"iphone"
                                   title:@"真机套壳"
                                subtitle:@" "
                               accessory:nil
                                 chevron:YES];
    [self.mockupRow addTarget:self action:@selector(mockupTapped) forControlEvents:UIControlEventTouchUpInside];
    [mockCard addArrangedSubview:self.mockupRow];

    SRowControl *importRow = [self rowWithSymbol:@"square.and.arrow.down.on.square"
                                            title:@"导入套壳素材包"
                                         subtitle:@"选择素材包 zip（204 款真机套壳）"
                                        accessory:nil
                                          chevron:YES];
    [importRow addTarget:self action:@selector(importTapped) forControlEvents:UIControlEventTouchUpInside];
    [mockCard addArrangedSubview:importRow];

    UIStackView *styleCard = [self addCard];
    [styleCard addArrangedSubview:[self captionView:@"风格模板"]];

    NSArray<NSString *> *templateIcons = @[ @"nosign", @"rectangle.portrait", @"bolt.fill", @"doc.text" ];
    NSMutableArray<SRowControl *> *rows = [NSMutableArray array];
    NSMutableArray<UIImageView *> *checks = [NSMutableArray array];
    for (NSInteger index = 0; index < SSFrameTemplateCount; index++) {
        UIImage *checkImage = [UIImage systemImageNamed:@"checkmark.circle.fill"
                                       withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20.0 weight:UIImageSymbolWeightMedium]];
        UIImageView *check = [[UIImageView alloc] initWithImage:checkImage];
        check.tintColor = UIColor.systemBlueColor;
        check.contentMode = UIViewContentModeScaleAspectFit;
        NSString *symbol = index < (NSInteger)templateIcons.count ? templateIcons[(NSUInteger)index] : @"nosign";
        SRowControl *row = [self rowWithSymbol:symbol
                                          title:SSFrameTemplateName(index)
                                       subtitle:nil
                                      accessory:check
                                        chevron:NO];
        row.tag = index;
        [row addTarget:self action:@selector(templateTapped:) forControlEvents:UIControlEventTouchUpInside];
        [styleCard addArrangedSubview:row];
        [rows addObject:row];
        [checks addObject:check];
    }
    self.templateRows = rows;
    self.templateChecks = checks;

    [self.stack addArrangedSubview:[self hintView:@"真机套壳为 204 款素材（iPhone / iPad / Apple Watch），需导入素材包后可选。长图按屏幕宽度缩放并纵向补长机身，不裁切内容。"]];
    [self reloadState];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadState];
}

- (void)reloadState {
    NSString *mockup = WCConfigString(@"frameMockup", @"");
    NSInteger template = WCConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (template < 0 || template >= SSFrameTemplateCount) template = SSFrameTemplateNone;
    BOOL pack = SSMockupPackInstalled();
    if (!pack) mockup = @"";
    self.selectedTemplate = mockup.length ? -1 : template;

    for (NSInteger i = 0; i < (NSInteger)self.templateChecks.count; i++) {
        self.templateChecks[(NSUInteger)i].hidden = (i != self.selectedTemplate);
    }

    if (!pack) {
        self.mockupRow.subtitleLabel.text = @"未导入套壳素材包（点按查看说明）";
        return;
    }
    NSString *title = @"未选择（点按选择机型）";
    if (mockup.length) {
        for (NSDictionary *item in SSMockupList()) {
            if ([item[@"file"] isEqualToString:mockup]) {
                title = [NSString stringWithFormat:@"已选择：%@", SSMockupDisplayName(item)];
                break;
            }
        }
    }
    self.mockupRow.subtitleLabel.text = title;
}

- (void)templateTapped:(SRowControl *)sender {
    NSInteger template = sender.tag;
    if (template < 0 || template >= SSFrameTemplateCount) return;
    self.selectedTemplate = template;
    WCConfigSetObject(@"frameTemplate", @(template));
    WCConfigSetObject(@"frameMockup", @"");
    for (NSInteger i = 0; i < (NSInteger)self.templateChecks.count; i++) {
        self.templateChecks[(NSUInteger)i].hidden = (i != template);
    }
    self.mockupRow.subtitleLabel.text = @"未选择（点按选择机型）";
}

- (void)mockupTapped {
    if (!SSMockupPackInstalled()) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"未导入套壳素材包"
                                                                         message:@"请先点下方「导入套壳素材包」选择素材包 zip（204 款真机套壳）。长截图套壳素材包-1.0.zip 由插件提供。"
                                                                  preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"去导入" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            [self importTapped];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    [self.navigationController pushViewController:[SSMockupPickerController new] animated:YES];
}

- (void)importTapped {
    UIDocumentPickerViewController *picker = nil;
    if (@available(iOS 14.0, *)) {
        picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ UTTypeZIP ] asCopy:YES];
    }
    if (!picker) {
        picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[ @"public.zip-archive" ] inMode:UIDocumentPickerModeImport];
    }
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *message = nil;
        BOOL ok = SImportMockupPackAtURL(url, &message);
        if (scoped) [url stopAccessingSecurityScopedResource];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self finishImportWithSuccess:ok message:message];
        });
    });
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    NSLog(@"[ScrollshotCC-WeChat] mockup import cancelled");
}

- (void)finishImportWithSuccess:(BOOL)success message:(NSString *)message {
    NSString *title = success ? @"导入成功" : @"导入失败";
    NSString *body = success ? [NSString stringWithFormat:@"已导入 %lu 款真机套壳，可在「真机套壳」里选择。", (unsigned long)SSMockupList().count] : (message ?: @"素材包无法导入");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:body preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
    [self reloadState];
}

@end

#pragma mark - Mockup pack import

BOOL SImportMockupPackAtURL(NSURL *zipURL, NSString **outMessage) {
    if (!zipURL) {
        if (outMessage) *outMessage = @"没有选择文件";
        return NO;
    }
    NSString *support = WCSupportDirectory();
    NSString *tmp = [support stringByAppendingPathComponent:@"import-tmp"];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:tmp error:nil];
    NSError *error = nil;
    if (!WCUnzipFile(zipURL.path, tmp, &error)) {
        [fm removeItemAtPath:tmp error:nil];
        if (outMessage) *outMessage = error.localizedDescription ?: @"解压失败";
        return NO;
    }
    NSString *manifestDir = nil;
    if ([fm fileExistsAtPath:[tmp stringByAppendingPathComponent:@"manifest.json"]]) {
        manifestDir = tmp;
    } else {
        for (NSString *name in [fm contentsOfDirectoryAtPath:tmp error:nil]) {
            NSString *child = [tmp stringByAppendingPathComponent:name];
            BOOL isDir = NO;
            if ([fm fileExistsAtPath:child isDirectory:&isDir] && isDir &&
                [fm fileExistsAtPath:[child stringByAppendingPathComponent:@"manifest.json"]]) {
                manifestDir = child;
                break;
            }
        }
    }
    if (!manifestDir) {
        [fm removeItemAtPath:tmp error:nil];
        if (outMessage) *outMessage = @"压缩包里没有找到套壳素材清单（manifest.json）";
        return NO;
    }
    NSString *dest = [support stringByAppendingPathComponent:@"Mockups"];
    [fm removeItemAtPath:dest error:nil];
    NSError *moveError = nil;
    if (![fm moveItemAtPath:manifestDir toPath:dest error:&moveError]) {
        [fm removeItemAtPath:tmp error:nil];
        if (outMessage) *outMessage = moveError.localizedDescription ?: @"写入失败";
        return NO;
    }
    [fm removeItemAtPath:tmp error:nil];
    SSMockupInvalidate();
    if (outMessage) *outMessage = nil;
    return YES;
}

#pragma mark - About page

@implementation SAboutController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"关于";

    [self.stack addArrangedSubview:[self makeHeaderView]];

    UIStackView *infoCard = [self addCard];
    SRowControl *resetRow = [self rowWithSymbol:@"arrow.counterclockwise"
                                            title:@"恢复默认设置"
                                         subtitle:@"重置全部参数为初始值"
                                        accessory:nil
                                          chevron:YES];
    [resetRow addTarget:self action:@selector(resetTapped) forControlEvents:UIControlEventTouchUpInside];
    [infoCard addArrangedSubview:resetRow];

    [self.stack addArrangedSubview:[self hintView:[NSString stringWithFormat:@"%@ %@ · 作者 Ntonia\n独立 App（IPA）· 方案 A：ReplayKit 广播扩展采集，自签安装。", SAppDisplayName, SAppVersionString]]];
    [self.stack addArrangedSubview:[self hintView:@"设置即时生效；URL：scrollshot://start。"]];
}

- (void)resetTapped {
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"恢复默认设置"
                                                                     message:@"全部设置会恢复初始值，是否继续？"
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [confirm addAction:[UIAlertAction actionWithTitle:@"恢复" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        [weakSelf resetSettings];
    }]];
    [self presentViewController:confirm animated:YES completion:nil];
}

- (void)resetSettings {
    WCConfigResetAll();
    UIAlertController *done = [UIAlertController alertControllerWithTitle:@"已恢复默认设置"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [done addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf.navigationController popToRootViewControllerAnimated:YES];
    }]];
    [self presentViewController:done animated:YES completion:nil];
}

@end
