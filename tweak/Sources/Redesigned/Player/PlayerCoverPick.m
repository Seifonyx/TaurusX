// Which of the player's cover cells a cover of the mod's belongs on (PlayerCoverPick.h). Put on every cell, the
// playing song's cover showed on the songs before and after it while swiping, and the covers mixed when the song
// changed (1 December).
#import "PlayerCoverPick.h"

UIView *SGRPickCoverTilt(NSArray<UIView *> *tilts, Class cellClass, BOOL *moving) {
    if (moving) *moving = NO;
    UIView *picked = nil;
    for (UIView *tilt in tilts) {
        if (!tilt.window) continue;
        UIView *cell = nil;
        UICollectionView *list = nil;
        BOOL hidden = NO;
        for (UIView *v = tilt; v; v = v.superview) {
            hidden = hidden || v.hidden;
            if (!cell && cellClass && [v isKindOfClass:cellClass]) cell = v;
            if (cell && [v isKindOfClass:UICollectionView.class]) {
                list = (UICollectionView *)v;
                break;
            }
        }
        if (!cell || !list) continue;
        if (list.isDragging || list.isDecelerating || list.isTracking) {
            if (moving) *moving = YES;
            return nil;
        }
        if (hidden || picked) continue;
        CGPoint middle = CGPointMake(CGRectGetMidX(list.bounds), CGRectGetMidY(list.bounds));
        if (CGRectContainsPoint([list convertRect:cell.bounds fromView:cell], middle)) picked = tilt;
    }
    return picked;
}
