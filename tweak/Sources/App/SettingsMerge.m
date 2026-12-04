#import <objc/runtime.h>
#import "Core/SGLog.h"
#import "SettingsMerge.h"

const CGFloat SGSettingsHeadingSpace = 60;
const CGFloat SGSettingsLogOutRowHeight = 96;

// A cell held without keeping it: the list owns its cells.
@interface SGWeakCell : NSObject
@property (nonatomic, weak) UICollectionViewCell *cell;
@end
@implementation SGWeakCell
@end

static char kNoLogOutKey, kHeadingKey, kTopKey, kBottomKey, kLogOutRowKey, kLogOutPathKey, kHiddenCellKey, kLoggedKey, kSpotifyFontKey;

#pragma mark - Spotify's Log out row

// Spotify's row: an Element view of Logout_SettingsKit.LogoutElement, its button identified SettingsLogoutButton.
static BOOL isLogOutView(UIView *view) {
    return [view.accessibilityIdentifier isEqualToString:@"SettingsLogoutButton"] ||
           [NSStringFromClass(view.class) containsString:@"LogoutElement"];
}

static BOOL containsLogOut(UIView *root) {
    if (isLogOutView(root)) return YES;
    for (UIView *sub in root.subviews)
        if (containsLogOut(sub)) return YES;
    return NO;
}

static UIView *find(UIView *root, BOOL (^match)(UIView *view)) {
    if (match(root)) return root;
    for (UIView *sub in root.subviews) {
        UIView *found = find(sub, match);
        if (found) return found;
    }
    return nil;
}

static UIView *logOutControlIn(UIView *root) {
    if (!root) return nil;
    UIView *button = find(root, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:@"SettingsLogoutButton"]; });
    if (button) return button;
    button = find(root, ^BOOL(UIView *v) { return [v isKindOfClass:UIControl.class] && [v.accessibilityLabel isEqualToString:@"Log out"]; });
    return button ?: find(root, ^BOOL(UIView *v) { return [v isKindOfClass:UIControl.class]; });
}

static NSIndexPath *lastItem(UICollectionView *list) {
    for (NSInteger section = list.numberOfSections - 1; section >= 0; section--) {
        NSInteger items = [list numberOfItemsInSection:section];
        if (items > 0) return [NSIndexPath indexPathForItem:items - 1 inSection:section];
    }
    return nil;
}

NSIndexPath *SGSettingsLogOutPath(UICollectionView *list) {
    for (UICollectionViewCell *cell in list.visibleCells) {
        if (!containsLogOut(cell)) continue;
        NSIndexPath *path = [list indexPathForCell:cell];
        if (path) {
            objc_setAssociatedObject(list, &kLogOutPathKey, path, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return path;
        }
    }
    NSIndexPath *known = objc_getAssociatedObject(list, &kLogOutPathKey);
    if (known && known.section < list.numberOfSections && known.item < [list numberOfItemsInSection:known.section]) return known;
    return lastItem(list);
}

// The control's own events: Spotify's buttons may answer the primary action rather than a touch up.
static UIControlEvents eventsOf(UIControl *control) {
    __block UIControlEvents events = 0;
    if (@available(iOS 14.0, *)) {
        [control enumerateEventHandlers:^(UIAction *action, id target, SEL selector, UIControlEvents event, BOOL *stop) {
            events |= event;
        }];
    }
    if (control.allTargets.count) events |= control.allControlEvents;
    return events;
}

static BOOL press(UIView *view) {
    if ([view isKindOfClass:UIControl.class]) {
        UIControl *control = (UIControl *)view;
        UIControlEvents events = eventsOf(control);
        UIControlEvents send = (events & UIControlEventPrimaryActionTriggered) && !(events & UIControlEventTouchUpInside)
            ? UIControlEventPrimaryActionTriggered : UIControlEventTouchUpInside;
        [control sendActionsForControlEvents:send];
        return YES;
    }
    return view && [view accessibilityActivate];
}

BOOL SGSettingsMergeLogOut(UICollectionView *list) {
    NSIndexPath *path = SGSettingsLogOutPath(list);
    if (!path) return NO;
    UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
    CGPoint offset = list.contentOffset;
    BOOL moved = NO;
    if (!cell) {
        [list scrollToItemAtIndexPath:path atScrollPosition:UICollectionViewScrollPositionCenteredVertically animated:NO];
        [list layoutIfNeeded];
        cell = [list cellForItemAtIndexPath:path];
        moved = YES;
    }
    UIView *control = logOutControlIn(cell);
    SGLog(@"settings: log out pressed: %@ in row %ld.%ld%@", control ? NSStringFromClass(control.class) : @"no button",
          (long)path.section, (long)path.item, moved ? @", brought on screen for it" : @"");
    BOOL pressed = press(control);
    if (moved) [list setContentOffset:offset animated:NO];
    return pressed;
}

#pragma mark - the insets

// An inset grown by extra over what Spotify set: if Spotify has set it again since, its new value is the base.
static void growInset(UICollectionView *list, BOOL top, CGFloat extra) {
    char *key = top ? &kTopKey : &kBottomKey;
    NSArray<NSNumber *> *state = objc_getAssociatedObject(list, key);
    UIEdgeInsets inset = list.contentInset;
    CGFloat current = top ? inset.top : inset.bottom;
    CGFloat base = state && fabs(state[1].doubleValue - current) < 0.5 ? state[0].doubleValue : current;
    CGFloat want = base + extra;
    objc_setAssociatedObject(list, key, @[@(base), @(want)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (fabs(want - current) < 0.5) return;
    if (top) inset.top = want; else inset.bottom = want;
    list.contentInset = inset;
}

static void restoreInset(UICollectionView *list, BOOL top) {
    char *key = top ? &kTopKey : &kBottomKey;
    NSArray<NSNumber *> *state = objc_getAssociatedObject(list, key);
    if (!state) return;
    UIEdgeInsets inset = list.contentInset;
    CGFloat current = top ? inset.top : inset.bottom;
    if (fabs(state[1].doubleValue - current) < 0.5) {
        if (top) inset.top = state[0].doubleValue; else inset.bottom = state[0].doubleValue;
        list.contentInset = inset;
    }
    objc_setAssociatedObject(list, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#pragma mark - the page

UILabel *SGSettingsMergeHeading(UICollectionView *list) {
    return objc_getAssociatedObject(list, &kHeadingKey);
}

UIButton *SGSettingsMergeLogOutButton(UICollectionView *list) {
    UIView *row = objc_getAssociatedObject(list, &kLogOutRowKey);
    return row.subviews.firstObject;
}

static UIView *logOutRow(UICollectionView *list) {
    UIView *row = objc_getAssociatedObject(list, &kLogOutRowKey);
    if (row) return row;
    row = [UIView new];
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button setTitle:@"Log out" forState:UIControlStateNormal];
    [button setTitleColor:UIColor.blackColor forState:UIControlStateNormal];
    [button setTitleColor:[UIColor colorWithWhite:0 alpha:0.5] forState:UIControlStateHighlighted];
    button.backgroundColor = UIColor.whiteColor;
    button.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    button.accessibilityIdentifier = @"Vesper.Settings.LogOut";
    button.layer.cornerCurve = kCACornerCurveContinuous;
    __weak UICollectionView *weakList = list;
    [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
        UICollectionView *strongList = weakList;
        if (strongList) SGSettingsMergeLogOut(strongList);
    }] forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:button];
    objc_setAssociatedObject(list, &kLogOutRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return row;
}

// Spotify's own Log out label, once its row has been on screen: its font is the one to copy.
static void readSpotifyLook(UICollectionView *list, UICollectionViewCell *cell) {
    if (objc_getAssociatedObject(list, &kSpotifyFontKey)) return;
    UILabel *label = (UILabel *)find(cell, ^BOOL(UIView *v) {
        return [v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqualToString:@"Log out"];
    });
    if (label.font) objc_setAssociatedObject(list, &kSpotifyFontKey, label.font, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (objc_getAssociatedObject(list, &kLoggedKey)) return;
    objc_setAssociatedObject(list, &kLoggedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *control = logOutControlIn(cell);
    UIControlEvents events = [control isKindOfClass:UIControl.class] ? eventsOf((UIControl *)control) : 0;
    SGLog(@"settings: Spotify's log out button: %@, a control %d, events 0x%lx, font %@",
          control ? NSStringFromClass(control.class) : @"none", [control isKindOfClass:UIControl.class], (unsigned long)events,
          label.font.fontName ?: @"-");
}

// Placed on every layout of the list, and a placement can have the list laid out again (Vesper's rows resized, measured
// again, the list told to lay out): kept going, that never ends, iOS draws nothing meanwhile, and the app froze as
// Settings opened (4 December: "it happened a lot"; once mid-test, closed by iOS). Past kMostPlacements in one turn of
// the main loop, placing waits for the next turn, which ends the loop; what it saw is logged (a few times at most).
static const NSUInteger kMostPlacements = 200;
static NSUInteger sg_placements, sg_stops;
static BOOL sg_resetQueued;
static __weak UICollectionView *sg_stoppedList;

NSUInteger SGSettingsMergeStops(void) { return sg_stops; }

static BOOL placementAllowed(UICollectionView *list, UIView *vesper, CGFloat height) {
    if (!sg_resetQueued) {
        sg_resetQueued = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL stopped = sg_placements > kMostPlacements;
            sg_resetQueued = NO;
            sg_placements = 0;
            // Placed once more now the loop is over, so the page is not left as the loop had it.
            if (stopped) [sg_stoppedList setNeedsLayout];
        });
    }
    if (++sg_placements <= kMostPlacements) return YES;
    if (sg_placements == kMostPlacements + 1) {
        sg_stops++;
        sg_stoppedList = list;
        if (sg_stops <= 3)
            SGLog(@"settings: Spotify's list laid out %lu times in one go, a loop; Vesper's rows wait for the next turn (list %.0fx%.0f, "
                  @"content %.1f, insets %.1f/%.1f; Vesper's at %.1f, %.1f tall, asked %.1f)", (unsigned long)kMostPlacements,
                  list.bounds.size.width, list.bounds.size.height, list.contentSize.height, list.contentInset.top,
                  list.contentInset.bottom, vesper.frame.origin.y, vesper.frame.size.height, height);
    }
    return NO;
}

CGRect SGSettingsMergePlace(UICollectionView *list, UIView *vesper, CGFloat height, UIFont *heading) {
    CGFloat width = list.bounds.size.width;
    if (width <= 0) return vesper.frame;
    if (!placementAllowed(list, vesper, height)) return vesper.frame;

    // "Spotify" over Spotify's rows, in the space the top inset grows by.
    UILabel *title = objc_getAssociatedObject(list, &kHeadingKey);
    if (!title) {
        title = [UILabel new];
        title.text = @"Spotify";
        title.textColor = UIColor.whiteColor;
        title.accessibilityTraits = UIAccessibilityTraitHeader;
        objc_setAssociatedObject(list, &kHeadingKey, title, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (heading) title.font = heading;
    if (title.superview != list) [list addSubview:title];
    title.frame = CGRectMake(12, -SGSettingsHeadingSpace + 8, width - 24, 41);
    growInset(list, YES, SGSettingsHeadingSpace);

    // Vesper's rows where Spotify's Log out row is, that row hidden.
    // Until its row has been on screen the last row is taken for it; a last row seen to be something else means
    // this list has no Log out row to take over, and Vesper's rows simply follow Spotify's.
    NSIndexPath *path = SGSettingsLogOutPath(list);
    UICollectionViewCell *spotifyRow = path ? [list cellForItemAtIndexPath:path] : nil;
    if (spotifyRow && !containsLogOut(spotifyRow)) {
        if (!objc_getAssociatedObject(list, &kNoLogOutKey)) SGLog(@"settings: no log out row in Spotify's list, Vesper's rows follow it");
        objc_setAssociatedObject(list, &kNoLogOutKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        spotifyRow = nil;
    } else if (spotifyRow) {
        objc_setAssociatedObject(list, &kNoLogOutKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL takeOver = path && !objc_getAssociatedObject(list, &kNoLogOutKey);
    UICollectionViewLayoutAttributes *attributes = takeOver ? [list layoutAttributesForItemAtIndexPath:path] : nil;
    CGFloat top = attributes ? CGRectGetMinY(attributes.frame) : list.contentSize.height;
    SGWeakCell *held = objc_getAssociatedObject(list, &kHiddenCellKey);
    if (held.cell && held.cell != spotifyRow) held.cell.hidden = NO;
    if (spotifyRow) {
        readSpotifyLook(list, spotifyRow);
        spotifyRow.hidden = YES;
        SGWeakCell *box = [SGWeakCell new];
        box.cell = spotifyRow;
        objc_setAssociatedObject(list, &kHiddenCellKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (vesper.superview != list) [list addSubview:vesper];
    CGRect frame = CGRectMake(0, top, width, height);
    if (!CGRectEqualToRect(vesper.frame, frame)) vesper.frame = frame;

    // Log out, last: a white pill like Spotify's, in Spotify's font once read.
    UIView *row = logOutRow(list);
    if (!takeOver) {
        [row removeFromSuperview];
        growInset(list, NO, MAX(0, top + height - list.contentSize.height));
        return frame;
    }
    if (row.superview != list) [list addSubview:row];
    row.frame = CGRectMake(0, top + height, width, SGSettingsLogOutRowHeight);
    UIButton *button = row.subviews.firstObject;
    UIFont *spotifyFont = objc_getAssociatedObject(list, &kSpotifyFontKey);
    if (spotifyFont && button.titleLabel.font != spotifyFont) button.titleLabel.font = spotifyFont;
    CGSize text = [button.currentTitle sizeWithAttributes:@{NSFontAttributeName: button.titleLabel.font}];
    CGFloat pillWidth = ceil(text.width) + 48, pillHeight = 44;
    button.frame = CGRectMake(floor((width - pillWidth) / 2), 24, pillWidth, pillHeight);
    button.layer.cornerRadius = pillHeight / 2;

    CGFloat end = top + height + SGSettingsLogOutRowHeight;
    growInset(list, NO, MAX(0, end - list.contentSize.height));
    return frame;
}

void SGSettingsMergeRemove(UICollectionView *list) {
    [SGSettingsMergeHeading(list) removeFromSuperview];
    [objc_getAssociatedObject(list, &kLogOutRowKey) removeFromSuperview];
    SGWeakCell *held = objc_getAssociatedObject(list, &kHiddenCellKey);
    held.cell.hidden = NO;
    objc_setAssociatedObject(list, &kHiddenCellKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    restoreInset(list, YES);
    restoreInset(list, NO);
}
