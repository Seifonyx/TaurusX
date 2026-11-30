// Spotify's side drawer offers "Add account" under the profile. Run in LiveContainer (TaurusX's home) the sign-in it
// opens hands back through Spotify's own URL scheme, which LiveContainer cannot register with the system, so the
// second account never arrives and Spotify shows an error. It cannot be made to work from inside the app, so the
// row is taken out: measured at no height, so the rows after it close up, and neither seen, tapped nor read out.
//
// Either look: the drawer is Spotify's in both.
#import "Core/SGCore.h"

static char kDroppedKey;

static BOOL isAddAccountText(NSString *text) {
    if (![text isKindOfClass:NSString.class] || text.length > 24) return NO;
    NSString *plain = [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    return [plain isEqualToString:@"add account"] || [plain isEqualToString:@"add an account"];
}

// The drawer's list, by its class name (SideDrawerListCollectionView, trees/test6.txt). Classes already looked at are
// remembered, so a cell anywhere else in the app costs a pointer compare, not a string.
static BOOL isDrawerList(UIView *view) {
    if (![view isKindOfClass:UICollectionView.class]) return NO;
    static CFMutableDictionaryRef seen;
    if (!seen) seen = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    Class cls = object_getClass(view);
    const void *known = CFDictionaryGetValue(seen, (__bridge const void *)cls);
    if (known) return known == kCFBooleanTrue;
    BOOL drawer = [NSStringFromClass(cls) containsString:@"SideDrawerListCollectionView"];
    CFDictionarySetValue(seen, (__bridge const void *)cls, drawer ? kCFBooleanTrue : kCFBooleanFalse);
    return drawer;
}

static BOOL holdsAddAccount(UIView *cell) {
    if (isAddAccountText(cell.accessibilityLabel)) return YES;
    __block BOOL found = NO;
    SGForEachView(cell, ^(UIView *view) {
        if (found) return;
        if ([view isKindOfClass:UILabel.class] && isAddAccountText(((UILabel *)view).text)) found = YES;
        else if ([view isKindOfClass:UIButton.class] && isAddAccountText([(UIButton *)view titleForState:UIControlStateNormal])) found = YES;
        else if (isAddAccountText(view.accessibilityLabel)) found = YES;
    });
    return found;
}

// Out of sight and out of reach; a reused cell that holds another row again gets all of it back.
static void drop(UICollectionViewCell *cell, BOOL dropped) {
    BOOL was = objc_getAssociatedObject(cell, &kDroppedKey) != nil;
    if (was == dropped) return;
    objc_setAssociatedObject(cell, &kDroppedKey, dropped ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    cell.contentView.hidden = dropped;
    cell.userInteractionEnabled = !dropped;
    cell.accessibilityElementsHidden = dropped;
    cell.clipsToBounds = dropped;
    if (dropped) SGLog(@"drawer: Add account taken out (its sign-in cannot come back in LiveContainer)");
}

static BOOL isAddAccountCell(UICollectionViewCell *cell) {
    UIView *list = cell.superview;
    while (list && ![list isKindOfClass:UICollectionView.class]) list = list.superview;
    return list && isDrawerList(list) && holdsAddAccount(cell.contentView);
}

static UICollectionViewLayoutAttributes *measured(UICollectionViewCell *cell, UICollectionViewLayoutAttributes *attributes) {
    BOOL dropped = isAddAccountCell(cell);
    drop(cell, dropped);
    if (!dropped) return attributes;
    UICollectionViewLayoutAttributes *none = [attributes copy];
    none.size = CGSizeMake(attributes.size.width, 0);
    return none;
}

%hook UICollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    return measured((UICollectionViewCell *)self, %orig);
}
%end

// Spotify's list cell measures itself without asking UICollectionViewCell's answer (Element_List, as AlbumSections.x
// finds), so it is asked too.
%group ElementListCell
%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    return measured((UICollectionViewCell *)self, %orig);
}
%end
%end

// Whatever the layout does with the height, the row is never seen or tapped: checked again after every layout pass
// of the drawer, and the layout asked once more when a row turns out to be Add account only then.
%hook UICollectionView
- (void)layoutSubviews {
    %orig;
    UICollectionView *list = (UICollectionView *)self;
    if (!isDrawerList(list)) return;
    BOOL again = NO;
    for (UICollectionViewCell *cell in list.visibleCells) {
        BOOL dropped = holdsAddAccount(cell.contentView);
        BOOL was = objc_getAssociatedObject(cell, &kDroppedKey) != nil;
        drop(cell, dropped);
        if (dropped && cell.bounds.size.height > 0.5) again = again || !was;
    }
    if (again) dispatch_async(dispatch_get_main_queue(), ^{ [list.collectionViewLayout invalidateLayout]; });
}
%end

%ctor {
    %init;
    Class elementCell = objc_getClass("_TtC12Element_List18CollectionViewCell");
    if (elementCell) %init(ElementListCell, _TtC12Element_List18CollectionViewCell = elementCell);
}
