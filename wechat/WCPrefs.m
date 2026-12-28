#import <UIKit/UIKit.h>
#import "WCShared.h"

// PreferenceLoader entry (system Settings). The tweak dylib is excluded from
// Preferences, so this bundle carries its own copy of the settings UI.
void WCRefreshVolumeTriggerState(void) {}
BOOL WCRegisterWithPluginCollectorIfAvailable(void) { return NO; }

@interface WCPrefsController : UIViewController
@end

@implementation WCPrefsController {
    UIViewController *_child;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"滚动长截图";
    _child = WCSettingsViewControllerCreate();
    [self addChildViewController:_child];
    _child.view.frame = self.view.bounds;
    _child.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_child.view];
    [_child didMoveToParentViewController:self];
}
@end
