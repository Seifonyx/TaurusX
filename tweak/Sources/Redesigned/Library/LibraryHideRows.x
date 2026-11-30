// Your Library's rows told to the hiding layout as they are laid out (LibraryHide.h): each row's title is its top
// label, Spotify's name for the item ("Liked Songs", "Local Files", a playlist's or an artist's name).
#import "Core/SGCore.h"
#import "Library.h"
#import "LibraryHide.h"

static NSString *titleIn(UIView *row) {
    __block UILabel *top = nil;
    __block CGFloat topY = CGFLOAT_MAX;
    SGForEachView(row, ^(UIView *view) {
        if (![view isKindOfClass:UILabel.class] || view.hidden || view.alpha < 0.01) return;
        UILabel *label = (UILabel *)view;
        if (!label.text.length) return;
        CGFloat y = [label convertRect:label.bounds toView:row].origin.y;
        if (y < topY) {
            topY = y;
            top = label;
        }
    });
    return top.text;
}

static void note(UIView *container) {
    UICollectionViewCell *cell = nil;
    UICollectionView *list = nil;
    for (UIView *view = container; view; view = view.superview) {
        if (!cell && [view isKindOfClass:UICollectionViewCell.class]) cell = (UICollectionViewCell *)view;
        if ([view isKindOfClass:UICollectionView.class]) {
            list = (UICollectionView *)view;
            break;
        }
    }
    if (!cell || ![list.accessibilityIdentifier isEqualToString:SGRLibraryListIdentifier]) return;
    SGRLibraryHideNoteCell(list, cell, titleIn(container));
}

%hook _TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer
- (void)layoutSubviews {
    %orig;
    note((UIView *)self);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
}
