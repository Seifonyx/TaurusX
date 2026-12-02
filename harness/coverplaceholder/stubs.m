// What Shared/LocalFiles/CoverPlaceholder.x calls outside itself: the log and the view walk.
#import <UIKit/UIKit.h>

void SGLogMessage(NSString *message) { NSLog(@"[harness] tweak: %@", message); }

void SGForEachView(UIView *view, void (^fn)(UIView *)) {
    if (!view) return;
    fn(view);
    for (UIView *sub in view.subviews) SGForEachView(sub, fn);
}
