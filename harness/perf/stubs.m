// What the perf harness does not compile: the menus PlayerHeader.x hands its button to, and the Kit's accent.
#import <UIKit/UIKit.h>

void SGPlayerMenuWatchMoreButton(UIView *button) {}
void SGRPlayerMenuWatchMoreButton(UIView *button) {}
UIColor *SGRAccentColor(void) { return nil; }
UIColor *SGRAccent(void) { return UIColor.systemGreenColor; }
