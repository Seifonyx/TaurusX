// Which of the player's cover cells a cover of the mod's (Edit info) belongs on (PlayerCoverPick.m).
#import <UIKit/UIKit.h>

// The player's covers are a list with a cell per song of the queue (the last one, this one, the next one), side by
// side for swiping. A cover of the mod's is the playing song's, so it goes on one cell only: the one in the middle of
// its list once the list is still. Of `tilts` (the cover views, each in a cell of class `cellClass` in a
// UICollectionView), that one's; nil when none is in the middle. `moving` is set when a list is being swiped or is
// still gliding: then nothing is picked, and the cell that has the cover keeps it.
UIView *SGRPickCoverTilt(NSArray<UIView *> *tilts, Class cellClass, BOOL *moving);
