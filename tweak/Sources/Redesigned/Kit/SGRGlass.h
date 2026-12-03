#import <UIKit/UIKit.h>

UIView *SGRGlassInside(UIView *control, const void *key, CGFloat side);

UIView *SGRGlassCapsuleInside(UIView *control, const void *key, CGSize size, BOOL prominent);

// Shows or hides a shape's material without touching an alpha over it: a glass shape's effect is set or
// cleared, so it fades as the system's glass does; under Reduce Transparency (a solid fill) it fades by
// alpha. Call inside an SGRAnimate block.
void SGRShowGlass(UIView *shape, BOOL shown);

// Vesper's graphite glass: the system's glass tinted toward graphite (SGRGraphite), for the playing bar, its pill and
// the round buttons beside the tab bar, so they read as Vesper's dark surfaces rather than clear glass.
UIVisualEffect *SGRGraphiteGlassEffect(BOOL interactive);
// Gives a pane of the system's glass that tint, once; anything else (a blur before iOS 26) is left as it is.
void SGRMakeGraphite(UIVisualEffectView *pane);
// Gives that tint to every pane of the system's glass under `root` at least `minWidth` wide (the tab bar's capsule, not
// the lens over the chosen tab). Answers how many panes of glass it found that wide, tinted now or before.
NSUInteger SGRMakeGraphiteWithin(UIView *root, CGFloat minWidth);
