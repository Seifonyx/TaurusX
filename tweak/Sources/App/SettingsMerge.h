#import <UIKit/UIKit.h>

// Spotify's Settings and Vesper's as one page (3 December: "Settings should be one complete page, no separation
// except just a title above added settings to indicate them and make log out the last option normally", with a
// Spotify title above its own too). Top to bottom: "Spotify", Spotify's rows, "Vesper" and Vesper's rows (the
// embedded page draws that title), then Log out. Spotify's own Log out row stays where its list keeps it, hidden;
// the Log out at the end presses Spotify's button, so logging out is still Spotify's.

extern const CGFloat SGSettingsHeadingSpace;     // above Spotify's first row, for its title
extern const CGFloat SGSettingsLogOutRowHeight;  // the Log out row after Vesper's

// Lays the page out again: the Spotify title, Vesper's view (sized to height) where Spotify's Log out row is, and the
// Log out row under it, the list's insets grown to scroll through all of it. Called on every layout of the list.
// heading is the font of the two titles. Returns Vesper's view's frame.
CGRect SGSettingsMergePlace(UICollectionView *list, UIView *vesper, CGFloat height, UIFont *heading);
// Back to Spotify's list alone (a page pushed over the root list no longer shows Vesper's).
void SGSettingsMergeRemove(UICollectionView *list);
// Presses Spotify's own Log out button, bringing its row on screen for the moment if the list has let go of it.
// NO when there is no button to press.
BOOL SGSettingsMergeLogOut(UICollectionView *list);
// Where Spotify's Log out row is: the item holding its button once seen, else the list's last item.
NSIndexPath *SGSettingsLogOutPath(UICollectionView *list);
// How many times placing was stopped for laying the list out over and over in one go (a loop), for checks.
NSUInteger SGSettingsMergeStops(void);
// The views this adds, for checks: the "Spotify" title and the Log out button.
UILabel *SGSettingsMergeHeading(UICollectionView *list);
UIButton *SGSettingsMergeLogOutButton(UICollectionView *list);
