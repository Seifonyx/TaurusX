// What the header harness does not compile. PlayerHeader.x hands the more button to the menus (none open
// here); the Kit's tokens ask for the accent colour, which SGRAccent.x would give.
#import <UIKit/UIKit.h>

void SGPlayerMenuWatchMoreButton(UIView *button) {}
void SGRPlayerMenuWatchMoreButton(UIView *button) {}
UIColor *SGRAccentColor(void) { return nil; }
