#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDuskField.h"
#import "Library.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Settings/SGPageStyle.h"

NSString *const SGRLibraryListIdentifier = @"YourLibraryContent.collectionView";

static const CGFloat kRowInset = 8;
static char kTitleKey, kRowWatchedKey;
static char kRecentsKey, kSearchKey, kPlusKey, kHeaderTitleKey;
static char kBackKey, kMenuKey, kFolderPlusKey, kPlayKey, kPauseKey, kFolderTitleKey;

// The selected filter pill's fill (from the Taurus 2 fork): the accent of Appearance, else Spotify's green.
static UIColor *sgrActiveGreenColor(void) {
    return SGRAccent();
}

static void vanish(UIView *view) {
    if (!view) return;
    if (view.alpha != 0) view.alpha = 0;
    if (view.userInteractionEnabled) view.userInteractionEnabled = NO;
    view.accessibilityElementsHidden = YES;
}

BOOL SGRLibraryHideChipsOn(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGHidden(SGRKeyLibraryHideChips); });
    return on;
}

static UIView *childNamed(UIView *host, NSString *marker) {
    for (UIView *sub in host.subviews) {
        if ([NSStringFromClass(sub.class) containsString:marker]) return sub;
    }
    return nil;
}

void SGRLibraryClearScrim(UIView *header) {
    vanish(childNamed(header, @"GradientView"));
}

#pragma mark - filter pills

static BOOL isFilterPillSelected(UIView *view) {
    if ([view isKindOfClass:UIControl.class] && ((UIControl *)view).isSelected) return YES;

    __block BOOL childSelected = NO;
    SGForEachView(view, ^(UIView *sub) {
        if (childSelected) return;
        if ([sub isKindOfClass:UIControl.class] && ((UIControl *)sub).isSelected) {
            childSelected = YES;
        }
    });
    if (childSelected) return YES;

    UIColor *bg = view.backgroundColor ?: [UIColor colorWithCGColor:view.layer.backgroundColor];
    if (!bg) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if ([bg getRed:&r green:&g blue:&b alpha:&a] && a > 0.1) {
        return g > 0.55 && g > r * 1.4 && g > b * 1.4;
    }
    return NO;
}

static void styleFilterPillView(UIView *pill) {
    if (!pill || pill.bounds.size.width < 12 || pill.bounds.size.height < 12) return;
    BOOL selected = isFilterPillSelected(pill);
    UIColor *activeFill = sgrActiveGreenColor();
    UIColor *inactiveFill = [UIColor colorWithWhite:1.0 alpha:0.12];
    UIColor *fill = selected ? activeFill : inactiveFill;

    pill.backgroundColor = fill;
    pill.layer.backgroundColor = fill.CGColor;
    pill.layer.cornerRadius = MIN(17, CGRectGetHeight(pill.bounds) * 0.5);
    pill.layer.masksToBounds = YES;

    UIColor *labelColor = selected ? UIColor.blackColor : SGRPrimary();
    SGForEachView(pill, ^(UIView *sub) {
        if ([sub isKindOfClass:UILabel.class]) {
            ((UILabel *)sub).textColor = labelColor;
        } else if ([sub isKindOfClass:UIButton.class]) {
            UIButton *btn = (UIButton *)sub;
            [btn setTitleColor:labelColor forState:UIControlStateNormal];
            [btn setTitleColor:UIColor.blackColor forState:UIControlStateSelected];
        }
    });
}

static void styleLibraryFilterBar(UIView *header) {
    UIView *filtersView = childNamed(header, @"YourLibraryHeaderContentFiltersView");
    if (!filtersView || filtersView.hidden || filtersView.alpha <= 0.01) return;

    SGForEachView(filtersView, ^(UIView *view) {
        if (view == filtersView) return;
        if (view.bounds.size.height >= 24 && view.bounds.size.height <= 44 &&
            view.bounds.size.width >= 28 && view.bounds.size.width < filtersView.bounds.size.width * 0.65) {
            __block BOOL hasLabel = NO;
            SGForEachView(view, ^(UIView *child) {
                if ([child isKindOfClass:UILabel.class] || [child isKindOfClass:UIButton.class]) {
                    hasLabel = YES;
                }
            });
            if (hasLabel) styleFilterPillView(view);
        }
    });
}

#pragma mark - the controls

static NSMutableArray<UIView *> *controlsIn(UIView *header, NSArray<NSString *> *identifiers, const void **keys) {
    NSMutableArray<UIView *> *found = [NSMutableArray array];
    for (NSUInteger i = 0; i < identifiers.count; i++) {
        UIView *control = SGRFindByIdentifier(header, identifiers[i], keys[i]);
        if (control && !control.hidden && control.alpha > 0.01 && control.bounds.size.width > 1) [found addObject:control];
    }
    return found;
}

static CGFloat placeTrailing(UIView *header, NSArray<UIView *> *controls) {
    CGFloat right = header.bounds.size.width - kRowInset;
    for (UIView *control in controls.reverseObjectEnumerator) {
        CGFloat width = control.bounds.size.width;
        // The centre is where Auto Layout put the control, whatever transform is on it; its frame is not.
        CGFloat natural = [control.superview convertPoint:CGPointZero toView:header].x + control.center.x - width / 2;
        CGAffineTransform move = CGAffineTransformMakeTranslation(right - width - natural, 0);
        if (!CGAffineTransformEqualToTransform(control.transform, move)) control.transform = move;
        right -= width;
    }
    return right;
}

static void watchRow(UIView *row, UIView *header, NSArray<UIView *> *(*place)(UIView *header)) {
    if (!row || objc_getAssociatedObject(row, &kRowWatchedKey)) return;
    objc_setAssociatedObject(row, &kRowWatchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakHeader = header;
    SGRObserveLayout(row, ^(UIView *view) {
        UIView *owner = weakHeader;
        if (!owner || ![view isDescendantOfView:owner]) return;
        styleLibraryFilterBar(owner);
        // Once, the first time the row's pass finds a control away from where the page's pass left it.
        static BOOL logged;
        NSMutableArray<NSNumber *> *before = logged ? nil : [NSMutableArray array];
        for (UIView *sub in before ? view.subviews : @[]) [before addObject:@(sub.transform.tx)];
        NSArray<UIView *> *placed = place(owner);
        if (!before || !owner.window) return;
        for (NSUInteger i = 0; i < before.count && i < view.subviews.count; i++) {
            if (fabs(view.subviews[i].transform.tx - before[i].doubleValue) < 0.5) continue;
            logged = YES;
            SGLog(@"redesign library: the header's row laid out on its own after the page, its %lu controls placed again",
                  (unsigned long)placed.count);
            break;
        }
    });
}

#pragma mark - the title

static NSString *textIn(UIView *label) {
    __block NSString *text = nil;
    SGForEachView(label, ^(UIView *view) {
        if (!text && [view isKindOfClass:UILabel.class] && ((UILabel *)view).text.length) text = ((UILabel *)view).text;
    });
    return text;
}

static UILabel *titleIn(UIView *header) {
    UILabel *title = objc_getAssociatedObject(header, &kTitleKey);
    if (!title) {
        title = [UILabel new];
        title.textColor = SGRPrimary();
        title.accessibilityTraits = UIAccessibilityTraitHeader;
        title.adjustsFontSizeToFitWidth = YES;
        title.minimumScaleFactor = 0.6;
        title.userInteractionEnabled = NO;
        objc_setAssociatedObject(header, &kTitleKey, title, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (title.superview != header) [header addSubview:title];
    return title;
}

// The title Spotify's own says, so it follows the app's language, in the Music app's size on the row's middle.
static void layoutTitle(UIView *header, UIView *spotifyTitle, CGFloat leading, CGFloat trailing, CGFloat middle) {
    UILabel *title = titleIn(header);
    NSString *text = textIn(spotifyTitle);
    if (text.length && ![title.text isEqualToString:text]) {
        title.text = text;
        title.accessibilityLabel = text;
    }
    UIFont *font = SGRDisplayFont(UIFontTextStyleLargeTitle, UIFontWeightHeavy, UIContentSizeCategoryLarge);
    if (![title.font isEqual:font]) title.font = font;

    CGFloat height = ceil(font.lineHeight);
    CGRect frame = CGRectMake(leading, round(middle - height / 2), MAX(0, trailing - SGRGrid - leading), height);
    if (!CGRectEqualToRect(title.frame, frame)) title.frame = frame;
}

#pragma mark - the two headers

static char kFaceKey;

// The avatar: from 9.1.90 the side drawer button (id=Components.UI.SideDrawerButton), as HomeHeader.x finds it;
// before that the AdaptiveFaceContainer class, which 9.1.90 renamed.
static BOOL isFace(UIView *view) {
    static Class faceClass;
    if (!faceClass) faceClass = NSClassFromString(@"_TtC29ListeningActivity_ElementsKit21AdaptiveFaceContainer");
    if (faceClass && [view isKindOfClass:faceClass]) return YES;
    return [view.accessibilityIdentifier isEqualToString:@"Components.UI.SideDrawerButton"];
}

static UIView *faceIn(UIView *header) {
    UIView *face = SGRFindByIdentifier(header, @"Components.UI.SideDrawerButton", &kFaceKey);
    if (face && face.bounds.size.width > 1) return face;
    __block UIView *found = nil;
    SGForEachView(header, ^(UIView *view) {
        if (!found && isFace(view) && view.bounds.size.width > 1) found = view;
    });
    return found;
}

#pragma mark - adding songs

static char kAddSongsKey;

static UIButton *buttonIn(UIView *view) {
    if ([view isKindOfClass:UIButton.class]) return (UIButton *)view;
    for (UIView *sub in view.subviews) {
        UIButton *found = buttonIn(sub);
        if (found) return found;
    }
    return nil;
}

// Spotify's own "+" (Create) does what it did, as the menu's first item, and the second adds songs from the Files app
// to Local Files without leaving Spotify. Its target is sent the tap it would have had: the menu takes the tap itself.
static void offerAddSongs(UIView *plus) {
    UIButton *button = buttonIn(plus);
    if (!button || objc_getAssociatedObject(button, &kAddSongsKey)) return;
    objc_setAssociatedObject(button, &kAddSongsKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIButton *weakButton = button;
    UIAction *create = [UIAction actionWithTitle:@"Create" image:[UIImage systemImageNamed:@"plus"] identifier:nil
                                         handler:^(UIAction *action) {
        UIButton *spotify = weakButton;
        if (!spotify) return;
        BOOL tapTargets = NO;
        for (id target in spotify.allTargets)
            if ([spotify actionsForTarget:target forControlEvent:UIControlEventTouchUpInside].count) tapTargets = YES;
        [spotify sendActionsForControlEvents:tapTargets ? UIControlEventTouchUpInside : UIControlEventPrimaryActionTriggered];
    }];
    UIAction *add = [UIAction actionWithTitle:@"Add songs from Files" image:[UIImage systemImageNamed:@"music.note.list"]
                                   identifier:nil handler:^(UIAction *action) {
        UIViewController *top = SGTopController();
        if (top) SGLocalFilesPresentImporter(top);
    }];
    button.menu = [UIMenu menuWithChildren:@[create, add]];
    button.showsMenuAsPrimaryAction = YES;
    SGLog(@"redesign library: + offers Create and Add songs from Files (%@)", NSStringFromClass(button.class));
}

static NSArray<UIView *> *placeRoot(UIView *header) {
    UIView *spotifyTitle = SGRFindByIdentifier(header, @"YourLibraryHeader.title", &kHeaderTitleKey);
    vanish(spotifyTitle);
    static const void *keys[] = {&kRecentsKey, &kSearchKey, &kPlusKey};
    NSMutableArray<UIView *> *trailing = controlsIn(header, @[
        @"YourLibraryHeader.recents", @"YourLibraryHeader.search", @"YourLibraryHeader.plus",
    ], keys);
    UIView *plus = SGRFindByIdentifier(header, @"YourLibraryHeader.plus", &kPlusKey);
    if (plus) offerAddSongs(plus);
    UIView *face = faceIn(header);
    SGRNavbarSetProfilePhotoVisible(face);
    if (face && SGFlag(SGRKeyNavbarProfilePhoto, YES)) [trailing addObject:face];
    CGFloat trailingEdge = trailing.count ? placeTrailing(header, trailing) : header.bounds.size.width - kRowInset;
    CGRect rowFrame = SGFrameIn(trailing.firstObject ?: spotifyTitle, header);
    // The avatar is only ours to move once it is found; Spotify's own title holds its place until then.
    CGFloat leading = face ? SGRSideMargin : MAX(SGRSideMargin, CGRectGetMinX(SGFrameIn(spotifyTitle, header)));
    layoutTitle(header, spotifyTitle, leading, trailingEdge, CGRectGetMidY(rowFrame));
    for (UIView *control in trailing) watchRow(control.superview, header, placeRoot);
    return trailing;
}

static NSArray<UIView *> *placeFolder(UIView *header) {
    UIView *spotifyTitle = SGRFindByIdentifier(header, @"YourLibraryFolderHeader.title", &kFolderTitleKey);
    vanish(spotifyTitle);
    UIView *back = SGRFindByIdentifier(header, @"YourLibraryFolderHeader.back", &kBackKey);
    static const void *keys[] = {&kMenuKey, &kFolderPlusKey, &kPlayKey, &kPauseKey};
    NSMutableArray<UIView *> *placed = controlsIn(header, @[
        @"YourLibraryFolderHeader.contextMenu", @"YourLibraryFolderHeader.plus",
        @"YourLibraryFolderHeader.play", @"YourLibraryFolderHeader.pause",
    ], keys);
    if (!placed.count && !back) return placed;

    CGFloat trailingEdge = placed.count ? placeTrailing(header, placed) : header.bounds.size.width - kRowInset;
    if (back) [placed insertObject:back atIndex:0];
    CGRect rowFrame = SGFrameIn(placed.firstObject, header);
    CGFloat leading = back ? CGRectGetMaxX(rowFrame) + SGRGrid : SGRSideMargin;
    layoutTitle(header, spotifyTitle, leading, trailingEdge, CGRectGetMidY(rowFrame));
    for (UIView *control in placed) watchRow(control.superview, header, placeFolder);
    return placed;
}

// The page's list of items: its largest collection view outside the header (the filter pills are one too), looked
// for a few levels down and never inside another collection view, so a layout pass does not walk the rows.
static void collectLists(UIView *view, UIView *header, NSUInteger depth, UICollectionView **best, CGFloat *area) {
    for (UIView *sub in view.subviews) {
        if (sub == header) continue;
        if ([sub isKindOfClass:UICollectionView.class]) {
            CGFloat size = sub.bounds.size.width * sub.bounds.size.height;
            if (size > *area) {
                *area = size;
                *best = (UICollectionView *)sub;
            }
            continue;
        }
        if (depth > 0) collectLists(sub, header, depth - 1, best, area);
    }
}

static UICollectionView *listIn(UIView *page, UIView *header) {
    UICollectionView *best = nil;
    CGFloat area = 0;
    collectLists(page, header, 4, &best, &area);
    return best;
}

static void layoutRoot(UIView *page) {
    UIView *header = childNamed(page, @"YourLibraryHeaderView");
    if (!header) return;
    [header layoutIfNeeded];
    SGRLibraryClearScrim(header);
    SGRPaintDusk(listIn(page, header));
    UIView *chips = childNamed(header, @"YourLibraryHeaderContentFiltersView");
    if (SGRLibraryHideChipsOn()) vanish(chips);

    NSArray<UIView *> *trailing = placeRoot(header);
    styleLibraryFilterBar(header);
    if (!trailing.count) return;

    UIView *face = isFace(trailing.lastObject) ? trailing.lastObject : nil;
    static BOOL logged;
    if (!logged && header.window && face) {
        logged = YES;
        SGLog(@"redesign library: header %@, %lu controls at the trailing edge, avatar %@, chips %@",
              NSStringFromCGRect(header.frame), (unsigned long)trailing.count, face ? @"found" : @"not found",
              chips ? (SGRLibraryHideChipsOn() ? @"hidden" : @"Spotify's") : @"not found");
    }
}

static void layoutFolder(UIView *page) {
    UIView *header = childNamed(page, @"FolderHeaderView");
    if (!header) return;
    [header layoutIfNeeded];
    SGRLibraryClearScrim(header);
    SGRPaintDusk(listIn(page, header));
    UIView *chips = childNamed(header, @"YourLibraryHeaderContentFiltersView");
    if (SGRLibraryHideChipsOn()) vanish(chips);

    NSArray<UIView *> *placed = placeFolder(header);
    styleLibraryFilterBar(header);
    if (!placed.count) return;

    UIView *back = SGRFindByIdentifier(header, @"YourLibraryFolderHeader.back", &kBackKey);
    NSUInteger trailing = placed.count - (back ? 1 : 0);
    static BOOL logged;
    if (!logged && header.window && trailing) {
        logged = YES;
        SGLog(@"redesign library: folder header %@, back %@, %lu controls at the trailing edge, chips %@",
              NSStringFromCGRect(header.frame), back ? @"found" : @"not found", (unsigned long)trailing,
              chips ? (SGRLibraryHideChipsOn() ? @"hidden" : @"Spotify's") : @"not found");
    }
}

%hook _TtC28YourLibrary_YourLibraryXImpl15YourLibraryView
- (void)layoutSubviews {
    %orig;
    layoutRoot((UIView *)self);
}
%end

%hook _TtC22YourLibrary_FolderImpl10FolderView
- (void)layoutSubviews {
    %orig;
    layoutFolder((UIView *)self);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[
        @"_TtC28YourLibrary_YourLibraryXImpl15YourLibraryView",
        @"_TtC22YourLibrary_FolderImpl10FolderView",
        @"_TtC21YourLibrary_CommonKit35YourLibraryHeaderContentFiltersView",
        @"_TtC29ListeningActivity_ElementsKit21AdaptiveFaceContainer",
    ]);
}
