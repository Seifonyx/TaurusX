// Which of the player's cover cells shows which song, for covers of the mod's (Edit info) (PlayerCoverPick.m).
#import <UIKit/UIKit.h>

// The player's covers are a list with a cell per song of the queue (the ones before, this one, the ones after), side by
// side for swiping. Of `tilts` (the cover views, each in a cell of class `cellClass` in a UICollectionView), the one
// whose cell the list is at rest on: in the middle and lined up with the list's edge. nil when none is. `moving` is set
// when a list is being swiped, is still gliding, or is part way between two cells (a scroll of Spotify's own, as the
// skip button makes, is neither dragging nor decelerating).
UIView *SGRPickCoverTilt(NSArray<UIView *> *tilts, Class cellClass, BOOL *moving);

// The item of a cover view's cell in its list; NSNotFound if it is in none.
NSInteger SGRCoverTiltItem(UIView *tilt, Class cellClass);

// The queue index of the song the cell at `item` shows, from an anchor: the cell at `anchorItem` was seen at rest
// showing the song at `anchorIndex` of the queue (the songs before, this one, the ones after, in order). The cells are
// the queue's songs in order, so another cell is as far along the queue as it is from the anchor's. NSNotFound when that
// is off either end of the queue (`count` songs), or there is no anchor.
NSInteger SGRCoverQueueIndex(NSInteger item, NSInteger anchorItem, NSInteger anchorIndex, NSInteger count);

// Which song each cell shows, by item, made when the list comes to rest on `item` with the song at `current` of `queue`
// playing: that cell is the playing song and the cells after and before it the queue's songs after and before it. The
// cells `before` knew are kept, unless `before` disagrees with the queue about a cell (another queue): the player's queue
// lists no songs before this one, so a swipe back needs the songs the cells had at earlier rests, and those rests can
// be several cells away (a quick swipe on through songs rests on each for less than the half second that counts).
// `keyOf` names a song (the same song comes as different objects). Only cells within `kept` of `item`
// (NSIntegerMax for all).
NSDictionary<NSNumber *, id> *SGRCoverCellSongs(NSDictionary<NSNumber *, id> *before, NSInteger item, NSArray *queue,
                                                NSInteger current, NSInteger kept, NSString *(^keyOf)(id song));
