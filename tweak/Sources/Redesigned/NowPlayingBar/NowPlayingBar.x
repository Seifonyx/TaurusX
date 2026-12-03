#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRRepaint.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Player/NowPlayingExtras.h"
#import "Shared/Player/PlayerEvents.h"
#import "Shared/Player/PlayerState.h"
#import "NowPlayingBar.h"
#import "BarLyricLine.h"
#import "Shared/Images/SGImageSize.h"
#import <objc/message.h>
#import <objc/runtime.h>

UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *cacheKey);

static const CGFloat kCardRadius = 24;
static char kGlassKey, kProgressViewKey, kProgressAlphaKey, kNowPlayingBarTitleKey, kNowPlayingBarArtistKey;
static __weak UIVisualEffectView *sg_cardGlass;
static __weak UIView *sg_cardArtwork;
static __weak UIView *sg_cardContent;
static __weak UIView *sg_progressLine;
static __weak UIView *sg_miniProgressView;
static __weak UIViewController *sg_container;
static BOOL sg_docked;
static CGRect sg_dockRow;   // window coordinates
static __weak UIView *sg_dockHost;
static NSTimer *sg_progressTimer;

CGRect SGRNowPlayingCardFrameIn(UIView *host, CGFloat *radius) {
    UIVisualEffectView *glass = sg_cardGlass;
    if (!glass.superview || !glass.window || !host) return CGRectNull;
    if (radius) *radius = MIN(kCardRadius, glass.bounds.size.height / 2);
    return [host convertRect:glass.bounds fromView:glass];
}

CGRect SGRNowPlayingArtworkFrameIn(UIView *host) {
    UIView *artwork = sg_cardArtwork;
    if (!artwork.window || !host) return CGRectNull;
    return [host convertRect:artwork.bounds fromView:artwork];
}

static UIView *detectColoredCard(UIView *bar) {
    __block UIView *best = nil;
    __block CGFloat bestArea = 0;
    SGForEachView(bar, ^(UIView *v) {
        if ([v isKindOfClass:UIVisualEffectView.class] || SGKeepsColor(v) || !SGLooksLikeCard(v, v.layer.backgroundColor)) return;
        CGFloat area = v.bounds.size.width * v.bounds.size.height;
        if (area > bestArea) { bestArea = area; best = v; }
    });
    return best;
}

// Fallback when nothing is painted: the box around artwork, text and the small buttons.
static CGRect contentBounds(UIView *bar, UIView *target) {
    __block CGRect box = CGRectNull;
    SGForEachView(bar, ^(UIView *v) {
        if (v.hidden || v.alpha == 0) return;
        CGFloat width = v.bounds.size.width;
        BOOL content = ([v isKindOfClass:UIImageView.class] && width >= 20 && width <= 120)
            || [v isKindOfClass:UILabel.class]
            || ([v isKindOfClass:UIControl.class] && width <= 100);
        if (content) box = CGRectUnion(box, SGFrameIn(v, target));
    });
    return CGRectIsNull(box) ? box : CGRectInset(box, -10, -8);
}

static void roundView(UIView *view, CGFloat radius) {
    view.layer.cornerRadius = radius;
    view.layer.cornerCurve = kCACornerCurveContinuous;
}

static CGFloat progressThickness(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    return [defaults objectForKey:SGRKeyNowPlayingProgressThickness]
        ? MIN(5, MAX(0, [defaults doubleForKey:SGRKeyNowPlayingProgressThickness])) : 2;
}

@interface SGRMiniProgressView : UIView
- (void)setProgress:(CGFloat)progress thickness:(CGFloat)thickness;
@end

@implementation SGRMiniProgressView {
    UIView *_track;
    UIView *_fill;
    CGFloat _progress;
    CGFloat _thickness;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = NO;
    self.clipsToBounds = YES;
    _track = [UIView new];
    _track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
    _fill = [UIView new];
    // Vesper's navy marks how far the song has played.
    _fill.backgroundColor = SGRAccent();
    [self addSubview:_track];
    [self addSubview:_fill];
    return self;
}

- (void)setProgress:(CGFloat)progress thickness:(CGFloat)thickness {
    _progress = MIN(1, MAX(0, progress));
    _thickness = MIN(5, MAX(0, thickness));
    self.hidden = _thickness <= 0;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat horizontalInset = 8;
    CGFloat width = MAX(0, self.bounds.size.width - horizontalInset * 2);
    CGFloat fillY = self.bounds.size.height - 3 - _thickness / 2;
    _track.frame = CGRectMake(horizontalInset, fillY, width, _thickness);
    _fill.frame = CGRectMake(horizontalInset, fillY, width * _progress, _thickness);
    _track.layer.cornerRadius = _thickness / 2;
    _fill.layer.cornerRadius = _thickness / 2;
}
@end

static BOOL isProgressLine(UIView *view, UIView *card) {
    if (view == card || !view.superview) return NO;
    CGSize size = view.bounds.size;
    if (size.height <= 0 || size.height > 10 || size.width < MAX(200, card.bounds.size.width * 0.7)) return NO;
    CGRect frame = [view convertRect:view.bounds toView:card];
    return CGRectGetMaxY(frame) >= card.bounds.size.height - 14;
}

static void updateMiniProgress(void) {
    UIView *line = sg_progressLine;
    UIView *custom = sg_miniProgressView;
    if (!custom) return;
    BOOL transitioning = !SGIsInside(custom, sgr_nowPlayingRoot) || SGPlayerTransitionEnds() > 0;
    if (line) {
        NSNumber *originalAlpha = objc_getAssociatedObject(line, &kProgressAlphaKey);
        BOOL hideOriginal = !transitioning && SGIsInside(line, sgr_nowPlayingRoot);
        if (originalAlpha) line.alpha = hideOriginal ? 0 : originalAlpha.doubleValue;
    }
    custom.hidden = transitioning || progressThickness() <= 0;
    if (transitioning) return;

    SPTPlayerState *state = SGPlayerState();
    double position = state.isPaused ? state.positionAsOfTimestamp : state.position;
    CGFloat progress = state.duration > 0 ? (CGFloat)(position / state.duration) : 0;
    [(SGRMiniProgressView *)custom setProgress:progress thickness:progressThickness()];
}

// The line being sung over the artist's name (BarLyricLine.h); the artist while the card moves, is docked, or has no
// line to show.
static void updateBarLine(void) {
    UIView *card = sg_cardContent;
    if (!card) return;
    UILabel *artist = (UILabel *)SGRFindByIdentifier(card, @"now-playing-subtitle-label", &kNowPlayingBarArtistKey);
    BOOL hold = !SGRBarLyricLineEnabled() || sg_docked || !SGIsInside(card, sgr_nowPlayingRoot) || SGPlayerTransitionEnds() > 0;
    NSString *line = nil;
    if (!hold) {
        NSString *track = SGKaraokePlayingTrack();
        line = track ? SGRBarLyricLineText(SGKaraokeLinesForTrack(track), SGLyricsShiftedPositionMs(SGKaraokePositionMs(), track)) : nil;
    }
    SGRBarLyricLineShow(card, (UILabel *)artist, line, hold);
}

static void ensureMiniProgress(UIView *card) {
    __block UIView *line = nil;
    SGForEachView(card, ^(UIView *view) {
        if (!line && isProgressLine(view, card)) line = view;
    });

    if (sg_progressLine && sg_progressLine != line) {
        NSNumber *oldAlpha = objc_getAssociatedObject(sg_progressLine, &kProgressAlphaKey);
        if (oldAlpha) sg_progressLine.alpha = oldAlpha.doubleValue;
    }
    sg_progressLine = line;
    if (line && !objc_getAssociatedObject(line, &kProgressAlphaKey)) {
        objc_setAssociatedObject(line, &kProgressAlphaKey, @(line.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    SGRMiniProgressView *progress = objc_getAssociatedObject(card, &kProgressViewKey);
    if (!progress) {
        progress = [[SGRMiniProgressView alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(card, &kProgressViewKey, progress, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (progress.superview != card) [card addSubview:progress];
    [card bringSubviewToFront:progress];
    progress.frame = card.bounds;
    progress.layer.cornerRadius = MIN(kCardRadius, card.bounds.size.height / 2);
    sg_miniProgressView = progress;
    updateMiniProgress();
    if (!sg_progressTimer) {
        sg_progressTimer = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
            updateMiniProgress();
            updateBarLine();
        }];
        [NSRunLoop.mainRunLoop addTimer:sg_progressTimer forMode:NSRunLoopCommonModes];
        // Nobody sees the line in the background: the timer rests there instead of waking the app ten times a
        // second through a locked listen, and catches up the moment the app is back.
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
            [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil
                                 queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if (sg_progressTimer.isValid) sg_progressTimer.fireDate = NSDate.distantFuture;
            }];
            [center addObserverForName:UIApplicationWillEnterForegroundNotification object:nil
                                 queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if (sg_progressTimer.isValid) sg_progressTimer.fireDate = NSDate.date;
            }];
        });
    }
}

static NSString *sg_barCoverPath;
static UIImage *sg_barCover;

static UIImage *customCardCover(void) {
    SPTPlayerTrack *track = SGPlayerState().track;
    NSString *uri = SGURIString(track.URI);
    if (!uri.length) return nil;
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    NSString *albumURI = [metadata[@"album_uri"] isKindOfClass:NSString.class] ? metadata[@"album_uri"] : nil;
    NSString *path = SGTrackArtworkCoverPath(SGTrackEditFor(uri, albumURI));
    if (!path.length) return nil;
    // Read once per cover: the card is restyled on every layout. An edit keeps its file name for a new cover, so the
    // edits' notification forgets it (below).
    if (![sg_barCoverPath isEqualToString:path] || !sg_barCover) {
        sg_barCoverPath = path;
        sg_barCover = SGMarkedCover(SGImageFromFile(path, 64));   // shown at 48 points
    }
    return sg_barCover;
}

static void restyleCardContent(UIView *card) {
    if (!card || !SGIsInside(card, sgr_nowPlayingRoot)) return;
    sg_cardContent = card;
    UIImage *customCover = customCardCover();
    SPTPlayerTrack *track = SGPlayerState().track;
    if (track) {
        NSDictionary *metadata = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
        NSString *albumURI = [metadata[@"album_uri"] isKindOfClass:NSString.class] ? metadata[@"album_uri"] : nil;
        NSDictionary *edit = SGTrackEditFor(SGURIString(track.URI), albumURI);
        NSString *titleText = [edit[@"title"] isKindOfClass:NSString.class] && ((NSString *)edit[@"title"]).length ? edit[@"title"] : track.trackTitle;
        NSString *artistText = [edit[@"artist"] isKindOfClass:NSString.class] && ((NSString *)edit[@"artist"]).length ? edit[@"artist"] : track.artistName;
        UILabel *title = (UILabel *)SGRFindByIdentifier(card, @"now-playing-title-label", &kNowPlayingBarTitleKey);
        UILabel *artist = (UILabel *)SGRFindByIdentifier(card, @"now-playing-subtitle-label", &kNowPlayingBarArtistKey);
        if ([title isKindOfClass:UILabel.class] && titleText.length && ![title.text isEqualToString:titleText]) title.text = titleText;
        if ([artist isKindOfClass:UILabel.class] && artistText.length && ![artist.text isEqualToString:artistText]) artist.text = artistText;
        // Spotify's labels are left as Spotify draws them: its title and artist come from the track's metadata, where
        // an edit's names are already (LocalFileInfo.x). Written here by position, the artist went into a copy of the
        // title ("Death / Death"), and written at each change of song, while Spotify's bar was still swapping songs,
        // its text showed the song before or another one for a frame (the flicker of 1 December). Only logged.
        if (!title || !artist) {
            static NSString *sg_loggedLabelsTrack;
            NSString *uri = SGURIString(track.URI) ?: @"";
            if (![uri isEqualToString:sg_loggedLabelsTrack ?: @""]) {
                sg_loggedLabelsTrack = [uri copy];
                SGLog(@"now playing bar: \"%@\": Spotify's %@ not found; its labels left as it drew them", titleText ?: @"",
                      !title && !artist ? @"title and artist views" : (title ? @"artist view" : @"title view"));
            }
        }
    }
    // On the artwork's own picture only (never the play button's or the progress bar's); a song with no cover of the
    // mod's has the last one's taken off wherever it was put, and Spotify's own shows.
    NSUInteger removed = 0;
    NSUInteger shown = SGShowCoverInBar(card, customCover, &removed);
    // A song with no cover of the mod's whose picture Spotify is still fetching: the row just tapped stands in.
    BOOL standIn = !customCover && SGShowInterimBarCover(card, track.trackTitle);
    NSString *trackURI = SGURIString(track.URI) ?: @"";
    static NSString *sg_loggedCoverTrack;
    static NSUInteger sg_loggedShown;
    if (![trackURI isEqualToString:sg_loggedCoverTrack ?: @""] || shown != sg_loggedShown || removed) {
        sg_loggedCoverTrack = [trackURI copy];
        sg_loggedShown = shown;
        SGLog(@"now playing bar: \"%@\" %@, on %lu picture(s), taken off %lu", track.trackTitle ?: @"",
              customCover ? @"has a cover of the mod's" : @"has none of the mod's", (unsigned long)shown, (unsigned long)removed);
    }
    // The cover is wanted and the artwork's picture is not there yet (a first play: Spotify makes it a moment later,
    // and the bar was not laid out again until the list was scrolled, so it showed grey). Tried again shortly, once
    // per song.
    if (standIn) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (sg_cardContent && SGIsInside(sg_cardContent, sgr_nowPlayingRoot)) restyleCardContent(sg_cardContent);
        });
    }
    static NSString *sg_retriedTrack;
    if (customCover && !shown && ![trackURI isEqualToString:sg_retriedTrack ?: @""]) {
        sg_retriedTrack = [trackURI copy];
        for (NSNumber *delay in @[@0.25, @0.6, @1.2, @2.5]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if ([SGURIString(SGPlayerState().track.URI) ?: @"" isEqualToString:trackURI]) SGRNowPlayingBarRefresh();
            });
        }
    }
    SGForEachView(card, ^(UIView *v) {
        CGSize size = v.bounds.size;
        BOOL square = size.width >= 36 && size.width <= 48 && fabs(size.width - size.height) < 1;
        if (!square || v.layer.cornerRadius <= 0) return;
        // Only the square that holds the cover's picture (Encore's image view): the play button and, with a Connect
        // device such as AirPods, the device button are round squares of that size too. Taken for the artwork, the pill
        // showed the play button's picture, or a green headphones icon instead of the cover (a recording of 2 December).
        __block BOOL holdsCover = NO;
        SGForEachView(v, ^(UIView *part) {
            if ([part.accessibilityIdentifier isEqualToString:@"Encore.ImageView"] || [NSStringFromClass(part.class) containsString:@"ImageDataElementInput"])
                holdsCover = YES;
        });
        if (!holdsCover) return;
        CGFloat radius = SGFlag(SGRKeyNowPlayingRoundedArtwork, NO) ? MIN(9, size.width * 0.22) : size.width / 2;
        UIView *outer = v;
        for (UIView *u = v; u && u != card && CGSizeEqualToSize(u.bounds.size, size); u = u.superview) {
            roundView(u, radius);
            u.clipsToBounds = YES;
            outer = u;
        }
        sg_cardArtwork = outer;
    });
    ensureMiniProgress(card);
}


#pragma mark - the title's one-frame jump

// The bar's title is a cell of a sideways list (NowPlaying_BarImpl.InformationCollectionView, a cell per song). At a
// change of song Spotify fills a cell and lets it be drawn once before laying it out: its title block, an
// ElementView 166x20 in a 174x44 view, was drawn at -83,-10 (centred on the cell's corner), two or three times after
// every change (the phone's frame log, 1 December). After the list and its cells lay out, the cells are laid out at
// once, and a block still centred on its superview's corner is put in the middle of it, where its layout puts it.
// The title block's own class (an ElementView of BarTrackInfoElementProps) is hooked once the bar first holds one: a
// centre Spotify sets on the holder's corner is put in the holder's middle as it is set, before any frame is drawn.
// Fixed only after the list's and cells' layout (0.60.6.45), it was still drawn there for a frame once or twice a change
// of song: Spotify sets it outside those passes (the phone's frame log, 1 December, 19:15).
static BOOL cornerCentre(UIView *view, CGPoint centre) {
    UIView *holder = view.superview;
    CGSize size = view.bounds.size;
    return holder && size.width >= 40 && holder.bounds.size.width > size.width && fabs(centre.x) < 1 && fabs(centre.y) < 1;
}

// Where Spotify's own layout puts the block in a holder of a size, learnt from the centres it sets that are not on the
// corner: the middle was 4 points left of it (0.60.6.48's frame log: the title at 60,11 for a frame, then 64,12).
static NSMutableDictionary<NSString *, NSValue *> *sg_titleBlockPlaces;

static NSString *placeKey(UIView *view, CGSize holder) {
    return [NSString stringWithFormat:@"%.0fx%.0f in %.0fx%.0f", view.bounds.size.width, view.bounds.size.height, holder.width, holder.height];
}

static void learnTitleBlockPlace(UIView *view, CGPoint centre) {
    UIView *holder = view.superview;
    if (!holder || view.bounds.size.width < 40) return;
    if (!sg_titleBlockPlaces) sg_titleBlockPlaces = [NSMutableDictionary dictionary];
    sg_titleBlockPlaces[placeKey(view, holder.bounds.size)] = [NSValue valueWithCGPoint:centre];
}

static CGPoint holderMiddle(UIView *view) {
    NSValue *learnt = sg_titleBlockPlaces[placeKey(view, view.superview.bounds.size)];
    return learnt ? learnt.CGPointValue : CGPointMake(CGRectGetMidX(view.superview.bounds), CGRectGetMidY(view.superview.bounds));
}

static void noteTitleBlockMoved(UIView *view) {
    static NSUInteger logged;
    if (logged++ < 6) SGLog(@"now playing bar: the title block's centre set on its holder's corner; put in its middle (%.0fx%.0f)",
                            view.bounds.size.width, view.bounds.size.height);
}

%group SGRBarTitleBlock
%hook SGRBarTitleBlockClass
- (void)setCenter:(CGPoint)centre {
    UIView *view = (UIView *)self;
    if (cornerCentre(view, centre)) {
        noteTitleBlockMoved(view);
        centre = holderMiddle(view);
    } else {
        learnTitleBlockPlace(view, centre);
    }
    %orig(centre);
}
- (void)setFrame:(CGRect)frame {
    UIView *view = (UIView *)self;
    CGPoint centre = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    if (view.superview && frame.size.width >= 40 && view.superview.bounds.size.width > frame.size.width && fabs(centre.x) < 1 && fabs(centre.y) < 1) {
        noteTitleBlockMoved(view);
        CGPoint middle = holderMiddle(view);
        frame.origin = CGPointMake(middle.x - frame.size.width / 2, middle.y - frame.size.height / 2);
        %orig(frame);
        return;
    }
    %orig(frame);
    learnTitleBlockPlace(view, view.center);
}
- (void)didMoveToSuperview {
    %orig;
    UIView *view = (UIView *)self;
    if (cornerCentre(view, view.center)) {
        noteTitleBlockMoved(view);
        view.center = holderMiddle(view);
    }
}
// A new block is made at 0,0 and given its size after: centred on the corner without a centre being set (0.60.6.47
// still let one frame a change of song through).
- (void)setBounds:(CGRect)bounds {
    %orig;
    UIView *view = (UIView *)self;
    if (cornerCentre(view, view.center)) {
        noteTitleBlockMoved(view);
        view.center = holderMiddle(view);
    }
}
%end
%end

static void hookTitleBlock(UIView *view) {
    static BOOL hooked;
    if (hooked || ![NSStringFromClass(view.class) containsString:@"TrackInfoElementProps"]) return;
    hooked = YES;
    %init(SGRBarTitleBlock, SGRBarTitleBlockClass = view.class);
    SGLog(@"now playing bar: the title block's class hooked (%@)", NSStringFromClass(view.class));
}

static void settleTitleCell(UIView *cell) {
    [cell layoutIfNeeded];
    SGForEachView(cell, ^(UIView *view) {
        hookTitleBlock(view);
        UIView *holder = view.superview;
        CGRect frame = view.frame;
        if (!holder || view == cell || frame.size.width < 40 || holder.bounds.size.width <= frame.size.width) return;
        if (fabs(frame.origin.x + frame.size.width / 2) > 0.5 || fabs(frame.origin.y + frame.size.height / 2) > 0.5) return;
        view.center = CGPointMake(CGRectGetMidX(holder.bounds), CGRectGetMidY(holder.bounds));
        static NSUInteger logged;
        if (logged++ < 6) SGLog(@"now playing bar: the title block %@ %.0fx%.0f was centred on its holder's corner; put in its middle",
                                NSStringFromClass(view.class).length > 40 ? [NSStringFromClass(view.class) substringToIndex:40] : NSStringFromClass(view.class),
                                frame.size.width, frame.size.height);
    });
}

%group SGRBarTitleList
%hook SGRBarTitleListClass
- (void)layoutSubviews {
    %orig;
    for (UICollectionViewCell *cell in ((UICollectionView *)self).visibleCells) settleTitleCell(cell);
}
%end
%hook SGRBarTitleCellClass
- (void)layoutSubviews {
    %orig;
    settleTitleCell((UIView *)self);
}
%end
%end

#pragma mark - docked beside the tab bar's buttons

// Minimized, the card does not shrink into the row: scaled to fit it, its text and cover came out too small to read
// (about 0.7 of their size). The row gets a pill of the mod's own, as high as the round buttons beside it, with only
// what is needed at that size: the cover, the title on one line and play/pause. It reads the track off the player and
// the cover off the card, and every tap on it is passed on to Spotify's own card or to the player.

static const CGFloat kPillHeight = 48, kPillInset = 4, kPillGap = 10, kToggleWidth = 44;

@interface SGRMiniPlayer : UIVisualEffectView
@property (nonatomic, readonly) UIImageView *cover;
@property (nonatomic, readonly) UILabel *title;
@property (nonatomic, readonly) UIView *titleClip;
@property (nonatomic, readonly) UIButton *toggle;
@property (nonatomic, readonly) UIButton *open;
@property (nonatomic) BOOL paused;
- (void)showTitle:(NSString *)title cover:(UIImage *)cover paused:(BOOL)paused;
// Starts a long title scrolling again (an animation does not outlive the app in the background or the pill being off screen).
- (void)resumeMarquee;
@end

static void openPlayer(void);
static void togglePlayback(void);

@implementation SGRMiniPlayer {
    NSString *_marqueeKey;
}

- (instancetype)init {
    UIVisualEffect *effect = SGRGraphiteGlassEffect(YES);
    if (!(self = [super initWithEffect:effect])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    SGShapeGlass(self, kPillHeight / 2, YES);

    // Behind everything: a touch anywhere on the pill but the button opens the player, and VoiceOver finds one element.
    _open = [UIButton buttonWithType:UIButtonTypeCustom];
    [_open addTarget:self action:@selector(opened) forControlEvents:UIControlEventTouchUpInside];
    _open.accessibilityTraits = UIAccessibilityTraitButton;
    [self.contentView addSubview:_open];

    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _cover.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _cover.userInteractionEnabled = NO;
    [self.contentView addSubview:_cover];

    // The title sits in a clip: a title that fits stays put, a longer one slides to its end and back so it can be read whole.
    _titleClip = [UIView new];
    _titleClip.clipsToBounds = YES;
    _titleClip.userInteractionEnabled = NO;
    [self.contentView addSubview:_titleClip];
    _title = [UILabel new];
    _title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    _title.textColor = SGRPrimary();
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _title.numberOfLines = 1;
    _title.userInteractionEnabled = NO;
    [_titleClip addSubview:_title];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resumeMarquee) name:UIApplicationDidBecomeActiveNotification object:nil];

    _toggle = [UIButton buttonWithType:UIButtonTypeCustom];
    _toggle.tintColor = SGRPrimary();
    [_toggle addTarget:self action:@selector(toggled) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:_toggle];
    [self setPaused:YES];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    CGFloat side = bounds.size.height - 2 * kPillInset;
    _open.frame = bounds;
    BOOL rounded = SGFlag(SGRKeyNowPlayingRoundedArtwork, NO);
    CGFloat coverX = kPillInset + (rounded ? 2 : 0);
    _cover.frame = CGRectMake(coverX, kPillInset, side, side);
    _cover.layer.cornerRadius = rounded ? MIN(9, side * 0.22) : side / 2;
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    CGFloat toggleWidth = MIN(kToggleWidth, bounds.size.width / 3);
    _toggle.frame = CGRectMake(bounds.size.width - toggleWidth - 6, 0, toggleWidth, bounds.size.height);
    CGFloat left = CGRectGetMaxX(_cover.frame) + kPillGap;
    _titleClip.frame = CGRectMake(left, 0, MAX(0, CGRectGetMinX(_toggle.frame) - kPillGap - left), bounds.size.height);
    [self layoutTitle];
}

static const CGFloat kMarqueeSpeed = 32, kMarqueePause = 1.4, kMarqueeFade = 18;

- (void)layoutTitle {
    CGFloat clip = _titleClip.bounds.size.width, height = _titleClip.bounds.size.height;
    CGFloat text = ceil([_title.text ?: @"" sizeWithAttributes:@{NSFontAttributeName: _title.font}].width);
    BOOL overflows = text > clip + 0.5 && clip > 0;
    BOOL moves = overflows && !UIAccessibilityIsReduceMotionEnabled();
    // Under Reduce Motion a long title is cut with an ellipsis instead, as before.
    CGRect frame = CGRectMake(0, 0, moves ? text : clip, height);
    NSString *key = [NSString stringWithFormat:@"%@|%.1f|%d", _title.text, clip, moves];
    if (!CGRectEqualToRect(_title.frame, frame)) _title.frame = frame;
    BOOL running = [_title.layer animationForKey:@"marquee"] != nil;
    if ([key isEqualToString:_marqueeKey] && running == moves) return;
    _marqueeKey = key;
    [_title.layer removeAnimationForKey:@"marquee"];
    // The right edge fades out while a title runs on past it.
    if (moves) {
        CAGradientLayer *mask = [CAGradientLayer layer];
        mask.frame = _titleClip.bounds;
        mask.startPoint = CGPointMake(0, 0.5);
        mask.endPoint = CGPointMake(1, 0.5);
        mask.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
        mask.locations = @[@0, @(MAX(0.5, 1 - kMarqueeFade / clip)), @1];
        _titleClip.layer.mask = mask;
    } else {
        _titleClip.layer.mask = nil;
    }
    if (!moves) return;
    CGFloat travel = text - clip + kMarqueeFade / 2;
    CGFloat run = travel / kMarqueeSpeed, total = 2 * kMarqueePause + 2 * run;
    CAKeyframeAnimation *slide = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.x"];
    slide.values = @[@0, @0, @(-travel), @(-travel), @0];
    slide.keyTimes = @[@0, @(kMarqueePause / total), @((kMarqueePause + run) / total), @((2 * kMarqueePause + run) / total), @1];
    slide.timingFunctions = @[
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear],
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut],
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear],
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut],
    ];
    slide.duration = total;
    slide.repeatCount = HUGE_VALF;
    slide.removedOnCompletion = NO;
    [_title.layer addAnimation:slide forKey:@"marquee"];
}

- (void)resumeMarquee {
    _marqueeKey = nil;
    [self setNeedsLayout];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)setPaused:(BOOL)paused {
    _paused = paused;
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold];
    UIImage *glyph = [UIImage systemImageNamed:paused ? @"play.fill" : @"pause.fill" withConfiguration:config];
    if (_toggle.currentImage != glyph) [_toggle setImage:glyph forState:UIControlStateNormal];
    _toggle.accessibilityLabel = paused ? @"Play" : @"Pause";
}

- (void)showTitle:(NSString *)title cover:(UIImage *)cover paused:(BOOL)paused {
    if (title.length && ![_title.text isEqualToString:title]) {
        _title.text = title;
        [self setNeedsLayout];
    }
    _open.accessibilityLabel = _title.text;
    if (_cover.image != cover) _cover.image = cover;
    if (_paused != paused) {
        // The glyph swaps in place, so the button does not jump while the track goes on.
        [UIView transitionWithView:_toggle duration:SGRReduceMotion() ? 0 : 0.15 options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:^{ [self setPaused:paused]; } completion:nil];
    }
}

- (void)opened { openPlayer(); }
- (void)toggled { togglePlayback(); }
@end

static SGRMiniPlayer *sg_mini;
static void refreshMini(void);

static SGRMiniPlayer *miniPlayer(void) {
    if (!sg_mini) {
        sg_mini = [SGRMiniPlayer new];
        sg_mini.alpha = 0;
        sg_mini.userInteractionEnabled = NO;
    }
    return sg_mini;
}

// The cover the card shows, which Spotify loads a moment after a new track: read off the card on each of its layout passes.
static UIImage *cardCover(void) {
    __block UIImage *image = nil;
    SGForEachView(sg_cardArtwork, ^(UIView *v) {
        if (!image && [v isKindOfClass:UIImageView.class]) image = ((UIImageView *)v).image;
    });
    return image;
}

static UIImage *currentCover(void) {
    SPTPlayerState *state = SGPlayerState();
    UIImage *custom = customCardCover();
    if (custom) return custom;
    NSString *artworkTrack = nil;
    UIImage *artwork = SGRNowPlayingArtwork(&artworkTrack, NULL);
    if (artwork && [artworkTrack isEqualToString:SGURIString(state.track.URI)]) return artwork;
    // A cover of the mod's still on the card belongs to the last song (this one has none): not shown in the pill.
    UIImage *onCard = cardCover();
    return SGIsMarkedCover(onCard) ? nil : onCard;
}

static BOOL hasTrack(void) {
    return SGPlayerState().track.trackTitle.length > 0;
}

void SGRNowPlayingBarRefresh(void) {
    if (sg_cardContent && SGIsInside(sg_cardContent, sgr_nowPlayingRoot)) restyleCardContent(sg_cardContent);
    updateMiniProgress();
    [sg_mini setNeedsLayout];
    [sg_mini layoutIfNeeded];
    refreshMini();
}

BOOL SGRNowPlayingAvailable(void) {
    return hasTrack();
}

static void refreshMini(void) {
    SGRMiniPlayer *mini = sg_mini;
    if (!mini) return;
    SPTPlayerState *state = SGPlayerState();
    [mini showTitle:state.track.trackTitle cover:currentCover() paused:state.isPaused];
}

static void togglePlayback(void) {
    id<SPTPlayer> player = SGKaraokePlayer();
    if (!player) return;
    if (SGPlayerState().isPaused) [player resume:nil];
    else [player pause:nil];
}

// A tap on the pill is the card's own: Spotify's tap recognizer sits on the card or on a view around it, and is fired
// from the card outwards so the play button's own recognizer is never reached.
static void openPlayer(void) {
    UIView *stop = sg_container.viewIfLoaded;
    for (UIView *v = sgr_nowPlayingCard ?: sg_cardArtwork; v; v = v.superview) {
        if (SGRFireTapRecognizers(v)) return;
        if (v == stop) break;
    }
    SGLog(@"now playing pill: no tap recognizer found on the card to open the player with");
}

@interface SGRMiniPlayerWatcher : NSObject <SGPlayerStateObserver>
@end

static NSUInteger sg_miniRefreshGeneration, sg_miniTrackGeneration;
static NSString *sg_miniTrackURI;

@implementation SGRMiniPlayerWatcher
- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSUInteger refreshGeneration = ++sg_miniRefreshGeneration;
    NSString *trackURI = SGURIString(state.track.URI);
    BOOL trackChanged = ![trackURI isEqualToString:sg_miniTrackURI];
    if (trackChanged) {
        sg_miniTrackURI = [trackURI copy];
        sg_miniTrackGeneration++;
    }
    NSUInteger generation = sg_miniTrackGeneration;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (refreshGeneration != sg_miniRefreshGeneration) return;
        // The queue ended with the bar minimized: the pill has nothing left to show, so the whole bar comes back.
        if (!hasTrack() && SGRTabBarMinimized()) SGRSetTabBarMinimized(NO, YES);
        // A new song: the card restyled at once (its cover of the mod's on or off), not only at its next layout. Left
        // to that, the last song's cover stayed on the bar for the songs after it until something laid it out again
        // (1 December: Death Metal's on Dark Knight Dummo and Csm, taken off 11 s later).
        if (trackChanged) SGRNowPlayingBarRefresh();
        else refreshMini();
    });
    if (!trackChanged) return;
    // A new track's cover reaches the card a little after the state does.
    for (NSNumber *delay in @[@0.3, @1, @2.5]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (generation == sg_miniTrackGeneration) SGRNowPlayingBarRefresh();
        });
    }
}
@end

static SGRMiniPlayerWatcher *sg_miniWatcher;
static id sg_artworkObserver;

static void applyDock(BOOL animated) {
    UIView *view = sg_container.viewIfLoaded;
    UIView *host = sg_dockHost;
    UIVisualEffectView *glass = sg_cardGlass;
    if (!view || !host || !host.window || glass.superview != view) return;

    // Nothing is playing (or the player has not reported): there is no pill, and the card stays as Spotify has it.
    BOOL docked = sg_docked && hasTrack();
    SGRMiniPlayer *mini = miniPlayer();
    if (mini.superview != host) [host addSubview:mini];
    refreshMini();

    CGRect card = [host convertRect:glass.bounds fromView:glass];
    CGRect row = [host convertRect:sg_dockRow fromView:nil];
    // The pill is as high as the buttons beside it, and keeps their middle.
    CGRect pill = CGRectMake(row.origin.x, CGRectGetMidY(row) - kPillHeight / 2, row.size.width, kPillHeight);
    CGRect target = docked ? pill : card;
    CGFloat pillAlpha = docked ? 1 : 0, cardAlpha = docked ? 0 : 1;

    BOOL settled = CGRectEqualToRect(mini.frame, target) && mini.alpha == pillAlpha && view.alpha == cardAlpha;
    mini.userInteractionEnabled = docked;
    view.userInteractionEnabled = !docked;
    if (settled) return;

    // Out of sight, the pill waits on the card, so it comes out of it on the way down and goes back into it on the way up.
    if (mini.alpha < 0.01 && docked) {
        [mini resumeMarquee];
        [UIView performWithoutAnimation:^{
            mini.frame = card;
            [mini layoutIfNeeded];
        }];
    }
    void (^apply)(void) = ^{
        mini.frame = target;
        [mini layoutIfNeeded];
        mini.alpha = pillAlpha;
        view.alpha = cardAlpha;
    };
    if (!animated) {
        [UIView performWithoutAnimation:apply];
        return;
    }
    // A spring with no bounce: nothing was thrown, and it starts from wherever the pill is now if it is turned around.
    [UIView animateWithDuration:0.5 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:apply completion:nil];
}

void SGRDockNowPlayingCard(BOOL docked, CGRect row, UIView *host, BOOL animated) {
    sg_docked = docked;
    if (docked) sg_dockRow = row;
    if (host) sg_dockHost = host;
    applyDock(animated && !UIAccessibilityIsReduceMotionEnabled());
}

static void styleNowPlayingBar(UIViewController *container) {
    UIViewController *barVC = container.childViewControllers.firstObject;
    UIView *bar = barVC.viewIfLoaded ?: container.view;
    sgr_nowPlayingRoot = bar;
    sg_container = container;

    UIView *card = sgr_nowPlayingCard;
    if (!card || !SGIsInside(card, bar)) card = sgr_nowPlayingCard = detectColoredCard(bar);

    container.view.layer.backgroundColor = NULL;
    SGStripBackgrounds(bar);

    CGRect frame = card ? SGFrameIn(card, container.view) : contentBounds(bar, container.view);
    if (CGRectIsNull(frame)) return;
    frame.size.height = MIN(frame.size.height, 80);
    if (frame.size.height < 30 || frame.size.width < 100) return;

    CGFloat radius = MIN(kCardRadius, frame.size.height / 2);
    if (card) {
        roundView(card, radius);
    }
    restyleCardContent(card ?: bar);

    UIVisualEffectView *glass = SGGlassFor(container.view, &kGlassKey);
    SGRMakeGraphite(glass);
    if (glass.overrideUserInterfaceStyle != UIUserInterfaceStyleDark) glass.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    sg_cardGlass = glass;
    glass.frame = frame;
    SGShapeGlass(glass, radius, NO);
    // A new track can change the card's size and brings its cover; the pill follows them.
    if (sg_docked) applyDock(NO);
    else refreshMini();

    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SGLog(@"now playing card %@ at %@ (bar %@, container %@)", card.class, NSStringFromCGRect(frame),
              NSStringFromCGRect(bar.frame), NSStringFromCGRect(container.view.bounds));
    });
}

%hook _TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController
- (void)viewDidLayoutSubviews {
    %orig;
    styleNowPlayingBar((UIViewController *)self);
}
%end

%hook _TtC18NowPlaying_BarImpl27NowPlayingBarViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *parent = ((UIViewController *)self).parentViewController;
    if ([NSStringFromClass(parent.class) containsString:@"NowPlayingBarContainer"]) styleNowPlayingBar(parent);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    Class titleList = NSClassFromString(@"NowPlaying_BarImpl.InformationCollectionView");
    Class titleCell = NSClassFromString(@"NowPlaying_BarImpl.InformationCellV2");
    if (titleList && titleCell) %init(SGRBarTitleList, SGRBarTitleListClass = titleList, SGRBarTitleCellClass = titleCell);
    else SGLog(@"now playing bar: the title list's classes are missing (%d, %d)", titleList != nil, titleCell != nil);
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerTransitionNotification
                                                       object:nil
                                                       queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification *note) {
        updateMiniProgress();
    }];
    sg_miniWatcher = [SGRMiniPlayerWatcher new];
    SGAddPlayerStateObserver(sg_miniWatcher);
    [NSNotificationCenter.defaultCenter addObserverForName:SGLocalFileEditsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        sg_barCoverPath = nil;
        sg_barCover = nil;
        refreshMini();
        dispatch_async(dispatch_get_main_queue(), ^{ refreshMini(); });
    }];
    sg_artworkObserver = [NSNotificationCenter.defaultCenter addObserverForName:SGRNowPlayingArtworkDidChangeNotification
                                                                          object:nil
                                                                           queue:NSOperationQueue.mainQueue
                                                                      usingBlock:^(NSNotification *note) {
        NSString *trackURI = SGURIString(SGPlayerState().track.URI);
        if ([note.userInfo[@"trackURI"] isEqualToString:trackURI]) refreshMini();
    }];
    SGRequireClasses(@[
        @"_TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController",
        @"_TtC18NowPlaying_BarImpl27NowPlayingBarViewController",
    ]);
}

#pragma mark - the frame log's view

static BOOL frameShown(UIView *view) {
    if (!view.window) return NO;
    for (UIView *v = view; v; v = v.superview)
        if (v.hidden || v.alpha < 0.01) return NO;
    return YES;
}

// A view's frame in the card as it is drawn (its presentation layer's, mid-animation too), not as it is set: a one-frame
// flash of the song before's title after a change of song (a recording of 2 December) was in what is drawn, while the
// frames as set were right.
static CGRect drawnFrame(UIView *view, UIView *card) {
    CALayer *layer = view.layer.presentationLayer ?: view.layer;
    CALayer *cardLayer = card.layer.presentationLayer ?: card.layer;
    return [layer convertRect:layer.bounds toLayer:cardLayer];
}

NSString *SGRNowPlayingBarNow(void) {
    UIView *card = sg_cardContent;
    if (!card.window) return @"-";
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    __block BOOL modCover = NO;
    __block UIImageView *picture = nil;
    __block UIScrollView *titleList = nil;
    SGForEachView(card, ^(UIView *v) {
        if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length && frameShown(v)) {
            // Only what is drawn inside the card: a label of a page beside it is clipped away.
            if (CGRectIntersectsRect(drawnFrame(v, card), card.bounds)) [labels addObject:(UILabel *)v];
        }
        if ([NSStringFromClass(v.class) isEqualToString:@"SGCoverOverlay"] && frameShown(v)) modCover = YES;
        if (!picture && [v isKindOfClass:UIImageView.class] && [v.superview.accessibilityIdentifier isEqualToString:@"Encore.ImageView"])
            picture = (UIImageView *)v;
        if (!titleList && [v isKindOfClass:UIScrollView.class] && [NSStringFromClass(v.class) containsString:@"InformationCollectionView"])
            titleList = (UIScrollView *)v;
    });
    [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGRect af = drawnFrame(a, card), bf = drawnFrame(b, card);
        if (fabs(af.origin.y - bf.origin.y) > 4) return af.origin.y < bf.origin.y ? NSOrderedAscending : NSOrderedDescending;
        return af.origin.x < bf.origin.x ? NSOrderedAscending : (af.origin.x > bf.origin.x ? NSOrderedDescending : NSOrderedSame);
    }];
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (UILabel *label in labels) {
        NSString *text = label.text.length > 28 ? [label.text substringToIndex:28] : label.text;
        CGRect f = drawnFrame(label, card), set = [label convertRect:label.bounds toView:card];
        BOOL moving = fabs(f.origin.x - set.origin.x) > 1 || fabs(f.origin.y - set.origin.y) > 1;
        [texts addObject:[NSString stringWithFormat:@"\"%@\"@%.0f,%.0f%@", text, f.origin.x, f.origin.y,
                          moving ? [NSString stringWithFormat:@"(set %.0f,%.0f)", set.origin.x, set.origin.y] : @""]];
    }
    // The title list's scroll, as set and as drawn when they differ, and the song of the cell at each: the bar is a cell
    // per song, and in a test of 2 December the list jumped to 0 and back to 174 at every change of song, with the bar
    // minimized so its labels were not drawn. Read off the cells, it shows in either look.
    if (titleList) {
        CALayer *drawn = titleList.layer.presentationLayer ?: titleList.layer;
        CGFloat set = titleList.contentOffset.x, shown = drawn.bounds.origin.x, width = titleList.bounds.size.width;
        NSString *(^songAt)(CGFloat) = ^NSString *(CGFloat offset) {
            CGFloat middle = offset + width / 2;
            for (UIView *cell in titleList.subviews) {
                if (![cell isKindOfClass:UICollectionViewCell.class] || cell.hidden) continue;
                CALayer *cellLayer = cell.layer.presentationLayer ?: cell.layer;
                if (middle < CGRectGetMinX(cellLayer.frame) || middle >= CGRectGetMaxX(cellLayer.frame)) continue;
                __block NSString *title = nil;
                SGForEachView(cell, ^(UIView *part) {
                    if (!title && [part isKindOfClass:UILabel.class] && ((UILabel *)part).text.length) title = ((UILabel *)part).text;
                });
                if (!title) return @"(no title)";
                return title.length > 20 ? [title substringToIndex:20] : title;
            }
            return @"(no cell)";
        };
        [texts addObject:fabs(set - shown) > 1
            ? [NSString stringWithFormat:@"[list %.0f \"%@\" drawn %.0f \"%@\"]", set, songAt(set), shown, songAt(shown)]
            : [NSString stringWithFormat:@"[list %.0f \"%@\"]", set, songAt(set)]];
    }
    NSString *art = modCover ? @"mod cover"
        : (picture.image && frameShown(picture) ? (SGIsMarkedCover(picture.image) ? @"mod picture" : @"spotify picture") : @"placeholder");
    return [NSString stringWithFormat:@"%@ | %@", [texts componentsJoinedByString:@" "], art];
}

// The minimized pill, for the frame log: its title and its cover (none, or the picture's size, marked when a cover of the
// mod's). "" when it is not on the screen.
NSString *SGRNowPlayingPillNow(void) {
    SGRMiniPlayer *mini = sg_mini;
    if (!mini.window || mini.hidden || mini.alpha < 0.01) return @"";
    for (UIView *v = mini; v; v = v.superview)
        if (v.hidden || v.alpha < 0.01) return @"";
    UIImage *cover = mini.cover.image;
    // An icon instead of a cover (a symbol, or a picture too small to be a cover) is called out: the pill once showed the
    // Connect button's headphones (2 December).
    BOOL icon = cover && (cover.isSymbolImage || MIN(cover.size.width, cover.size.height) < 40);
    NSString *art = cover ? [NSString stringWithFormat:@"%.0fx%.0f%@%@", cover.size.width, cover.size.height, SGIsMarkedCover(cover) ? @" mod" : @"",
                                                       icon ? @" ICON NOT A COVER" : @""]
                          : @"no cover";
    return [NSString stringWithFormat:@" || pill: \"%@\" %@", mini.title.text ?: @"", art];
}

// The player opened as the pill's tap opens it, whichever way the bar is (whole or minimized), for the test runner.
void SGRNowPlayingOpenPlayer(void) {
    openPlayer();
}
