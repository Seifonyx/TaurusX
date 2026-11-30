// Covers the mod puts in an image view itself, and Spotify's placeholder drawn over them (LocalFiles.h, SGMarkedCover).
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Shared/LocalFiles/LocalFiles.h"

static char kMarkedKey;

UIImage *SGMarkedCover(UIImage *image) {
    if (image) objc_setAssociatedObject(image, &kMarkedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return image;
}

BOOL SGIsMarkedCover(UIImage *image) {
    return image && objc_getAssociatedObject(image, &kMarkedKey) != nil;
}

// Encore's image view holds the picture's UIImageView and a PlaceholderView beside it, which Spotify shows over the
// picture while its own loading has nothing (a local file without a cover in it). A cover put in by the mod was under
// it: the player showed the picture for a moment and then the grey placeholder, while the lock screen had the cover.
static void placeholdersFor(UIView *holder) {
    BOOL marked = NO;
    for (UIView *part in holder.subviews)
        if ([part isKindOfClass:UIImageView.class] && SGIsMarkedCover(((UIImageView *)part).image)) marked = YES;
    for (UIView *part in holder.subviews) {
        if ([part isKindOfClass:UIImageView.class] || ![NSStringFromClass(part.class) containsString:@"Placeholder"]) continue;
        CGFloat alpha = marked ? 0 : 1;
        if (marked || objc_getAssociatedObject(part, &kMarkedKey)) {
            if (part.alpha != alpha) part.alpha = alpha;
            objc_setAssociatedObject(part, &kMarkedKey, marked ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

void SGShowMarkedCover(UIImageView *image, UIView *root) {
    if (!image || !SGIsMarkedCover(image.image)) return;
    if (image.hidden) image.hidden = NO;
    if (image.alpha < 1) image.alpha = 1;
    for (UIView *view = image; view && view != root && view.superview; view = view.superview) {
        if (view.superview.subviews.lastObject != view) [view.superview bringSubviewToFront:view];
        if (view.superview == root) break;
    }
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root ?: image.superview];
    while (queue.count) {
        UIView *view = queue.lastObject;
        [queue removeLastObject];
        if (view != image && ![view isKindOfClass:UIImageView.class] && [NSStringFromClass(view.class) containsString:@"Placeholder"]) {
            if (view.alpha != 0) view.alpha = 0;
            objc_setAssociatedObject(view, &kMarkedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            continue;
        }
        [queue addObjectsFromArray:view.subviews];
    }
}

%hook _TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView
- (void)layoutSubviews {
    %orig;
    placeholdersFor((UIView *)self);
}
- (void)didAddSubview:(UIView *)subview {
    %orig;
    placeholdersFor((UIView *)self);
}
%end

%hook UIImageView
- (void)setImage:(UIImage *)image {
    %orig;
    UIView *holder = ((UIView *)self).superview;
    static Class encore;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ encore = NSClassFromString(@"_TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView"); });
    if (encore && [holder isKindOfClass:encore]) placeholdersFor(holder);
}
%end

%ctor {
    %init;
}
