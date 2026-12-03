#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Home.h"

// Vesper's tiles: graphite with a hairline edge and the cover set in at the leading end. The cover gives the tile no
// colour of its own: tinted from the covers, Home came out a patchwork of reds and browns that was not Vesper's.
// How far the cover sits in from the tile's top, bottom and leading edges, and its corners there.
static const CGFloat kInset = 4, kCoverRadius = 6, kTileRadius = 10;
// The original look, when the Home page switch is off.
static const CGFloat kPlainInset = 5, kPlainCoverRadius = 4;

static char kSurfaceKey, kImageKey, kPlayingKey;

static UIColor *untinted(void) {
    static UIColor *color;
    if (!color) color = SGRElevated(UIColor.blackColor);
    return color;
}

UIColor *SGRHomeTileColor(void) {
    return SGRHomeGlassStyle() ? SGRGraphite() : untinted();
}

@interface SGRTileParts : NSObject
@property (nonatomic, weak) UIView *fill;
@property (nonatomic, weak) UIView *square;
@property (nonatomic, weak) UIImageView *cover;
@end

@implementation SGRTileParts
@end

static SGRTileParts *partsOf(UIView *tile) {
    UIView *holder = SGRFindByIdentifier(tile, @"Encore.ImageView", &kImageKey);
    SGRTileParts *parts = [SGRTileParts new];
    for (UIView *sub in holder.subviews) {
        if ([sub isKindOfClass:UIImageView.class]) parts.cover = (UIImageView *)sub;
    }
    parts.square = holder.superview;
    UIView *first = tile.subviews.firstObject;
    if (object_getClass(first) == UIView.class && CGRectEqualToRect(first.frame, tile.bounds)) parts.fill = first;
    return parts;
}

static UIView *surfaceIn(UIView *tile, UIView *fill) {
    UIView *surface = objc_getAssociatedObject(tile, &kSurfaceKey);
    if (!surface) {
        surface = [UIView new];
        surface.userInteractionEnabled = NO;
        surface.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(tile, &kSurfaceKey, surface, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (surface.superview != tile) {
        if (fill) [tile insertSubview:surface aboveSubview:fill];
        else [tile insertSubview:surface atIndex:0];
    }
    if (!CGRectEqualToRect(surface.frame, tile.bounds)) surface.frame = tile.bounds;
    UIColor *color = SGRHomeTileColor();
    if (![surface.backgroundColor isEqual:color]) surface.backgroundColor = color;
    if (!SGRHomeGlassStyle()) return surface;
    CALayer *layer = surface.layer;
    CGFloat radius = MIN(kTileRadius, tile.bounds.size.height / 2);
    if (layer.cornerRadius != radius) layer.cornerRadius = radius;
    if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
    layer.masksToBounds = YES;
    layer.borderWidth = 1;
    layer.borderColor = [UIColor colorWithWhite:1 alpha:SGRIncreaseContrast() ? 0.16 : 0.075].CGColor;
    return surface;
}

static void inset(UIView *square) {
    CGFloat side = square.bounds.size.height;
    if (side <= kInset * 4) return;
    BOOL glass = SGRHomeGlassStyle();
    CGFloat inset = glass ? kInset : kPlainInset;
    CGFloat scale = (side - inset * 2) / side;
    CGAffineTransform shrink = CGAffineTransformMakeScale(scale, scale);
    if (!CGAffineTransformEqualToTransform(square.transform, shrink)) square.transform = shrink;
    CALayer *layer = square.layer;
    // The radius is drawn scaled with the square.
    CGFloat radius = (glass ? kCoverRadius : kPlainCoverRadius) / scale;
    if (layer.cornerRadius != radius) layer.cornerRadius = radius;
    if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
    if (!layer.masksToBounds) layer.masksToBounds = YES;

    CGAffineTransform follow = CGAffineTransformMakeTranslation(-square.bounds.size.width * (1 - scale) / 2, 0);
    BOOL after = NO;
    for (UIView *sibling in square.superview.subviews) {
        if (sibling == square) {
            after = YES;
            continue;
        }
        if (after && !CGAffineTransformEqualToTransform(sibling.transform, follow)) sibling.transform = follow;
    }
}

// Spotify marks the shortcut that is playing by colouring its name (its green, or the accent the redesign puts in its
// place); every other name is white or grey. A name with a colour of its own is that mark.
static BOOL isMarkInk(UIColor *color) {
    CGFloat h, s, b, a;
    if (![color getHue:&h saturation:&s brightness:&b alpha:&a]) return NO;
    return a > 0.5 && s > 0.35 && b > 0.35;
}

static UILabel *markedName(UIView *tile, UIView *square) {
    for (UIView *sub in tile.subviews) {
        if (sub == square) continue;
        __block UILabel *found = nil;
        SGForEachView(sub, ^(UIView *view) {
            if (found || ![view isKindOfClass:UILabel.class]) return;
            // The lighter navy is this file's own repaint of that mark, which Spotify takes back when the song moves on.
            UIColor *color = ((UILabel *)view).textColor;
            if (isMarkInk(color) || [color isEqual:SGRChosenInk()]) found = (UILabel *)view;
        });
        if (found) return found;
    }
    return nil;
}

BOOL SGRHomeTilePlaying(UIView *tile) {
    return objc_getAssociatedObject(tile, &kPlayingKey) != nil;
}

// The playing shortcut, Vesper's way: a navy edge round the tile, and its name in the lighter navy.
static void markPlaying(UIView *tile, UIView *surface, UIView *square) {
    if (!SGRHomeGlassStyle()) return;
    UILabel *name = markedName(tile, square);
    BOOL playing = name != nil;
    objc_setAssociatedObject(tile, &kPlayingKey, playing ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CALayer *layer = surface.layer;
    CGFloat width = playing ? 1.5 : 1;
    CGColorRef edge = playing ? SGRAccent().CGColor : [UIColor colorWithWhite:1 alpha:SGRIncreaseContrast() ? 0.16 : 0.075].CGColor;
    if (layer.borderWidth != width) layer.borderWidth = width;
    if (!CGColorEqualToColor(layer.borderColor, edge)) layer.borderColor = edge;
    UIColor *ink = SGRChosenInk();
    if (name && ![name.textColor isEqual:ink]) name.textColor = ink;
}

// Tiles styled so far, to look at again when the song changes: Spotify moves its mark without laying the tile out.
static NSHashTable<UIView *> *styledTiles(void) {
    static NSHashTable *tiles;
    if (!tiles) tiles = [NSHashTable weakObjectsHashTable];
    return tiles;
}

static void refresh(UIView *tile) {
    SGRTileParts *parts = partsOf(tile);
    UIImageView *cover = parts.cover;
    UIView *square = parts.square;
    if (!cover || !square || square.bounds.size.width < 20 || tile.bounds.size.width <= square.bounds.size.width) return;
    UIView *surface = surfaceIn(tile, parts.fill);
    inset(square);
    markPlaying(tile, surface, square);
    [styledTiles() addObject:tile];
}

static void watchSongs(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:SGRNowPlayingArtworkDidChangeNotification object:nil
                                                          queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            // After Spotify has moved its mark to the new song's shortcut.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                for (UIView *tile in styledTiles().allObjects) if (tile.window) refresh(tile);
            });
        }];
    });
}

void SGRHomeStyleTile(UIView *tile) {
    CFTimeInterval began = SGRHomeProbeBegin();
    watchSongs();
    UIImageView *cover = partsOf(tile).cover;
    if (!cover) return;
    __weak UIView *weakTile = tile;
    // The block is replaced on every pass, so a cover taken into another tile tells the tile it is in now.
    SGRObserveImage(cover, ^(UIImageView *view) {
        UIView *strongTile = weakTile;
        if (strongTile && [view isDescendantOfView:strongTile]) refresh(strongTile);
    });
    refresh(tile);
    SGRHomeProbeEnd(SGRHomeProbeTiles, began);
}
