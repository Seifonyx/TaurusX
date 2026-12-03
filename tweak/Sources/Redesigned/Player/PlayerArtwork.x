// Player redesign: the cover sits on the field with continuous corners and a soft shadow, and shrinks
// back while playback is paused, the way the Music app's does; the lyric preview under it is the
// page's own view at the size of Spotify's room, so the line sweeps word by word.
//
// Tree (trees/clean/player/01.txt:36-43): CoverArtCellImpl > ... > CoverArtTiltView 354x354 > an
// ElementView the same size > ImageViewProxy > Encore.ImageView (clips) > UIImageView, with
// Lyrics_NPVContainerKit.LyricsContainerView under the tilt view. The ElementView is what gets the
// corners and the scale: the tilt view's own transform is left to the tilt Spotify gives it when the
// cover is inspected. The image clips, so the shadow is a plate of the Kit's behind it.
//
// A paused cover keeps its shrink while the player opens and closes: the morph flies the bar's cover to
// the frame the cover is drawn at, transform included (SGRPlayerCoverFrameIn), so it lands at the size it
// stays at. Holding it at full size through the transition made it land large and spring down after, or
// grow before a close.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "Shared/Gestures/Gestures.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/SGRLocalCanvasStore.h"
#import "PlayerLocalCanvas.h"
#import "Player.h"
#import "PlayerCoverPick.h"
#import "Shared/Images/SGImageSize.h"
#import <objc/runtime.h>
#import <objc/message.h>

static const CGFloat kPausedScale = 0.84;
// The bar's 40pt cover lives in a tilt view of its own; the player's is 354. The preview's room under
// the cover is the player's too; a smaller one is another preview, not ours.
static const CGFloat kCoverMinWidth = 200;

static char kPlateKey, kCustomCoverOfficialImageKey, kLocalCanvasKey;
static NSHashTable<UIView *> *sg_tilts;
// The cover of each tilt view once found. A frame Spotify sets on a scaled view becomes its scaled
// size, leaving bounds that no longer match the tilt view's, so the cover is not looked for by size again.
static NSMapTable<UIView *, UIView *> *sg_covers;

static void enforceCustomCoverInTilt(UIView *tilt);
static void enforceEveryTilt(void);
// The cover of the mod's each cover cell shows (on its tilt view), for the picture hooks below.
static char kShownCoverKey;

static CGFloat currentScale(void) {
    SPTPlayerState *state = SGPlayerState();
    if (!state.isPaused) return 1;
    return SGRReduceMotion() ? 1 : kPausedScale;
}

// The child of the tilt view the size of the cover.
static UIView *coverIn(UIView *tilt) {
    UIView *cover = [sg_covers objectForKey:tilt];
    if (cover.superview == tilt) return cover;
    for (UIView *sub in tilt.subviews) {
        if (![sub isKindOfClass:SGRShadowPlate.class] && CGSizeEqualToSize(sub.bounds.size, tilt.bounds.size)) {
            [sg_covers setObject:sub forKey:tilt];
            return sub;
        }
    }
    return nil;
}

static BOOL inCoverCell(UIView *tilt) {
    static Class cell;
    if (!cell) cell = NSClassFromString(@"_TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl");
    for (UIView *v = tilt.superview; v; v = v.superview) {
        if ([v isKindOfClass:cell]) return YES;
    }
    return NO;
}

static void scaleCover(UIView *tilt, CGFloat scale) {
    UIView *cover = coverIn(tilt);
    if (!cover) return;
    SGRShadowPlate *plate = SGRShadowPlateIn(tilt, &kPlateKey);
    CGAffineTransform transform = CGAffineTransformMakeScale(scale, scale);
    cover.transform = transform;
    plate.transform = transform;
}

#pragma mark - a local song's own Canvas

// From the Taurus 2 fork (gitlab.com/useriscoolb/taurus-3): a video picked in the player's menu (Local Canvas) plays over
// a local song's cover. Only on the cover of the song playing: the fork put the playing song's video on every cover of
// the swipe list, the one before and after too.
static SPTPlayerTrack *songOfTilt(UIView *tilt);

static NSURL *localCanvasURLFor(SPTPlayerTrack *track) {
    NSString *key = SGRLocalCanvasKeyFor(track);
    return key.length ? [SGRLocalCanvasStore.sharedStore videoURLForTrackKey:key] : nil;
}

static void syncLocalCanvas(UIView *tilt, UIView *cover) {
    if (!tilt || !cover) return;
    SPTPlayerTrack *playing = SGPlayerState().track, *song = songOfTilt(tilt);
    BOOL current = song && [SGURIString(song.URI) isEqualToString:SGURIString(playing.URI)];
    NSURL *video = current ? localCanvasURLFor(playing) : nil;
    SGRLocalCanvasPlayerController *controller = objc_getAssociatedObject(cover, &kLocalCanvasKey);
    if (!controller && !video) return;
    if (!controller) {
        controller = [[SGRLocalCanvasPlayerController alloc] initWithContainerView:cover];
        objc_setAssociatedObject(cover, &kLocalCanvasKey, controller, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [controller layoutInContainerBounds:cover.bounds cornerRadius:SGRRadiusArtwork];
    [controller updateWithVideoURL:video active:video != nil];
    if (video && SGPlayerState().isPaused) [controller pause];
}

static void syncEveryLocalCanvas(void) {
    for (UIView *tilt in sg_tilts.allObjects) syncLocalCanvas(tilt, coverIn(tilt));
}

#pragma mark - where the cover is

// The tilt view of the cover on screen: the queue is a cover per cell and the cells out of view are
// kept hidden (player/02.txt:521), so the one showing is the one in a window with nothing hidden over it.
static UIView *showingTilt(void) {
    for (UIView *tilt in sg_tilts) {
        if (!tilt.window) continue;
        BOOL hidden = NO;
        for (UIView *v = tilt; v && !hidden; v = v.superview) hidden = v.hidden;
        if (!hidden) return tilt;
    }
    return nil;
}

UIView *SGRPlayerCoverList(void) {
    for (UIView *v = showingTilt(); v; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class]) return v;
    }
    return nil;
}

CGRect SGRPlayerCoverFrameIn(UIView *host) {
    UIView *tilt = showingTilt();
    UIView *cover = coverIn(tilt);
    // The cover's own transform is the paused shrink, which is what the eye sees it at.
    return cover && host ? [host convertRect:cover.bounds fromView:cover] : CGRectNull;
}

CGFloat SGRPlayerCoverScale(void) {
    return currentScale();
}

CGRect SGRPlayerArtworkAreaIn(UIView *host) {
    UIView *tilt = showingTilt();
    if (!tilt || !host) return CGRectNull;
    // The band is the first view over the cover as wide as the player: the cover sits inset inside it
    // (01.txt:33-36, CoverArtCellImpl > UIView {0, 110, 402, 466.67} > UIView {24, 8, ...} > the tilt view).
    for (UIView *v = tilt.superview; v; v = v.superview) {
        if (v == host) break;
        if (v.bounds.size.width >= host.bounds.size.width - 1) return [host convertRect:v.bounds fromView:v];
    }
    return CGRectNull;
}

// The cover hidden for a stand-in, so the same one comes back if the list moved on meanwhile.
static __weak UIView *sg_hiddenCover, *sg_hiddenPlate;

void SGRPlayerSetCoverHidden(BOOL hidden) {
    sg_hiddenCover.alpha = SGRReduceMotion() && SGPlayerState().isPaused ? 0.75 : 1;
    sg_hiddenPlate.alpha = 1;
    sg_hiddenCover = sg_hiddenPlate = nil;
    if (!hidden) return;
    UIView *tilt = showingTilt();
    UIView *cover = coverIn(tilt);
    if (!cover) return;
    UIView *plate = SGRShadowPlateIn(tilt, &kPlateKey);
    cover.alpha = 0;
    plate.alpha = 0;
    sg_hiddenCover = cover;
    sg_hiddenPlate = plate;
}

#pragma mark - the paused shrink

static void scaleEveryCover(BOOL animated) {
    CGFloat scale = currentScale();
    NSArray<UIView *> *tilts = sg_tilts.allObjects;
    void (^apply)(void) = ^{
        for (UIView *tilt in tilts) {
            scaleCover(tilt, scale);
            UIView *cover = coverIn(tilt);
            if (cover != sg_hiddenCover) cover.alpha = SGRReduceMotion() && SGPlayerState().isPaused ? 0.75 : 1;
        }
    };
    if (animated) SGRAnimate(SGRReduceMotion() ? SGRMotionRespond : SGRMotionLayout, apply, nil);
    else apply();
}

#pragma mark - hold to play faster

// Holding either side of the cover plays at kHoldSpeed until the finger lifts, and the speed set before
// comes back. The middle third is left alone, and a hold that starts to move is a swipe to the next track.
// It is a speed like the menu's, so with Pitch follows speed on (until switched off) it also plays an
// octave higher, the way a record does. The native look's copy is in Native/Player/PlayerGestures.x.
static char kHoldKey, kBadgeGlassKey;

@interface SGRCoverHold : UILongPressGestureRecognizer
@end

@implementation SGRCoverHold {
    double _before;
    UIView *_badge;
    UILabel *_badgeLabel;
    BOOL _badgeShown;
}

- (void)sgr_held {
    UIView *cover = self.view;
    if (self.state == UIGestureRecognizerStateBegan) {
        CGFloat x = [self locationInView:cover].x, third = cover.bounds.size.width / 3;
        if (!SGGestureHoldOn() || (x > third && x < 2 * third) || !SGPlayerSpeedAllowed()) {
            self.enabled = NO;
            self.enabled = YES;   // cancels this hold
            return;
        }
        double speed = SGGestureHoldSpeed();
        _before = SGPlayerSpeed();
        SGSetPlayerSpeed(speed);
        SGPlayFeedback(SGFeedbackGrab);
        [self showBadge:YES on:cover];
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, [NSString stringWithFormat:@"Playing at %g times speed", speed]);
    } else if (self.state == UIGestureRecognizerStateEnded || self.state == UIGestureRecognizerStateCancelled
               || self.state == UIGestureRecognizerStateFailed) {
        if (_before > 0) SGSetPlayerSpeed(_before);
        _before = 0;
        [self showBadge:NO on:cover];
    }
}

// "2×" and a forward glyph on the Kit's glass capsule at the top of the cover while it is held. What fades
// is the glass's effect (SGShapeGlass), never an alpha over it; the capsule grows in from 0.9 with the Kit's
// press spring and goes with its exit, quicker than it came: the finger is already off the cover.
- (void)showBadge:(BOOL)shown on:(UIView *)cover {
    if (shown && !_badge) {
        _badgeLabel = [UILabel new];
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badge = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 92, 34)];
        _badge.userInteractionEnabled = NO;
        _badgeLabel.frame = _badge.bounds;
        _badgeLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_badge addSubview:_badgeLabel];
    }
    if (shown && _badgeLabel) {
        UIFont *font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        NSTextAttachment *arrows = [NSTextAttachment textAttachmentWithImage:[[UIImage systemImageNamed:@"forward.fill"
            withConfiguration:[UIImageSymbolConfiguration configurationWithFont:font]] imageWithTintColor:UIColor.whiteColor
            renderingMode:UIImageRenderingModeAlwaysOriginal]];
        NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:[NSString stringWithFormat:@"%g×  ", SGGestureHoldSpeed()]
            attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: UIColor.whiteColor}];
        [text appendAttributedString:[NSAttributedString attributedStringWithAttachment:arrows]];
        _badgeLabel.attributedText = text;
    }
    if (!_badge) return;
    _badgeShown = shown;
    UIView *badge = _badge, *label = _badgeLabel;
    // Made again by the Kit if Reduce Transparency changed: then it is a solid fill, which fades by alpha.
    UIView *shape = SGRGlassCapsuleInside(badge, &kBadgeGlassKey, badge.bounds.size, NO);
    void (^state)(BOOL) = ^(BOOL on) {
        SGRShowGlass(shape, on);
        label.alpha = on ? 1 : 0;
    };
    if (shown) {
        if (badge.superview != cover) {
            badge.center = CGPointMake(CGRectGetMidX(cover.bounds), 30);
            state(NO);
            badge.transform = SGRReduceMotion() ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.9, 0.9);
            [cover addSubview:badge];
        }
        // A fade alone under Reduce Motion, where the Kit's spring would be no animation at all.
        SGRAnimate(SGRReduceMotion() ? SGRMotionFade : SGRMotionPress, ^{
            state(YES);
            badge.transform = CGAffineTransformIdentity;
        }, nil);
    } else {
        SGRAnimate(SGRMotionExit, ^{ state(NO); }, ^(BOOL finished) {
            if (finished && !self->_badgeShown) [badge removeFromSuperview];
        });
    }
}

@end

static void watchHold(UIView *tilt) {
    if (objc_getAssociatedObject(tilt, &kHoldKey)) return;
    SGRCoverHold *hold = [[SGRCoverHold alloc] initWithTarget:nil action:nil];
    [hold addTarget:hold action:@selector(sgr_held)];
    hold.minimumPressDuration = 0.35;
    [tilt addGestureRecognizer:hold];
    objc_setAssociatedObject(tilt, &kHoldKey, hold, OBJC_ASSOCIATION_ASSIGN);
}

%hook _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView
- (void)layoutSubviews {
    UIView *tilt = (UIView *)self;
    BOOL player = inCoverCell(tilt);
    %orig;
    if (tilt.bounds.size.width < kCoverMinWidth || !player) return;
    UIView *cover = coverIn(tilt);
    if (!cover) return;
    [sg_tilts addObject:tilt];
    enforceCustomCoverInTilt(tilt);
    watchHold(tilt);
    SGRPlayerMotionCoverLaidOut();
    // The cover fills the tilt view (01.txt:37); bounds and center, unlike a frame, hold under the scale.
    CGRect bounds = tilt.bounds;
    CGPoint middle = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    if (!CGSizeEqualToSize(cover.bounds.size, bounds.size)) cover.bounds = (CGRect){cover.bounds.origin, bounds.size};
    if (!CGPointEqualToPoint(cover.center, middle)) cover.center = middle;
    // Its image is placed again for the new size (the ImageViewProxy hook below makes it fill the cover).
    for (UIView *image in cover.subviews) {
        if (!CGRectEqualToRect(image.frame, cover.bounds)) image.bounds = image.bounds, image.center = image.center;
    }

    cover.layer.cornerRadius = SGRRadiusArtwork;
    cover.layer.cornerCurve = kCACornerCurveContinuous;
    cover.clipsToBounds = YES;
    SGRShadowPlate *plate = SGRShadowPlateIn(tilt, &kPlateKey);
    plate.bounds = cover.bounds;
    plate.center = cover.center;
    // The same value an animation in flight is heading to, so a layout pass never cuts one short.
    scaleCover(tilt, currentScale());
    syncLocalCanvas(tilt, cover);

    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"redesign player: cover %@ rounded %.0f with a shadow plate, scale %.2f", NSStringFromClass(cover.class), SGRRadiusArtwork, currentScale()); });
}
%end

// The lyric preview under the cover (Lyrics_NPVContainerKit.LyricsContainerView, 01.txt:35): Spotify's
// one line is replaced with ours, the page's own view (Redesigned/Lyrics/SGRKaraokeView.h) at the size
// of the room, so the line sweeps word by word under the artwork as it does on the full screen. The
// view dims the rest of its host while it has lines, which is Spotify's own line; a song it cannot
// time, or one with no lyrics at all, leaves it hidden and Spotify's line is back. A tap on the
// preview still goes to Spotify, whose view remains the one under ours to receive it.
static const void *kPreviewKey;

%hook _TtC22Lyrics_NPVContainerKit19LyricsContainerView
- (void)layoutSubviews {
    %orig;
    UIView *host = (UIView *)self;
    if (!SGFlag(SGRKeyPlayerLyricLine, NO)) {
        SGRPlayerVanish(host);
        return;
    }
    CGRect bounds = host.bounds;
    if (bounds.size.width < kCoverMinWidth || bounds.size.height <= 0) return;
    SGRKaraokeView *preview = objc_getAssociatedObject(host, &kPreviewKey);
    if (!preview) {
        preview = [[SGRKaraokeView alloc] initWithFrame:bounds];
        preview.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [host addSubview:preview];
        objc_setAssociatedObject(host, &kPreviewKey, preview, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        static dispatch_once_t once;
        dispatch_once(&once, ^{ SGLog(@"redesign player: lyric preview at %.0fx%.0f taken by the mod", bounds.size.width, bounds.size.height); });
    }
    preview.frame = bounds;
    // One line reads at about half the room's height; a room that grows or shrinks takes the font with it.
    [preview useCompactFontSize:MAX(13, MIN(22, bounds.size.height * 0.5))];
    [preview syncSiblings];   // a line Spotify puts in after ours was built is dimmed too
}
%end

// The cover's image (ImageViewProxy > Encore.ImageView) keeps the size Spotify gave it for a cell with the preview,
// 317 in a 345 box on a track with lyrics, at the box's top left: the image sat off center with a blank band right
// and under it (issue #21). In the player's cover it fills the box the cover now is, whatever size it is given.
// Auto Layout places it through its bounds and center, a frame set by hand through its frame.
static UIView *coverOfImage(UIView *image) {
    UIView *box = image.superview;
    return box && coverIn(box.superview) == box ? box : nil;
}

// A track's cover of the mod's (Edit info), read from disk once per cover file and kept: asked on every layout of every
// cover cell. An edit keeps its file name for a new cover, so the edits' notification forgets them.
static UIImage *customCoverOf(SPTPlayerTrack *track) {
    NSString *uri = SGURIString(track.URI);
    if (!uri.length) return nil;
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] && [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
    NSString *albumURI = [metadata[@"album_uri"] isKindOfClass:NSString.class] ? metadata[@"album_uri"] : nil;
    NSString *path = SGTrackArtworkCoverPath(SGTrackEditFor(uri, albumURI));
    if (!path.length) return nil;
    static NSCache<NSString *, UIImage *> *kept;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        kept = [NSCache new];
        kept.countLimit = 16;
        [NSNotificationCenter.defaultCenter addObserverForName:SGLocalFileEditsDidChangeNotification object:nil
                                                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            [kept removeAllObjects];
        }];
    });
    UIImage *image = [kept objectForKey:path];
    if (!image) {
        image = SGMarkedCover(SGImageFromFile(path, UIScreen.mainScreen.bounds.size.width));
        if (image) [kept setObject:image forKey:path];
    }
    return image;
}

static Class coverCellClass(void) {
    static Class cell;
    if (!cell) cell = NSClassFromString(@"_TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl");
    return cell;
}

// The order of the player state's played songs (`reverse`): 1 nearest first, -1 oldest first, 0 not seen yet. Learnt
// from a step on by one song: the song just left is first or last in it. Until then the songs before are not used (a
// wrong order would put the wrong covers on the cells before). The mod read a `past` the state does not have, so it
// had no songs before this one at all ("song 1 of 3 in the queue", 1 December).
static NSInteger sg_reverseOrder;
// Kept once learnt: it is Spotify's, not the queue's (learnt on the phone, 1 December: oldest first). Unkept, every
// launch went without the songs before until the first step on.
static NSString *const kPlayedOrderKey = @"spotifyglass.redesign.player.playedOrder";

static void loadPlayedOrder(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSInteger kept = [NSUserDefaults.standardUserDefaults integerForKey:kPlayedOrderKey];
        if (kept == 1 || kept == -1) sg_reverseOrder = kept;
    });
}

static NSArray *playedOf(SPTPlayerState *state) {
    id played = [state respondsToSelector:@selector(reverse)] ? state.reverse : nil;
    return [played isKindOfClass:NSArray.class] ? played : nil;
}

static NSString *titlesOf(NSArray *tracks, NSUInteger count) {
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (id track in tracks) {
        if (titles.count >= count) break;
        [titles addObject:[track respondsToSelector:@selector(trackTitle)] ? ([(SPTPlayerTrack *)track trackTitle] ?: @"?") : NSStringFromClass([track class])];
    }
    return [titles componentsJoinedByString:@", "];
}

// The queue as the player has it: the songs before (once their order is known), this one, the ones after; `current` is
// this one's index.
static NSArray<SPTPlayerTrack *> *queueOf(SPTPlayerState *state, NSInteger *current) {
    NSMutableArray<SPTPlayerTrack *> *queue = [NSMutableArray array];
    loadPlayedOrder();
    NSArray *played = playedOf(state);
    if (!sg_reverseOrder && played.count > 1) played = nil;
    Class trackClass = NSClassFromString(@"SPTPlayerTrack");
    NSArray *before = sg_reverseOrder == 1 ? played.reverseObjectEnumerator.allObjects : played;
    for (id track in before)
        if (!trackClass || [track isKindOfClass:trackClass]) [queue addObject:track];
    if (current) *current = state.track ? (NSInteger)queue.count : NSNotFound;
    if (state.track) [queue addObject:state.track];
    id future = [state respondsToSelector:@selector(future)] ? state.future : nil;
    if ([future isKindOfClass:NSArray.class]) [queue addObjectsFromArray:future];
    return queue;
}

// Which song each cover cell shows, by the cell's item (Spotify numbers them from 5000 up and down). Made when the list
// comes to rest (the anchor, PlayerCoverPick.h): the cell at rest is the playing song, the cells after it the queue's
// next songs, and the cells before it keep the songs they had when the list last rested on them. The player's state
// lists no songs before this one ("song 1 of 3 in the queue"), so without that a swipe back found no song for the
// cell coming in, and its cover came only once the swipe ended (1 December). Between rests the map is left as it is:
// it is right through a swipe and through Spotify's own scroll for the skip button, while the playing song and the
// cell at rest disagree for a moment.
// The queue the cover list was last loaded with, and whether its numbering proved wrong (songOfTilt, below).
static NSArray<SPTPlayerTrack *> *sg_listQueue;
static BOOL sg_listNumberingWrong;
static const NSInteger kFirstCell = 5000;
static NSMutableDictionary<NSNumber *, SPTPlayerTrack *> *sg_cellSongs;
static NSInteger sg_anchorItem = NSNotFound, sg_candidateItem = NSNotFound;
static NSString *sg_anchorURI, *sg_candidateURI;
static CFTimeInterval sg_candidateSince;
// When the playing song last changed. The half-second wait for a new anchor is only for the moment around a change,
// when the list at rest and the playing song disagree; long after one (the player opened on a song that began while
// it was closed), the list at rest is believed at once. Waited for then, the cell showed the last song's cover for a
// third of a second (the phone's frame log, 1 December: Deep End's cell with Death Metal's cover for 342 ms).
static CFTimeInterval sg_songChangedAt;
// No limit: a cell and a song each, cheap to keep; another queue clears them (SGRCoverCellSongs). Kept to 8 cells, a
// swipe back after skipping 9 or more songs on found no song for the cells coming in.
static const NSInteger kCellsKept = NSIntegerMax;

static void mapCells(NSInteger item, NSArray<SPTPlayerTrack *> *queue, NSInteger current) {
    sg_cellSongs = [SGRCoverCellSongs(sg_cellSongs, item, queue, current, kCellsKept, ^NSString *(id song) {
        return SGURIString(((SPTPlayerTrack *)song).URI) ?: @"";
    }) mutableCopy];
}

static BOOL mapHasSong(NSString *uri) {
    for (SPTPlayerTrack *song in sg_cellSongs.allValues)
        if ([SGURIString(song.URI) isEqualToString:uri]) return YES;
    return NO;
}

// The list at rest with the playing song: a new pair is taken at once when there is no map yet or its song is not in
// the map (another queue, or the first look); a pair whose song the map has (the moment at a change when the list and
// the song disagree) only once it has held for half a second.
// What the cover list's data source and cells hold, to tell each cell's song from Spotify itself rather than by counting
// (1 December: the counting put a cover on the wrong cell for a moment at each change of song). Logged at the first
// rests only: the data source's class, whether it answers itemIdentifierForIndexPath:, each visible cell's item and its
// description, and the cell's and the data source's instance variables.
static NSString *ivarsOf(id object, NSUInteger max) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (Class c = object_getClass(object); c && c != NSObject.class && c != UIView.class && c != UIResponder.class
         && names.count < max; c = class_getSuperclass(c)) {
        unsigned int count = 0;
        Ivar *ivars = class_copyIvarList(c, &count);
        for (unsigned int i = 0; i < count && names.count < max; i++) {
            const char *name = ivar_getName(ivars[i]), *type = ivar_getTypeEncoding(ivars[i]);
            [names addObject:[NSString stringWithFormat:@"%s:%s", name ?: "?", type ?: "?"]];
        }
        free(ivars);
    }
    return [names componentsJoinedByString:@" "];
}

static void probeCoverList(UIView *tilt) {
    static NSUInteger probes;
    if (probes >= 3) return;
    UIView *cell = nil;
    UICollectionView *list = nil;
    for (UIView *v = tilt; v; v = v.superview) {
        if (!cell && [v isKindOfClass:coverCellClass()]) cell = v;
        if (cell && [v isKindOfClass:UICollectionView.class]) { list = (UICollectionView *)v; break; }
    }
    if (!list) return;
    probes++;
    id source = list.dataSource;
    SEL itemSel = NSSelectorFromString(@"itemIdentifierForIndexPath:");
    BOOL answers = [source respondsToSelector:itemSel];
    SGLog(@"redesign player: probe cover list %@, data source %@, answers itemIdentifierForIndexPath: %d, %ld item(s)",
          NSStringFromClass(list.class), source ? NSStringFromClass([source class]) : @"none", answers,
          (long)[list numberOfItemsInSection:0]);
    if (probes == 1) {
        SGLog(@"redesign player: probe cover cell ivars: %@", ivarsOf(cell, 30));
        if (source) SGLog(@"redesign player: probe data source ivars: %@", ivarsOf(source, 30));
    }
    for (UICollectionViewCell *visible in list.visibleCells) {
        NSIndexPath *path = [list indexPathForCell:visible];
        NSString *item = @"-";
        if (answers && path) {
            id identifier = ((id (*)(id, SEL, NSIndexPath *))objc_msgSend)(source, itemSel, path);
            NSString *text = [identifier description] ?: @"nil";
            item = [NSString stringWithFormat:@"%@: %@", identifier ? NSStringFromClass([identifier class]) : @"nil",
                    text.length > 300 ? [text substringToIndex:300] : text];
        }
        SGLog(@"redesign player: probe cell %ld%@: %@", (long)path.item, visible.hidden ? @" (hidden)" : @"", item);
    }
}

static void updateAnchor(NSArray<SPTPlayerTrack *> *queue, NSInteger current) {
    NSString *uri = current != NSNotFound ? SGURIString(queue[current].URI) : nil;
    BOOL moving = NO;
    UIView *picked = SGRPickCoverTilt(sg_tilts.allObjects, coverCellClass(), &moving);
    NSInteger item = picked && !moving ? SGRCoverTiltItem(picked, coverCellClass()) : NSNotFound;
    if (item != NSNotFound) probeCoverList(picked);
    if (item == NSNotFound || !uri.length) {
        sg_candidateURI = nil;
        return;
    }
    if (sg_listQueue && !sg_listNumberingWrong) {
        NSInteger index = item - kFirstCell;
        BOOL agrees = index >= 0 && index < (NSInteger)sg_listQueue.count && [SGURIString(sg_listQueue[index].URI) isEqualToString:uri];
        // A rest between a change of song and the list's next load can disagree for a moment: only a pair that held
        // half a second (as for the anchor) counts against the numbering.
        static NSInteger wrongItem = NSNotFound;
        static NSString *wrongURI;
        static CFTimeInterval wrongSince;
        if (agrees) {
            wrongItem = NSNotFound;
        } else if (item != wrongItem || ![uri isEqualToString:wrongURI]) {
            wrongItem = item;
            wrongURI = [uri copy];
            wrongSince = CACurrentMediaTime();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ enforceEveryTilt(); });
        } else if (CACurrentMediaTime() - wrongSince >= 0.5) {
            sg_listNumberingWrong = YES;
            SGLog(@"redesign player: the cover list's numbering is not the queue's (at rest on cell %ld with '%@'); the cells' songs "
                  @"are counted from the rests instead", (long)item, queue[current].trackTitle ?: @"");
        }
    }
    if (item == sg_anchorItem && [uri isEqualToString:sg_anchorURI]) {
        // The same rest: the songs after it again, in case the queue changed.
        sg_candidateURI = nil;
        mapCells(item, queue, current);
        return;
    }
    if (sg_anchorURI && mapHasSong(uri) && CACurrentMediaTime() - sg_songChangedAt < 0.8) {
        CFTimeInterval now = CACurrentMediaTime();
        if (item != sg_candidateItem || ![uri isEqualToString:sg_candidateURI]) {
            sg_candidateItem = item;
            sg_candidateURI = [uri copy];
            sg_candidateSince = now;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ enforceEveryTilt(); });
            return;
        }
        if (now - sg_candidateSince < 0.5) return;
    }
    sg_anchorItem = item;
    sg_anchorURI = [uri copy];
    sg_candidateURI = nil;
    mapCells(item, queue, current);
    NSMutableArray<NSString *> *cells = [NSMutableArray array];
    for (NSNumber *cell in [sg_cellSongs.allKeys sortedArrayUsingSelector:@selector(compare:)])
        [cells addObject:[NSString stringWithFormat:@"%@ '%@'", cell, sg_cellSongs[cell].trackTitle ?: @""]];
    SGLog(@"redesign player: at rest on cell %ld, '%@'; cells %@", (long)item, queue[current].trackTitle ?: @"",
          [cells componentsJoinedByString:@", "]);
}

// The song a cover cell shows; nil when it cannot be told.
// The list's own numbering (the phone's log, 1 December): cell 5000 is the oldest played song, so a cell's song is its
// item less 5000 in the queue (played oldest first, this one, the ones to come) as the list was last loaded with. Spotify
// loads it again at each change of song, and until then its cells still show the songs before the change; read from
// the new queue at once, Dark Knight Dummo's cell showed Death Metal's cover for half a second after a swipe back, as
// the map counted from the last rest did. The queue is taken when Spotify loads the list (the hooks below), and is
// trusted while each rest agrees with it (the cell at rest is the playing song's place); the map is used otherwise.

static void listLoaded(NSString *how) {
    SPTPlayerState *state = SGPlayerState();
    NSArray *played = playedOf(state);
    NSInteger current = NSNotFound;
    // The played songs' order must be known to count them, unless there is at most one.
    loadPlayedOrder();
    if (played.count > 1 && !sg_reverseOrder) {
        sg_listQueue = nil;
    } else {
        sg_listQueue = queueOf(state, &current);
    }
    static NSUInteger logged;
    if (logged++ < 8) SGLog(@"redesign player: cover list %@ at '%@' (%lu songs, the playing one at cell %ld)", how,
                            state.track.trackTitle ?: @"", (unsigned long)sg_listQueue.count,
                            current == NSNotFound ? -1L : (long)(kFirstCell + current));
    dispatch_async(dispatch_get_main_queue(), ^{ enforceEveryTilt(); });
}

static SPTPlayerTrack *songOfTilt(UIView *tilt) {
    NSInteger item = SGRCoverTiltItem(tilt, coverCellClass());
    if (item == NSNotFound) return nil;
    // Not the queue the list was loaded with (0.60.6.36): Spotify loads it that way only at first, so that queue stayed
    // the one from launch and went before the map (the phone's frame log, 1 December 19:51: the middle cell taken for
    // the song two before for 0.85 s after opening the player). The map, checked against each rest, is used alone.
    if (!sg_anchorURI) {
        // No anchor yet (the player just opened, the map forgotten): the cell nearest the middle of the screen is taken
        // for the playing song until the list comes to rest, the others for none.
        UIView *nearest = nil;
        CGFloat best = CGFLOAT_MAX;
        for (UIView *other in sg_tilts.allObjects) {
            if (!other.window) continue;
            CGRect f = [other convertRect:other.bounds toView:nil];
            CGFloat distance = fabs(CGRectGetMidX(f) - CGRectGetMidX(other.window.bounds));
            if (distance < best) { best = distance; nearest = other; }
        }
        return nearest == tilt && best < tilt.bounds.size.width / 2 ? SGPlayerState().track : nil;
    }
    return sg_cellSongs[@(item)];
}

UIImage *SGRPlayerCustomCover(SPTPlayerTrack *track) {
    return track ? customCoverOf(track) : nil;
}

// The player cover view a picture is in, nil for any other picture.
static UIView *playerTiltOf(UIView *view) {
    // Asked for every image view in the app on every layout and picture: the class is looked up once, not by name
    // at each step up the tree.
    static Class tiltClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ tiltClass = NSClassFromString(@"_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView"); });
    if (!tiltClass) return nil;
    for (UIView *ancestor = view.superview; ancestor; ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:tiltClass]) return inCoverCell(ancestor) ? ancestor : nil;
    }
    return nil;
}

// The cover of the mod's for a picture in the player: the one its cell's song has (enforceCustomCoverInTilt).
static UIImage *customCoverForPicture(UIView *view) {
    UIView *tilt = playerTiltOf(view);
    return tilt ? objc_getAssociatedObject(tilt, &kShownCoverKey) : nil;
}

// A cell that should not have the cover: the overlay comes off, the marked pictures leave, the placeholder shows
// again, and Spotify's own picture for its song goes back in.
static void uncoverTilt(UIView *tilt) {
    if (!tilt) return;
    objc_setAssociatedObject(tilt, &kShownCoverKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGOverlayCover(coverIn(tilt), nil);
    SGUnshowMarkedCovers(tilt);
    SGForEachView(tilt, ^(UIView *view) {
        if (![view isKindOfClass:UIImageView.class]) return;
        UIImage *official = objc_getAssociatedObject(view, &kCustomCoverOfficialImageKey);
        if (official && ((UIImageView *)view).image != official) ((UIImageView *)view).image = official;
    });
}

// Each cover cell shows its own song's cover of the mod's, if it has one, and Spotify's own picture if not.
static void enforceCustomCoverInTilt(UIView *tilt) {
    if (!inCoverCell(tilt)) return;
    NSInteger current = NSNotFound;
    NSArray<SPTPlayerTrack *> *queue = queueOf(SGPlayerState(), &current);
    updateAnchor(queue, current);
    SPTPlayerTrack *song = songOfTilt(tilt);
    UIImage *custom = song ? customCoverOf(song) : nil;
    if (!custom) {
        uncoverTilt(tilt);
        return;
    }
    if (objc_getAssociatedObject(tilt, &kShownCoverKey) != custom) {
        objc_setAssociatedObject(tilt, &kShownCoverKey, custom, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGLog(@"redesign player: '%@' has a cover of the mod's, on cover cell %ld%@", song.trackTitle ?: @"",
              (long)SGRCoverTiltItem(tilt, coverCellClass()), current != NSNotFound && [SGURIString(song.URI) isEqualToString:SGURIString(queue[current].URI)] ? @" (playing)" : @"");
    }
    // Over the cover box at once: Spotify's own picture view there comes only once its loading returns.
    SGOverlayCover(coverIn(tilt), custom);
    SGForEachView(tilt, ^(UIView *view) {
        if ([view isKindOfClass:UIImageView.class] && view.bounds.size.width >= kCoverMinWidth * 0.5) {
            UIImageView *image = (UIImageView *)view;
            if (image.image != custom) image.image = custom;
            // Over Spotify's placeholder, which it draws above the picture for a file without a cover of its own.
            SGShowMarkedCover(image, tilt);
        }
    });
}

// Every cover cell again: after a song change, and as the list settles on the new song's cell.
static void enforceEveryTilt(void) {
    for (UIView *tilt in sg_tilts.allObjects) enforceCustomCoverInTilt(tilt);
}

%hook _TtC35NowPlaying_ContentLayerPlatformImpl24AccessibleCollectionView
- (void)reloadData {
    listLoaded(@"reloaded");
    %orig;
}
- (void)performBatchUpdates:(void (^)(void))updates completion:(void (^)(BOOL finished))completion {
    listLoaded(@"updated");
    %orig;
}
- (void)reloadItemsAtIndexPaths:(NSArray<NSIndexPath *> *)paths {
    listLoaded(@"items reloaded");
    %orig;
}
- (void)reconfigureItemsAtIndexPaths:(NSArray<NSIndexPath *> *)paths {
    listLoaded(@"items reconfigured");
    %orig;
}
%end

%hook UIImageView
- (void)setImage:(UIImage *)image {
    UIImageView *view = (UIImageView *)self;
    UIImage *custom = customCoverForPicture(view);
    // Spotify's own picture is kept whatever is shown, to go back in when the cover of the mod's comes off.
    if (image && !SGIsMarkedCover(image) && playerTiltOf(view))
        objc_setAssociatedObject(view, &kCustomCoverOfficialImageKey, image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig(custom ?: image);
}

- (void)layoutSubviews {
    %orig;
    UIImageView *view = (UIImageView *)self;
    UIImage *custom = customCoverForPicture(view);
    if (custom) {
        if (view.image != custom) view.image = custom;
    } else {
        UIImage *official = objc_getAssociatedObject(view, &kCustomCoverOfficialImageKey);
        if (official && view.image != official) view.image = official;
    }
}
%end

%hook _TtC22NowPlaying_ElementsKitP33_1D6A1393FEB35D7207F503DA17E7748E14ImageViewProxy
- (void)setFrame:(CGRect)frame {
    UIView *box = coverOfImage((UIView *)self);
    %orig(box ? box.bounds : frame);
}
- (void)setBounds:(CGRect)bounds {
    UIView *box = coverOfImage((UIView *)self);
    %orig(box ? (CGRect){bounds.origin, box.bounds.size} : bounds);
}
- (void)setCenter:(CGPoint)center {
    UIView *box = coverOfImage((UIView *)self);
    %orig(box ? CGPointMake(CGRectGetMidX(box.bounds), CGRectGetMidY(box.bounds)) : center);
}
// What it holds keeps its own 317 unless it is laid out to this view's size again: the Encore image view here,
// and the image and placeholder in that (below).
- (void)layoutSubviews {
    %orig;
    UIView *proxy = (UIView *)self;
    if (!coverOfImage(proxy)) return;
    for (UIView *image in proxy.subviews) {
        if (!CGRectEqualToRect(image.frame, proxy.bounds)) image.frame = proxy.bounds;
    }
}
%end

%hook _TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView
- (void)layoutSubviews {
    %orig;
    UIView *view = (UIView *)self;
    static Class proxyClass;
    if (!proxyClass) proxyClass = NSClassFromString(@"_TtC22NowPlaying_ElementsKitP33_1D6A1393FEB35D7207F503DA17E7748E14ImageViewProxy");
    if (![view.superview isKindOfClass:proxyClass] || !coverOfImage(view.superview)) return;
    for (UIView *part in view.subviews) {
        if (!CGRectEqualToRect(part.frame, view.bounds)) part.frame = view.bounds;
    }
}
%end


@interface SGRPlayerArtworkWatcher : NSObject <SGPlayerStateObserver>
@end

@implementation SGRPlayerArtworkWatcher {
    NSInteger _paused;
    NSString *_trackURI;
    NSString *_nextURI;
    NSUInteger _trackGeneration;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _paused = -1;
    return self;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSString *uri = SGURIString(state.track.URI) ?: @"";
    if (![uri isEqualToString:_trackURI ?: @""]) {
        NSArray *played = playedOf(state);
        // Only a step on by one (the new song was the one to come next): the song just left is then the nearest played
        // one. A song tapped further down a list makes a new queue, whose first played song can be the one left.
        loadPlayedOrder();
        if (!sg_reverseOrder && _trackURI.length && played.count > 1 && [uri isEqualToString:_nextURI ?: @""]) {
            if ([SGURIString([(SPTPlayerTrack *)played.firstObject URI]) isEqualToString:_trackURI]) sg_reverseOrder = 1;
            else if ([SGURIString([(SPTPlayerTrack *)played.lastObject URI]) isEqualToString:_trackURI]) sg_reverseOrder = -1;
            if (sg_reverseOrder) {
                [NSUserDefaults.standardUserDefaults setInteger:sg_reverseOrder forKey:kPlayedOrderKey];
                SGLog(@"redesign player: the state's played songs come %@ (kept)", sg_reverseOrder == 1 ? @"nearest first" : @"oldest first");
            }
        }
        static NSUInteger probes;
        if (probes++ < 8) {
            id future = [state respondsToSelector:@selector(future)] ? state.future : nil;
            SGLog(@"redesign player: queue at '%@': played %lu [%@ ... %@], to come %lu [%@], order %ld", state.track.trackTitle ?: @"",
                  (unsigned long)played.count, titlesOf(played, 3), titlesOf(played.reverseObjectEnumerator.allObjects, 1),
                  (unsigned long)([future isKindOfClass:NSArray.class] ? [future count] : 0),
                  titlesOf([future isKindOfClass:NSArray.class] ? future : nil, 3), (long)sg_reverseOrder);
        }
        _trackURI = [uri copy];
        sg_songChangedAt = CACurrentMediaTime();
        // The player closed: its list is loaded again for the new song before it opens, so the cells' songs from before
        // are forgotten. Kept, the cell in the middle was taken for the last song for most of a second after opening (the
        // phone's frame log, 1 December: 'U could tëll' on Myself's cell for 600 ms).
        // On the screen, not only in a window: the closed player keeps its views in one (the phone's frame log, 1 December
        // 19:16: the map kept, Breathe's cell taken for U could tëll's for 0.8 s after opening).
        BOOL playerShown = NO;
        for (UIView *tilt in sg_tilts.allObjects) {
            if (!tilt.window) continue;
            BOOL hidden = NO;
            for (UIView *v = tilt; v && !hidden; v = v.superview) hidden = v.hidden || v.alpha < 0.01;
            CGRect f = [tilt convertRect:tilt.bounds toView:nil];
            if (!hidden && CGRectIntersectsRect(f, tilt.window.bounds)) playerShown = YES;
        }
        if (!playerShown) {
            sg_cellSongs = nil;
            sg_anchorItem = NSNotFound;
            sg_anchorURI = nil;
            sg_candidateURI = nil;
        }
        NSUInteger generation = ++_trackGeneration;
        enforceEveryTilt();
        // The list settles on the new song's cell a moment after the state says it plays.
        for (NSNumber *delay in @[@0.3, @0.8, @2]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (generation == self->_trackGeneration) enforceEveryTilt();
            });
        }
    }
    id coming = [state respondsToSelector:@selector(future)] ? state.future : nil;
    id nextTrack = [coming isKindOfClass:NSArray.class] ? [coming firstObject] : nil;
    _nextURI = [SGURIString([nextTrack respondsToSelector:@selector(URI)] ? [(SPTPlayerTrack *)nextTrack URI] : nil) copy];
    NSInteger paused = state.isPaused ? 1 : 0;
    syncEveryLocalCanvas();
    if (paused == _paused) return;
    _paused = paused;
    scaleEveryCover(YES);
    static NSUInteger logged;
    if (logged++ < 3) SGLog(@"redesign player: state paused=%d loading=%d, %lu covers scaled", state.isPaused, state.isLoading, (unsigned long)sg_tilts.count);
}

@end

static SGRPlayerArtworkWatcher *sg_artworkWatcher;

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    sg_tilts = [NSHashTable weakObjectsHashTable];
    sg_covers = [NSMapTable weakToWeakObjectsMapTable];
    sg_artworkWatcher = [SGRPlayerArtworkWatcher new];
    SGAddPlayerStateObserver(sg_artworkWatcher);
    SGRRegisterLocalCanvasSyncHandler(^{ syncEveryLocalCanvas(); });
    SGRequireClasses(@[
        @"_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView",
        @"_TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl",
        @"_TtC22Lyrics_NPVContainerKit19LyricsContainerView",
    ]);
}

#pragma mark - the frame log's view

NSString *SGRPlayerCoversNow(void) {
    NSMutableArray<UIView *> *tilts = [NSMutableArray array];
    for (UIView *tilt in sg_tilts.allObjects) {
        if (!tilt.window) continue;
        BOOL hidden = NO;
        for (UIView *v = tilt; v && !hidden; v = v.superview) hidden = v.hidden || v.alpha < 0.01;
        if (hidden) continue;
        CGRect f = [tilt convertRect:tilt.bounds toView:nil];
        if (CGRectGetMaxX(f) <= 0 || CGRectGetMinX(f) >= tilt.window.bounds.size.width) continue;
        [tilts addObject:tilt];
    }
    if (!tilts.count) return @"-";
    [tilts sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGFloat ax = [a convertRect:a.bounds toView:nil].origin.x, bx = [b convertRect:b.bounds toView:nil].origin.x;
        return ax < bx ? NSOrderedAscending : (ax > bx ? NSOrderedDescending : NSOrderedSame);
    }];
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (UIView *tilt in tilts) {
        CGRect f = [tilt convertRect:tilt.bounds toView:nil];
        SPTPlayerTrack *song = songOfTilt(tilt);
        UIView *box = coverIn(tilt);
        __block BOOL overlay = NO, spotify = NO;
        for (UIView *sub in box.subviews)
            if ([NSStringFromClass(sub.class) isEqualToString:@"SGCoverOverlay"] && !sub.hidden && sub.alpha > 0.01) overlay = YES;
        for (UIView *v in box ? @[box] : @[]) {
            SGForEachView(v, ^(UIView *x) {
                if ([x isKindOfClass:UIImageView.class] && ((UIImageView *)x).image && !SGIsMarkedCover(((UIImageView *)x).image)
                    && x.alpha > 0.01 && !x.hidden && x.bounds.size.width >= kCoverMinWidth * 0.5) spotify = YES;
            });
        }
        NSString *title = song.trackTitle ?: @"?";
        if (title.length > 20) title = [title substringToIndex:20];
        [parts addObject:[NSString stringWithFormat:@"%ld@%.0f '%@'%@%@", (long)SGRCoverTiltItem(tilt, coverCellClass()), f.origin.x,
                          title, overlay ? @" +mod" : @"", spotify ? @" +spotify" : @""]];
    }
    return [parts componentsJoinedByString:@" | "];
}
