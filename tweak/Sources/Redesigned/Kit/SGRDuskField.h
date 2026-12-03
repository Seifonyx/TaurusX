#import <UIKit/UIKit.h>

// Vesper's dusk: the deep navy (SGRDusk) at the top of a page, fading to the black field as the page goes down. It is
// a layer at the back of the page's list, under its cells, so it scrolls with the content as Home's top colour does.
// Search and Your Library get it; Home has its own (HomeTopPicks.x), which can take other colours.
//
// Call on every layout of the list: the layer follows the list's width and insets, and cells the list brings in lose
// their plain base surface (#121212 and the like), which would cover it.
void SGRPaintDusk(UIScrollView *list);
// The layer painted into `list`, nil before SGRPaintDusk ran on it; for the harnesses.
CAGradientLayer *SGRDuskLayerOf(UIScrollView *list);
