// Covers the mod puts in an image view itself, and Spotify's placeholder drawn over them (LocalFiles.h, SGMarkedCover).
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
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

// The artwork's own picture in the now playing bar: a square UIImageView in Encore's image view (the bar's
// ImageDataElementInput element), never one of the play button's or the progress bar's. Taking every picture 36-500
// wide, the cover went on the play button's ring and image and the progress bar's two tracks, and stayed on the play
// button after the song changed to one without a cover (the screen dump of 30 November, 21:54).
static BOOL isBarArtwork(UIImageView *image, UIView *root) {
    CGSize size = image.bounds.size;
    if (size.width < 36 || size.width > 500 || fabs(size.width - size.height) >= 1) return NO;
    BOOL inArtwork = NO;
    for (UIView *view = image.superview; view && view != root.superview; view = view.superview) {
        NSString *identifier = view.accessibilityIdentifier;
        if ([identifier containsString:@"PlayButton"] || [identifier containsString:@"Slider"] || [identifier containsString:@"duration"]) return NO;
        NSString *name = NSStringFromClass(view.class);
        if ([identifier isEqualToString:@"Encore.ImageView"] || [name containsString:@"Encore9ImageView"]
            || [name containsString:@"ImageDataElementInput"]) inArtwork = YES;
        if (view == root) break;
    }
    return inArtwork;
}

// Every picture the bar's cover was put on, so that it all comes off whatever view the bar is restyled from next.
static NSHashTable<UIImageView *> *barCovered(void) {
    static NSHashTable *covered;
    if (!covered) covered = [NSHashTable weakObjectsHashTable];
    return covered;
}

// What the bar's cover goes over: Encore's image view that holds the artwork's picture, not the picture itself. Spotify
// sets the picture's alpha to 0 when its own loading has nothing (a local file without a cover of its own) and shows its
// placeholder beside it; the cover inside the picture went with it, and the bar showed the grey placeholder until the
// next restyle (1 December: "on 1 picture(s)" in the log, no cover on the screen).
static UIView *overlayBoxOf(UIImageView *image) {
    UIView *holder = image.superview;
    if ([holder.accessibilityIdentifier isEqualToString:@"Encore.ImageView"] || [NSStringFromClass(holder.class) containsString:@"Encore9ImageView"])
        return holder;
    return image;
}

static void uncover(UIImageView *image, BOOL placeholderBack) {
    SGOverlayCover(image, nil);
    if (image.superview) SGOverlayCover(image.superview, nil);
    if (SGIsMarkedCover(image.image)) image.image = nil;
    // The artwork's: the placeholder the cover hid beside it shows again. (Not for a play button's picture, whose
    // surroundings hold the artwork as well.)
    if (placeholderBack) SGUnshowMarkedCovers(image.superview.superview ?: image);
}

NSUInteger SGShowCoverInBar(UIView *root, UIImage *cover, NSUInteger *removed) {
    NSUInteger shown = 0, gone = 0;
    if (!root) return 0;
    if (!cover) {
        for (UIImageView *image in barCovered().allObjects) {
            uncover(image, YES);
            gone++;
        }
        [barCovered() removeAllObjects];
        SGUnshowMarkedCovers(root);
        if (removed) *removed = gone;
        return 0;
    }
    UIImage *marked = SGIsMarkedCover(cover) ? cover : SGMarkedCover(cover);
    NSMutableArray<UIImageView *> *images = [NSMutableArray array];
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    while (queue.count) {
        UIView *view = queue.lastObject;
        [queue removeLastObject];
        if ([view isKindOfClass:SGCoverOverlay.class]) continue;
        if ([view isKindOfClass:UIImageView.class]) [images addObject:(UIImageView *)view];
        [queue addObjectsFromArray:view.subviews];
    }
    for (UIImageView *image in images) {
        if (!isBarArtwork(image, root)) {
            // One the cover was put on before (by an older build, or before the bar was laid out again): Spotify's own
            // picture shows there again.
            if (objc_getAssociatedObject(image, &kOverlayKey) || SGIsMarkedCover(image.image)) {
                uncover(image, NO);
                [barCovered() removeObject:image];
                gone++;
            }
            continue;
        }
        if (image.image != marked) image.image = marked;
        image.contentMode = UIViewContentModeScaleAspectFill;
        image.clipsToBounds = YES;
        SGShowMarkedCover(image, image.superview.superview);
        UIView *box = overlayBoxOf(image);
        if (box != image) SGOverlayCover(image, nil);
        SGOverlayCover(box, marked);
        [barCovered() addObject:image];
        shown++;
    }
    if (removed) *removed = gone;
    return shown;
}

%hook _TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView
- (void)layoutSubviews {
    %orig;
    placeholdersFor((UIView *)self);
}
- (void)didAddSubview:(UIView *)subview {
    %orig;
    UIView *holder = (UIView *)self;
    placeholdersFor(holder);
    // A view Spotify adds (its placeholder) goes under the cover of the mod's over this image view, not over it.
    if (![subview isKindOfClass:SGCoverOverlay.class]) {
        for (UIView *part in holder.subviews) {
            if ([part isKindOfClass:SGCoverOverlay.class]) {
                [holder bringSubviewToFront:part];
                break;
            }
        }
    }
}
%end

#pragma mark - a stand-in while Spotify loads the bar's picture

// Started from a list, a Spotify song's bar showed the placeholder for 0.4-0.8 s while Spotify fetched its picture (a
// recording of 2 December), with the song's cover on the screen all along in the row just tapped. That row's picture is
// put over the bar's artwork meanwhile, and taken away as Spotify's own comes.
@interface SGInterimCover : UIImageView
@end
@implementation SGInterimCover
@end

static void removeInterim(UIView *holder) {
    for (UIView *sub in holder.subviews.copy)
        if ([sub isKindOfClass:SGInterimCover.class]) [sub removeFromSuperview];
}

// The picture of a row on the screen whose labels hold `title` (a list row's small cover), nil when there is none.
static UIImage *rowPictureFor(NSString *title, UIView *except) {
    if (!title.length) return nil;
    __block UIImage *found = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.hidden || found) continue;
            SGForEachView(window, ^(UIView *view) {
                // A row of a list, not one of the bar's own (its title list's cells hold the same title).
                if (found || ![view isKindOfClass:UICollectionViewCell.class] || view.hidden || [view isDescendantOfView:except]
                    || [except isDescendantOfView:view]) return;
                __block BOOL titled = NO;
                __block UIImage *picture = nil;
                SGForEachView(view, ^(UIView *part) {
                    if ([part isKindOfClass:UILabel.class] && [((UILabel *)part).text isEqualToString:title]) titled = YES;
                    if (!picture && [part isKindOfClass:UIImageView.class] && ![part isKindOfClass:SGInterimCover.class]) {
                        UIImage *image = ((UIImageView *)part).image;
                        CGSize size = part.bounds.size;
                        if (image && !image.isSymbolImage && size.width >= 32 && size.width <= 96 && fabs(size.width - size.height) < 1) picture = image;
                    }
                });
                if (titled && picture) found = picture;
            });
        }
    }
    return found;
}

BOOL SGShowInterimBarCover(UIView *root, NSString *title) {
    UIImageView *artwork = nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root ?: [UIView new]];
    while (queue.count && !artwork) {
        UIView *view = queue.lastObject;
        [queue removeLastObject];
        if ([view isKindOfClass:UIImageView.class] && ![view isKindOfClass:SGInterimCover.class] && ![view isKindOfClass:SGCoverOverlay.class]
            && isBarArtwork((UIImageView *)view, root)) artwork = (UIImageView *)view;
        [queue addObjectsFromArray:view.subviews];
    }
    if (!artwork) return NO;
    UIView *holder = overlayBoxOf(artwork);
    BOOL spotifys = artwork.image && artwork.alpha > 0.01 && !artwork.hidden && !SGIsMarkedCover(artwork.image);
    UIImage *stand = spotifys ? nil : rowPictureFor(title, root);
    if (!stand) {
        removeInterim(holder);
        return NO;
    }
    SGInterimCover *interim = nil;
    for (UIView *sub in holder.subviews)
        if ([sub isKindOfClass:SGInterimCover.class]) interim = (SGInterimCover *)sub;
    if (!interim) {
        interim = [[SGInterimCover alloc] initWithFrame:holder.bounds];
        interim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        interim.contentMode = UIViewContentModeScaleAspectFill;
        interim.clipsToBounds = YES;
        interim.userInteractionEnabled = NO;
        [holder addSubview:interim];
        static NSUInteger logged;
        if (logged++ < 6) SGLog(@"now playing bar: \"%@\" has no picture of Spotify's yet; the row's stands in", title);
    }
    if (interim.image != stand) interim.image = stand;
    if (holder.subviews.lastObject != interim) [holder bringSubviewToFront:interim];
    return YES;
}

%hook UIImageView
- (void)setImage:(UIImage *)image {
    %orig;
    UIView *holder = ((UIView *)self).superview;
    static Class encore;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ encore = NSClassFromString(@"_TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView"); });
    if (encore && [holder isKindOfClass:encore]) {
        placeholdersFor(holder);
        // Spotify's own picture came: the stand-in goes.
        if (image && !SGIsMarkedCover(image) && ![self isKindOfClass:SGInterimCover.class]) removeInterim(holder);
    }
}
%end

%ctor {
    %init;
}
