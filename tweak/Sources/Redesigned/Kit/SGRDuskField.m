#import "Core/SGCore.h"
#import "SGRDuskField.h"
#import "SGRTokens.h"

static char kDuskKey, kStrippedKey;

// The navy holds its colour this far down the content, then fades out by kSpan; kOver reaches above the top for
// the list's pull past its top.
static const CGFloat kHold = 0.30, kSpan = 560, kOver = 600;

CAGradientLayer *SGRDuskLayerOf(UIScrollView *list) {
    return list ? objc_getAssociatedObject(list, &kDuskKey) : nil;
}

// A cell's own plain surface, a few levels down, made clear once.
static void stripBase(UIView *view, NSUInteger depth) {
    if (SGIsBaseSurface(view.layer.backgroundColor)) view.layer.backgroundColor = NULL;
    if (depth == 0) return;
    for (UIView *sub in view.subviews) stripBase(sub, depth - 1);
}

void SGRPaintDusk(UIScrollView *list) {
    if (!list || list.bounds.size.width < 1) return;
    CAGradientLayer *dusk = objc_getAssociatedObject(list, &kDuskKey);
    if (!dusk) {
        dusk = [CAGradientLayer layer];
        dusk.zPosition = -1;
        UIColor *navy = SGRDusk();
        dusk.colors = @[(id)navy.CGColor, (id)navy.CGColor, (id)[navy colorWithAlphaComponent:0].CGColor];
        dusk.locations = @[@0, @((kOver + kSpan * kHold) / (kOver + kSpan)), @1];
        objc_setAssociatedObject(list, &kDuskKey, dusk, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [list.layer insertSublayer:dusk atIndex:0];
        static dispatch_once_t once;
        dispatch_once(&once, ^{ SGLog(@"redesign: Vesper's dusk at the top of %@", list.class); });
    } else if (dusk.superlayer != list.layer) {
        [list.layer insertSublayer:dusk atIndex:0];
    }
    CGRect frame = CGRectMake(0, -kOver - list.adjustedContentInset.top, list.bounds.size.width, kOver + kSpan);
    if (!CGRectEqualToRect(dusk.frame, frame)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        dusk.frame = frame;
        [CATransaction commit];
    }
    if (![list isKindOfClass:UICollectionView.class]) return;
    for (UICollectionViewCell *cell in ((UICollectionView *)list).visibleCells) {
        if (CGRectGetMinY(cell.frame) > kSpan) continue;
        if (objc_getAssociatedObject(cell, &kStrippedKey)) continue;
        objc_setAssociatedObject(cell, &kStrippedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        stripBase(cell, 3);
    }
}
