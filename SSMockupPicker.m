#import "SSMockupPicker.h"
#import "SSFrameRenderer.h"
#import "PCWConfig.h"

@interface SSMockupPickerController ()
@property (nonatomic, copy) NSArray<NSString *> *families;
@property (nonatomic, copy) NSDictionary<NSString *, NSArray<NSDictionary *> *> *grouped;
@property (nonatomic, copy) NSString *query;
@end

@implementation SSMockupPickerController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"真机套壳";
    // 跟随系统深浅（显式动态色，不依赖默认值）
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.tableView.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.tableView.rowHeight = 52.0;
    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = @"搜索机型 / 颜色";
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    [self reload];
}

- (void)reload {
    NSArray *all = SSMockupList();
    NSString *q = [self.query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].lowercaseString;
    NSMutableDictionary *bucket = [NSMutableDictionary dictionary];
    for (NSDictionary *item in all) {
        if (q.length) {
            NSString *hay = [SSMockupDisplayName(item) lowercaseString];
            if ([hay rangeOfString:q].location == NSNotFound) continue;
        }
        NSString *fam = item[@"family"] ?: @"其他";
        NSMutableArray *arr = bucket[fam];
        if (!arr) { arr = [NSMutableArray array]; bucket[fam] = arr; }
        [arr addObject:item];
    }
    NSArray *order = @[@"iPhone", @"iPad", @"Apple Watch", @"其他"];
    NSMutableArray *fams = [NSMutableArray array];
    for (NSString *f in order) { NSArray *arr = bucket[f]; if (arr.count) [fams addObject:f]; }
    self.families = fams;
    self.grouped = bucket;
    if (all.count == 0) {
        UILabel *empty = [UILabel new];
        empty.text = @"未找到套壳素材\n请把素材放进 /var/mobile/ScreenshotTools/滚动长截图素材";
        empty.numberOfLines = 0;
        empty.textAlignment = NSTextAlignmentCenter;
        empty.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        empty.textColor = UIColor.secondaryLabelColor;
        [empty sizeToFit];
        self.tableView.backgroundView = empty;
        self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    } else {
        self.tableView.backgroundView = nil;
        self.tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
    }
    [self.tableView reloadData];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    self.query = searchController.searchBar.text;
    [self reload];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)self.families.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSString *fam = self.families[(NSUInteger)section];
    return [NSString stringWithFormat:@"%@（%lu）", fam, (unsigned long)[self.grouped[fam] count]];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self.grouped[self.families[(NSUInteger)section]] count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const cellID = @"mockupCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cellID];
    NSString *fam = self.families[(NSUInteger)indexPath.section];
    NSDictionary *item = self.grouped[fam][(NSUInteger)indexPath.row];
    cell.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    cell.tintColor = UIColor.systemBlueColor;
    cell.textLabel.text = SSMockupDisplayName(item);
    cell.textLabel.textColor = UIColor.labelColor;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.imageView.image = SSMockupThumbnail(item[@"file"]);
    cell.imageView.contentMode = UIViewContentModeScaleAspectFit;
    NSString *current = PCWConfigString(@"frameMockup", @"");
    cell.accessoryType = [current isEqualToString:item[@"file"]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSString *fam = self.families[(NSUInteger)indexPath.section];
    NSDictionary *item = self.grouped[fam][(NSUInteger)indexPath.row];
    PCWConfigSetObject(@"frameMockup", item[@"file"]);
    PCWConfigSetObject(@"frameTemplate", @(0));
    [self.tableView reloadData];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [self.navigationController popViewControllerAnimated:YES];
    });
}

@end