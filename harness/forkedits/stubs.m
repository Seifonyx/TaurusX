// What the lyrics page and the meaning sheet call outside themselves: the log, the glass, the redesign's switch and colours,
// the top screen, and the meaning model.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Shared/LyricsMeanings/Meanings.h"

__weak UIView *sgr_lyricsPageRoot;
UIViewController *HarnessTop;

void SGLogMessage(NSString *message) { NSLog(@"[harness] tweak: %@", message); }
void SGRequireClasses(NSArray<NSString *> *names) {}
BOOL SGRedesignedUI(void) { return YES; }

UIVisualEffectView *SGGlassFor(UIView *host, const void *key) {
    UIVisualEffectView *glass = objc_getAssociatedObject(host, key);
    if (!glass) {
        glass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
        [host insertSubview:glass atIndex:0];
        objc_setAssociatedObject(host, key, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return glass;
}
void SGShapeGlass(UIView *glass, CGFloat radius, BOOL capsule) {}

UIColor *SGRAccent(void) { return UIColor.greenColor; }
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
UIColor *SGRTertiary(void) { return UIColor.grayColor; }
UIViewController *SGTopController(void) { return HarnessTop; }

@implementation SGLyricsMeaning
@end
