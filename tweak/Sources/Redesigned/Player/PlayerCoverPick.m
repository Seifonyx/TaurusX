// Which of the player's cover cells shows which song (PlayerCoverPick.h). Put on every cell, the playing song's cover
// showed on the songs before and after it while swiping, and the covers mixed when the song changed (1 December); put
// on the middle cell only, a song's cover came only once a swipe to it had ended (1 December, later).
#import "PlayerCoverPick.h"

static UICollectionView *listOf(UIView *tilt, Class cellClass, UICollectionViewCell **cellOut, BOOL *hiddenOut) {
    UIView *cell = nil;
    BOOL hidden = NO;
    for (UIView *v = tilt; v; v = v.superview) {
        hidden = hidden || v.hidden;
        if (!cell && cellClass && [v isKindOfClass:cellClass]) cell = v;
        if (cell && [v isKindOfClass:UICollectionView.class]) {
            if (cellOut) *cellOut = [cell isKindOfClass:UICollectionViewCell.class] ? (UICollectionViewCell *)cell : nil;
            if (hiddenOut) *hiddenOut = hidden;
            return (UICollectionView *)v;
        }
    }
    return nil;
}

UIView *SGRPickCoverTilt(NSArray<UIView *> *tilts, Class cellClass, BOOL *moving) {
    if (moving) *moving = NO;
    UIView *picked = nil;
    for (UIView *tilt in tilts) {
        if (!tilt.window) continue;
        UICollectionViewCell *cell = nil;
        BOOL hidden = NO;
        UICollectionView *list = listOf(tilt, cellClass, &cell, &hidden);
        if (!cell || !list) continue;
        if (list.isDragging || list.isDecelerating || list.isTracking) {
            if (moving) *moving = YES;
            return nil;
        }
        if (hidden || picked) continue;
        CGRect frame = [list convertRect:cell.bounds fromView:cell];
        CGPoint middle = CGPointMake(CGRectGetMidX(list.bounds), CGRectGetMidY(list.bounds));
        if (!CGRectContainsPoint(frame, middle)) continue;
        // Part way between two cells: Spotify's own scroll to the next one (the skip button) is under way.
        if (fabs(CGRectGetMinX(frame) - CGRectGetMinX(list.bounds)) >= 1 || fabs(CGRectGetMinY(frame) - CGRectGetMinY(list.bounds)) >= 1) {
            if (moving) *moving = YES;
            return nil;
        }
        picked = tilt;
    }
    return picked;
}

NSInteger SGRCoverTiltItem(UIView *tilt, Class cellClass) {
    UICollectionViewCell *cell = nil;
    UICollectionView *list = listOf(tilt, cellClass, &cell, NULL);
    NSIndexPath *path = cell && list ? [list indexPathForCell:cell] : nil;
    return path ? path.item : NSNotFound;
}

NSInteger SGRCoverQueueIndex(NSInteger item, NSInteger anchorItem, NSInteger anchorIndex, NSInteger count) {
    if (item == NSNotFound || anchorItem == NSNotFound || anchorIndex == NSNotFound) return NSNotFound;
    NSInteger index = anchorIndex + (item - anchorItem);
    return index >= 0 && index < count ? index : NSNotFound;
}

NSDictionary<NSNumber *, id> *SGRCoverCellSongs(NSDictionary<NSNumber *, id> *before, NSInteger item, NSArray *queue,
                                                NSInteger current, NSInteger kept, NSString *(^keyOf)(id song)) {
    NSMutableDictionary<NSNumber *, id> *fromQueue = [NSMutableDictionary dictionary];
    BOOL disagrees = NO;
    for (NSInteger i = 0; i < (NSInteger)queue.count; i++) {
        NSInteger cell = item + (i - current);
        if (labs(cell - item) > kept) continue;
        fromQueue[@(cell)] = queue[i];
        id had = before[@(cell)];
        if (had && ![keyOf(had) isEqualToString:keyOf(queue[i])]) disagrees = YES;
    }
    NSMutableDictionary<NSNumber *, id> *map = [NSMutableDictionary dictionary];
    if (!disagrees) {
        for (NSNumber *cell in before)
            if (labs(cell.integerValue - item) <= kept) map[cell] = before[cell];
    }
    [map addEntriesFromDictionary:fromQueue];
    return map;
}
