#import <UIKit/UIKit.h>
#import "SGTheme3DOverlay.h"
#import "SGThemes3DPage.h"

static NSString *const kSG3DMenuEnabledKey = @"com.spotifyglass.taurus.theme3d.enabled";

static void SGApply3DThemeOverlayNow(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [SGThemes3DMenu attachOverlayToKeyWindow];
    });
}

// From the Taurus 2 fork (gitlab.com/useriscoolb/taurus-3). Its floating "3D Themes" button, put on any screen with a
// label reading "Audio effects", is left out: the page is a row of Mod Settings here. The overlay is put back on the key
// window as screens come and go, only while the themes are on (read at launch; the page's switch attaches and takes it
// away itself), so these hooks on UIKit's base classes cost nothing for everyone else.
%group SGThemes3DHooks
%hook UIViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if ([self isKindOfClass:[SGThemes3DPageViewController class]]) return;
    SGApply3DThemeOverlayNow();
}
%end

%hook UIWindow
- (void)makeKeyAndVisible {
    %orig;
    SGApply3DThemeOverlayNow();
}
%end
%end

%ctor {
    if (![NSUserDefaults.standardUserDefaults boolForKey:kSG3DMenuEnabledKey]) return;
    %init(SGThemes3DHooks);
}
