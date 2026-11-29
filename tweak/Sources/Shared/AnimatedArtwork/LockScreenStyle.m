// Saved choices stay separate from a track's temporary fallback artwork.
#import "Core/SGCore.h"
#import "AnimatedArtwork.h"
#import "Shared/LockScreenArtwork/LockScreenArtwork.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"

static NSString *const kStarCanvas = @"canvas";
static NSString *const kStarLyrics = @"lyrics";
static NSString *const kLegacyStarCanvasLyrics = @"canvasLyrics";
static NSString *const kStarFill = @"fill";
static NSString *const kStarDefault = @"default";
static NSString *const kStarColorful = @"colorful";
static NSString *const kArtistLyricsWasEnabled = @"spotifyglass.lockscreen.artistLyricsWasEnabled";
static NSString *const kStarViewsMigrated = @"spotifyglass.lockscreen.starViews.migrated";
static SGLockArtwork sg_effectiveArtwork;

static NSArray<NSString *> *defaultStarViewOrder(void) {
    return @[kStarCanvas, kStarLyrics, kStarFill, kStarColorful, kStarDefault];
}

SGLockArtwork SGLockScreenArtwork(void) {
    if (@available(iOS 26.0, *)) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
            SGMigrateKey(SGKeyLockScreenMotion, SGKeyFullScreenArtwork);
            SGMigrateKey(SGKeyLegacyLockScreenArtwork, SGKeyFullScreenArtwork);
            if (![store objectForKey:SGKeyFullScreenArtwork]) {
                SGSetInt(SGKeyFullScreenArtwork, SGFlag(SGKeyLegacyLockScreenArtwork, YES)
                         ? SGLockArtworkMotion : SGLockArtworkOff);
            }
            NSInteger stored = SGInt(SGKeyFullScreenArtwork, SGLockArtworkOff);
            if (stored == SGLockArtworkLyrics) {
                SGLockScreenCanvasLyricsSetEnabled(NO);
            } else if (SGLockArtworkHasMotion((SGLockArtwork)stored) && SGLockScreenCanvasLyricsEnabled()) {
                SGSetInt(SGKeyFullScreenArtwork, SGLockArtworkLyrics);
                SGLockScreenCanvasLyricsSetEnabled(NO);
            }
            if (![store objectForKey:SGKeyMotionSources] && [store objectForKey:SGKeyLockScreenArtworkSources]) {
                NSArray<NSString *> *legacy = SGArtworkOrder();
                if (legacy.count) [store setObject:legacy forKey:SGKeyMotionSources];
            }
            sg_effectiveArtwork = (SGLockArtwork)SGInt(SGKeyFullScreenArtwork, SGLockArtworkOff);
        });
        return (SGLockArtwork)SGInt(SGKeyFullScreenArtwork, SGLockArtworkOff);
    }
    return SGLockArtworkOff;
}

SGLockArtwork SGLockScreenEffectiveArtwork(void) {
    SGLockScreenArtwork();
    return sg_effectiveArtwork;
}

void SGLockScreenSetEffectiveArtwork(SGLockArtwork artwork) {
    SGLockScreenArtwork();
    if (sg_effectiveArtwork == artwork) return;
    sg_effectiveArtwork = artwork;
    [NSNotificationCenter.defaultCenter postNotificationName:SGNotificationLockScreenEffectiveArtworkChanged object:nil];
}

NSArray<NSString *> *SGLockScreenStarViewOrder(void) {
    id stored = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyLockScreenStarViews];
    if (![stored isKindOfClass:NSArray.class]) return defaultStarViewOrder();
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    for (id key in (NSArray *)stored) {
        NSString *normalized = [key isEqual:kLegacyStarCanvasLyrics] ? kStarLyrics : key;
        if (([normalized isEqual:kStarCanvas] || [normalized isEqual:kStarLyrics] || [normalized isEqual:kStarFill]
             || [normalized isEqual:kStarDefault] || [normalized isEqual:kStarColorful])
            && ![order containsObject:normalized]) {
            [order addObject:normalized];
        }
    }
    if (!SGFlag(kStarViewsMigrated, NO)) {
        if (order.count) {
            for (NSString *key in @[kStarColorful, kStarDefault]) {
                if (![order containsObject:key]) [order addObject:key];
            }
        }
        [NSUserDefaults.standardUserDefaults setObject:order forKey:SGKeyLockScreenStarViews];
        SGSetEnabled(kStarViewsMigrated, YES);
    }
    return order.count ? order : defaultStarViewOrder();
}

BOOL SGLockScreenLyricsViewEnabled(void) {
    return SGEnabled(SGKeyLockScreenLyricsView);
}

NSArray<NSString *> *SGLockScreenAvailableStarViews(void) {
    NSArray<NSString *> *order = SGLockScreenStarViewOrder();
    if (SGLockScreenLyricsViewEnabled()) return order;
    NSMutableArray<NSString *> *available = [order mutableCopy];
    [available removeObject:kStarLyrics];
    return available.count ? available : @[kStarDefault];
}

NSString *SGLockScreenCurrentStarView(void) {
    SGLockArtwork artwork = SGLockScreenArtwork();
    if (artwork == SGLockArtworkOff) return kStarDefault;
    if (artwork == SGLockArtworkEverySong) return kStarColorful;
    if (artwork == SGLockArtworkFill) return kStarFill;
    if (artwork == SGLockArtworkLyrics || SGLockScreenCanvasLyricsEnabled()) return kStarLyrics;
    return artwork == SGLockArtworkMotion ? kStarCanvas : nil;
}

NSString *SGLockScreenStarViewName(NSString *view) {
    if ([view isEqualToString:kStarCanvas]) return @"Canvas";
    if ([view isEqualToString:kStarLyrics]) return @"Lyrics";
    if ([view isEqualToString:kStarFill]) return @"Fill";
    if ([view isEqualToString:kStarColorful]) return @"Colourful";
    return @"Default";
}

void SGLockScreenStarSelectView(NSString *view) {
    if ([view isEqualToString:kStarLyrics] && !SGLockScreenLyricsViewEnabled())
        view = SGLockScreenAvailableStarViews().firstObject;
    SGLockArtwork artwork;
    if ([view isEqualToString:kStarDefault]) {
        artwork = SGLockArtworkOff;
    } else if ([view isEqualToString:kStarColorful]) {
        artwork = SGLockArtworkEverySong;
    } else if ([view isEqualToString:kStarFill]) {
        artwork = SGLockArtworkFill;
    } else if ([view isEqualToString:kStarLyrics]) {
        artwork = SGLockArtworkLyrics;
    } else if ([view isEqualToString:kStarCanvas]) {
        artwork = SGLockArtworkMotion;
    } else return;
    if (SGLockScreenArtwork() != artwork) SGSetInt(SGKeyFullScreenArtwork, artwork);
    SGLockScreenCanvasLyricsSetEnabled(NO);
    SGLockScreenSetEffectiveArtwork(SGLockScreenArtwork());
}

void SGLockScreenStarEnsureView(void) {
    NSArray<NSString *> *order = SGLockScreenAvailableStarViews();
    if (!order.count) return;
    NSString *current = SGLockScreenCurrentStarView();
    NSString *selected = SGHidden(SGKeyLockScreenStar) && current && [order containsObject:current]
        ? current : order.firstObject;
    if (![selected isEqualToString:current]) SGLockScreenStarSelectView(selected);
}

// The art view the star goes back to: the first enabled view that is not the lyrics.
static NSString *artView(NSArray<NSString *> *order) {
    for (NSString *view in order) {
        if (![view isEqualToString:kStarLyrics]) return view;
    }
    return kStarDefault;
}

// Personal build: the star is a plain two-way switch, lyrics <-> art, whatever the order holds. Cycling every
// configured view, with a track's missing Canvas moving the effective view on by itself, made one tap land somewhere
// different each time. A second tap within half a second (the lock screen sometimes delivers one twice) is ignored.
void SGLockScreenStarAdvanceView(void) {
    static CFAbsoluteTime lastTap;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - lastTap < 0.5) return;
    lastTap = now;
    NSArray<NSString *> *order = SGLockScreenAvailableStarViews();
    if (!order.count) return;
    BOOL onLyrics = [SGLockScreenCurrentStarView() isEqualToString:kStarLyrics];
    NSString *next = onLyrics || ![order containsObject:kStarLyrics] ? artView(order) : kStarLyrics;
    SGLockScreenStarSelectView(next);
    SGLog(@"lock star: switched to %@", next);
}

// A track without a Canvas falls back to the first other art view, never to the lyrics: the lyrics come only from
// the user's own choice, so a song change cannot flip the lock screen into them (or out of the art) by itself.
SGLockArtwork SGLockScreenSkipUnavailableMotion(void) {
    for (NSString *next in SGLockScreenAvailableStarViews()) {
        if ([next isEqualToString:kStarCanvas] || [next isEqualToString:kStarLyrics]) continue;
        SGLockArtwork artwork = [next isEqualToString:kStarFill] ? SGLockArtworkFill
            : [next isEqualToString:kStarColorful] ? SGLockArtworkEverySong : SGLockArtworkOff;
        SGLockScreenSetEffectiveArtwork(artwork);
        SGLog(@"lock motion: no animated source; using %@ for this track", SGLockScreenStarViewName(next));
        return artwork;
    }
    SGLockScreenSetEffectiveArtwork(SGLockArtworkOff);
    SGLog(@"lock motion: no animated source or other enabled view; using iOS default artwork for this track");
    return SGLockArtworkOff;
}

// A read only: it used to switch the artist-row lyrics off as a side effect, and as it is read from the star, the
// player observer and every defaults change, each read could write a default and set the next round off.
// The exclusivity is applied where the view is chosen (SGLockScreenCanvasLyricsSetEnabled).
BOOL SGLockScreenCanvasLyricsEnabled(void) {
    return SGLockScreenLyricsViewEnabled() && SGHidden(SGKeyLockScreenCanvasLyrics);
}

CGFloat SGLockScreenCoverArtworkScale(void) {
    return (CGFloat)SGInt(SGKeyLockScreenCoverArtworkScale, 50) / 100.0;
}

void SGLockScreenCanvasLyricsSetEnabled(BOOL enabled) {
    if (SGHidden(SGKeyLockScreenCanvasLyrics) != enabled) SGSetEnabled(SGKeyLockScreenCanvasLyrics, enabled);
    SGLockScreenLyricsExclusivityChanged(SGEnabled(SGKeyLockScreenExclusiveLyrics));
}

void SGLockScreenLyricsExclusivityChanged(BOOL enabled) {
    SGLockArtwork artwork = (SGLockArtwork)SGInt(SGKeyFullScreenArtwork, SGLockArtworkOff);
    BOOL lockLyrics = SGLockScreenLyricsViewEnabled() && (artwork == SGLockArtworkLyrics
        || (SGHidden(SGKeyLockScreenCanvasLyrics) && SGLockArtworkHasMotion(artwork)));
    if (enabled && lockLyrics && SGFlag(SGKeyLockScreenLyrics, NO)) {
        SGSetEnabled(kArtistLyricsWasEnabled, YES);
        SGSetEnabled(SGKeyLockScreenLyrics, NO);
    } else if ((!enabled || !lockLyrics) && SGFlag(kArtistLyricsWasEnabled, NO)) {
        SGSetEnabled(SGKeyLockScreenLyrics, YES);
        SGSetEnabled(kArtistLyricsWasEnabled, NO);
    }
}

void SGLockScreenArtistLyricsChanged(BOOL enabled) {
    if (enabled && SGEnabled(SGKeyLockScreenExclusiveLyrics)) {
        for (NSString *view in SGLockScreenAvailableStarViews()) {
            if (![view isEqualToString:kStarLyrics]) {
                SGLockScreenStarSelectView(view);
                return;
            }
        }
        SGLockScreenLyricsExclusivityChanged(YES);
    } else if (!enabled) {
        SGSetEnabled(kArtistLyricsWasEnabled, NO);
    }
}
