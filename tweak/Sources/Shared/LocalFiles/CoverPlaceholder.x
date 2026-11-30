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

static char kSizedKey;

UIImage *SGMarkedCoverSized(UIImage *cover, CGSize size) {
    if (!cover || size.width < 1 || size.height < 1) return nil;
    NSMutableDictionary<NSString *, UIImage *> *sized = objc_getAssociatedObject(cover, &kSizedKey);
    if (!sized) {
        sized = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(cover, &kSizedKey, sized, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSString *key = NSStringFromCGSize(size);
    UIImage *made = sized[key];
    if (made) return made;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = YES;
    made = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        // Filled, as the image view's aspect fill would: the middle of a cover that is not square.
        CGFloat scale = MAX(size.width / MAX(cover.size.width, 1), size.height / MAX(cover.size.height, 1));
        CGSize drawn = CGSizeMake(cover.size.width * scale, cover.size.height * scale);
        [cover drawInRect:CGRectMake((size.width - drawn.width) / 2, (size.height - drawn.height) / 2, drawn.width, drawn.height)];
    }];
    SGMarkedCover(made);
    if (sized.count > 8) [sized removeAllObjects];
    sized[key] = made;
    return made;
}

@interface SGCoverOverlay : UIImageView
@end
@implementation SGCoverOverlay
@end

static char kOverlayKey;

void SGOverlayCover(UIView *box, UIImage *cover) {
    // Never one in another: the overlay is itself a rounded square of the size a caller looks for.
    if (!box || [box isKindOfClass:SGCoverOverlay.class]) return;
    SGCoverOverlay *overlay = objc_getAssociatedObject(box, &kOverlayKey);
    if (!cover) {
        if (overlay) {
            [overlay removeFromSuperview];
            objc_setAssociatedObject(box, &kOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!overlay) {
        overlay = [[SGCoverOverlay alloc] initWithFrame:box.bounds];
        overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        overlay.contentMode = UIViewContentModeScaleAspectFill;
        overlay.clipsToBounds = YES;
        overlay.userInteractionEnabled = NO;
        overlay.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(box, &kOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (overlay.image != cover) overlay.image = SGIsMarkedCover(cover) ? cover : SGMarkedCover(cover);
    if (overlay.superview != box) [box addSubview:overlay];
    else if (box.subviews.lastObject != overlay) [box bringSubviewToFront:overlay];
    if (!CGRectEqualToRect(overlay.frame, box.bounds)) overlay.frame = box.bounds;
    overlay.layer.cornerRadius = box.layer.cornerRadius;
    overlay.layer.cornerCurve = box.layer.cornerCurve;
}

void SGUnshowMarkedCovers(UIView *root) {
    if (!root) return;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSMutableArray<UIView *> *overlays = [NSMutableArray array];
    while (queue.count) {
        UIView *view = queue.lastObject;
        [queue removeLastObject];
        if ([view isKindOfClass:SGCoverOverlay.class]) {
            [overlays addObject:view];
            continue;
        }
        if ([view isKindOfClass:UIImageView.class] && SGIsMarkedCover(((UIImageView *)view).image)) ((UIImageView *)view).image = nil;
        if (![view isKindOfClass:UIImageView.class] && objc_getAssociatedObject(view, &kMarkedKey)) {
            view.alpha = 1;
            objc_setAssociatedObject(view, &kMarkedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [queue addObjectsFromArray:view.subviews];
    }
    for (UIView *overlay in overlays) [overlay removeFromSuperview];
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
