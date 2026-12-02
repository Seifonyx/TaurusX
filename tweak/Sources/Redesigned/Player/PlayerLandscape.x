#import <dlfcn.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Player/PlayerState.h"
#import "Player.h"

static const CGFloat kSide = 32, kCoverGap = 16, kControlSide = 44, kColumnShare = 0.38;
static const NSTimeInterval kLandscapeRest = 4;

static UIWindow *sg_window;
static BOOL sg_shut;

FOUNDATION_EXPORT id SGLandscapeRegisteredPlayer(void) __attribute__((weak_import));
FOUNDATION_EXPORT NSInteger SGKaraokePositionMs(void) __attribute__((weak_import));
FOUNDATION_EXPORT void SGKaraokeSeek(NSInteger positionMs) __attribute__((weak_import));

@interface SGRLandscapeLyricsController : UIViewController <SGPlayerStateObserver, UIGestureRecognizerDelegate>
@end

static __weak SGRLandscapeLyricsController *sg_activeController;

static NSInteger SGLandscapeCurrentPositionMs(void) {
    if (SGKaraokePositionMs) {
        return SGKaraokePositionMs();
    }
    NSInteger (*fn)(void) = (NSInteger (*)(void))dlsym(RTLD_DEFAULT, "SGKaraokePositionMs");
    return fn ? fn() : 0;
}

static void SGLandscapeSeekToMs(NSInteger ms) {
    if (ms < 0) ms = 0;
    if (SGKaraokeSeek) {
        SGKaraokeSeek(ms);
        return;
    }
    void (*fn)(NSInteger) = (void (*)(NSInteger))dlsym(RTLD_DEFAULT, "SGKaraokeSeek");
    if (fn) {
        fn(ms);
    }
}

static double SGLandscapeTrackDurationSeconds(SPTPlayerState *state) {
    if (!state) return 0;
    @try {
        if ([state respondsToSelector:@selector(duration)]) {
            double dur = state.duration;
            if (dur > 0) {
                return dur > 10000.0 ? (dur / 1000.0) : dur;
            }
        }
    } @catch (__unused NSException *ex) {}
    return 0;
}

static NSString *SGLandscapeFormatSeconds(NSTimeInterval seconds) {
    if (isnan(seconds) || isinf(seconds) || seconds < 0) seconds = 0;
    NSInteger total = (NSInteger)llround(seconds);
    NSInteger mins = total / 60;
    NSInteger secs = total % 60;
    return [NSString stringWithFormat:@"%ld:%02ld", (long)mins, (long)secs];
}

static NSString *SGLandscapeDynamicSourceName(void) {
    NSString *(*fn)(void) = (NSString *(*)(void))dlsym(RTLD_DEFAULT, "SGLyricsSourceName");
    return fn ? fn() : nil;
}

static NSNotificationName SGLandscapeOptionalNotification(const char *symbolName, NSNotificationName fallback) {
    NSNotificationName __unsafe_unretained *sym = (NSNotificationName __unsafe_unretained *)dlsym(RTLD_DEFAULT, symbolName);
    if (sym && *sym) return *sym;
    return fallback;
}

static BOOL SGPlayerLandscapeMotionAllowed(void) {
    if (UIAccessibilityIsReduceMotionEnabled() || NSProcessInfo.processInfo.isLowPowerModeEnabled) {
        return NO;
    }
    if (SGRPlayerBackground() == SGRPlayerBackgroundAnimated) {
        return YES;
    }
    return SGMotionAppleMusicOn();
}

static NSString *SGRLandscapeAttributionText(void) {
    NSString *source = SGLandscapeDynamicSourceName();
    if (source.length > 0) {
        return [@"Lyrics from " stringByAppendingString:source];
    }
    return @"Lyrics from BiniLyrics";
}

static UIWindowScene *SGActiveWindowScene(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class]) {
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            if (windowScene.activationState == UISceneActivationStateForegroundActive ||
                windowScene.activationState == UISceneActivationStateForegroundInactive) {
                return windowScene;
            }
        }
    }
    return nil;
}

static void SGApplyLandscapeSceneOrientation(BOOL landscape) {
    UIWindowScene *scene = SGActiveWindowScene();
    if (!scene) return;
    if (@available(iOS 16.0, *)) {
        UIInterfaceOrientationMask mask = landscape ? UIInterfaceOrientationMaskLandscape : UIInterfaceOrientationMaskPortrait;
        UIWindowSceneGeometryPreferencesIOS *prefs = [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:mask];
        [scene requestGeometryUpdateWithPreferences:prefs errorHandler:^(NSError * _Nonnull error) {
            (void)error;
        }];
    }
    for (UIWindow *window in scene.windows) {
        [window.rootViewController setNeedsUpdateOfSupportedInterfaceOrientations];
    }
}

static void SGCollectPlayerCandidates(id obj, NSMutableArray *out, NSMutableSet *seen) {
    if (!obj || obj == NSNull.null) return;
    NSValue *key = [NSValue valueWithPointer:(__bridge const void *)obj];
    if ([seen containsObject:key]) return;
    [seen addObject:key];
    [out addObject:obj];

    for (NSString *name in @[@"player", @"playbackController", @"playerController", @"currentPlayer", @"sharedPlayer"]) {
        SEL sel = NSSelectorFromString(name);
        if (sel && [obj respondsToSelector:sel]) {
            @try {
                id val = ((id (*)(id, SEL))objc_msgSend)(obj, sel);
                if (val && val != obj) {
                    NSValue *vKey = [NSValue valueWithPointer:(__bridge const void *)val];
                    if (![seen containsObject:vKey]) {
                        [seen addObject:vKey];
                        [out addObject:val];
                    }
                }
            } @catch (__unused NSException *ex) {}
        }
    }
}

static NSArray *SGLandscapePlayerCandidates(SPTPlayerState *state) {
    NSMutableArray *list = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];

    if (SGLandscapeRegisteredPlayer) {
        SGCollectPlayerCandidates(SGLandscapeRegisteredPlayer(), list, seen);
    }
    SGCollectPlayerCandidates(state, list, seen);

    for (NSString *clsName in @[@"SPTPlayer", @"SPTPlayerImpl", @"SPTEsperantoPlayer"]) {
        Class cls = objc_getClass(clsName.UTF8String);
        if (!cls) continue;
        for (NSString *fName in @[@"sharedInstance", @"defaultInstance", @"sharedPlayer"]) {
            SEL fSel = NSSelectorFromString(fName);
            if (fSel && [cls respondsToSelector:fSel]) {
                @try {
                    id inst = ((id (*)(Class, SEL))objc_msgSend)(cls, fSel);
                    SGCollectPlayerCandidates(inst, list, seen);
                } @catch (__unused NSException *ex) {}
            }
        }
    }
    return list;
}

static BOOL SGLandscapeInvokeNoArg(id target, NSString *selectorName) {
    SEL sel = NSSelectorFromString(selectorName);
    if (!sel || ![target respondsToSelector:sel]) return NO;
    @try {
        ((void (*)(id, SEL))objc_msgSend)(target, sel);
        return YES;
    } @catch (__unused NSException *ex) {
        return NO;
    }
}

static BOOL SGLandscapeInvokeWithNil(id target, NSString *selectorName) {
    SEL sel = NSSelectorFromString(selectorName);
    if (!sel || ![target respondsToSelector:sel]) return NO;
    @try {
        ((void (*)(id, SEL, id))objc_msgSend)(target, sel, nil);
        return YES;
    } @catch (__unused NSException *ex) {
        return NO;
    }
}

static BOOL SGLandscapeInvokeBool(id target, NSString *selectorName, BOOL value) {
    SEL sel = NSSelectorFromString(selectorName);
    if (!sel || ![target respondsToSelector:sel]) return NO;
    @try {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(target, sel, value);
        return YES;
    } @catch (__unused NSException *ex) {
        return NO;
    }
}

static void SGLandscapeSkipPrevious(void) {
    for (id player in SGLandscapePlayerCandidates(SGPlayerState())) {
        if (SGLandscapeInvokeWithNil(player, @"skipToPreviousTrackWithOptions:") ||
            SGLandscapeInvokeNoArg(player, @"skipToPreviousTrack") ||
            SGLandscapeInvokeNoArg(player, @"previousTrack") ||
            SGLandscapeInvokeNoArg(player, @"skipPrevious")) {
            return;
        }
    }
}

static void SGLandscapeTogglePlayPause(void) {
    SPTPlayerState *state = SGPlayerState();
    BOOL paused = state ? state.isPaused : NO;
    for (id player in SGLandscapePlayerCandidates(state)) {
        if (paused) {
            if (SGLandscapeInvokeWithNil(player, @"resume:") ||
                SGLandscapeInvokeNoArg(player, @"resume") ||
                SGLandscapeInvokeWithNil(player, @"play:") ||
                SGLandscapeInvokeNoArg(player, @"play") ||
                SGLandscapeInvokeBool(player, @"setPaused:", NO)) {
                return;
            }
        } else {
            if (SGLandscapeInvokeWithNil(player, @"pause:") ||
                SGLandscapeInvokeNoArg(player, @"pause") ||
                SGLandscapeInvokeBool(player, @"setPaused:", YES)) {
                return;
            }
        }
    }
}

static void SGLandscapeSkipNext(void) {
    for (id player in SGLandscapePlayerCandidates(SGPlayerState())) {
        if (SGLandscapeInvokeNoArg(player, @"skipToNextTrack") ||
            SGLandscapeInvokeWithNil(player, @"skipToNextTrackWithOptions:") ||
            SGLandscapeInvokeNoArg(player, @"nextTrack") ||
            SGLandscapeInvokeNoArg(player, @"skipNext")) {
            return;
        }
    }
}

static BOOL SGLandscapeCurrentShuffle(SPTPlayerState *state) {
    id options = [state respondsToSelector:@selector(options)] ? [state valueForKey:@"options"] : nil;
    if (options && [options respondsToSelector:@selector(shufflingContext)]) {
        return [[options valueForKey:@"shufflingContext"] boolValue];
    }
    return NO;
}

static void SGLandscapeSetShuffle(BOOL enabled) {
    for (id player in SGLandscapePlayerCandidates(SGPlayerState())) {
        if (SGLandscapeInvokeBool(player, @"setShufflingContext:", enabled) ||
            SGLandscapeInvokeBool(player, @"setShuffle:", enabled)) {
            return;
        }
    }
}

void SGRPlayerShowLandscape(BOOL show) {
    if (show) {
        if (!SGEnabled(SGRKeyLandscapeLyrics)) return;
        sg_shut = NO;
        UIWindowScene *scene = SGActiveWindowScene();
        if (!scene) return;
        if (!sg_window) {
            sg_window = [[UIWindow alloc] initWithWindowScene:scene];
            sg_window.windowLevel = UIWindowLevelStatusBar + 1;
            sg_window.backgroundColor = UIColor.blackColor;
        } else {
            sg_window.windowScene = scene;
        }
        SGRLandscapeLyricsController *controller = sg_activeController;
        if (!controller) {
            controller = [SGRLandscapeLyricsController new];
            sg_activeController = controller;
        }
        sg_window.rootViewController = controller;
        sg_window.hidden = NO;
        [sg_window makeKeyAndVisible];
        SGApplyLandscapeSceneOrientation(YES);
    } else {
        sg_shut = YES;
        UIWindow *closing = sg_window;
        sg_window = nil;
        sg_activeController = nil;
        if (closing) {
            [closing.rootViewController dismissViewControllerAnimated:NO completion:nil];
            closing.hidden = YES;
            closing.rootViewController = nil;
        }
        SGApplyLandscapeSceneOrientation(NO);
    }
}

void SGRPlayerLyricsOrientationChanged(void) {
    BOOL allowed = SGEnabled(SGRKeyLandscapeLyrics);
    if (!allowed) {
        if (sg_window || sg_activeController) {
            SGRPlayerShowLandscape(NO);
        } else {
            SGApplyLandscapeSceneOrientation(NO);
        }
        return;
    }
    SGRLandscapeLyricsController *controller = sg_activeController;
    if (controller && controller.isViewLoaded) {
        [controller performSelector:@selector(refreshMotionArtAnimated:) withObject:@YES];
        [controller.view setNeedsLayout];
    }
    if (sg_window && !sg_shut) {
        SGApplyLandscapeSceneOrientation(YES);
    }
}

#pragma mark - the screen

@implementation SGRLandscapeLyricsController {
    SGRArtworkField *_field;
    UIView *_motionPreview;
    UIView *_scrim;
    UIImageView *_cover;
    SGMarqueeLabel *_title, *_artist;
    UIButton *_shuffle;
    UIStackView *_controls;
    UIButton *_play, *_close;
    UISlider *_scrubber;
    UILabel *_elapsedLabel, *_remainingLabel;
    NSTimer *_scrubTimer;
    BOOL _scrubbing;
    UIView *_stage;
    SGRKaraokeView *_lyrics;
    UILabel *_attribution;
    NSTimer *_rest;
    UITapGestureRecognizer *_hide;
    UIView *_shield;
    BOOL _localShuffleFallback;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    if (!SGEnabled(SGRKeyLandscapeLyrics)) {
        return UIInterfaceOrientationMaskPortrait;
    }
    return sg_window.rootViewController == self ? UIInterfaceOrientationMaskLandscape : UIInterfaceOrientationMaskPortrait;
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    return YES;
}

static UIButton *controlButton(NSString *symbol, CGFloat size, NSString *label, SEL action, id target) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightBold]]
            forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor;
    button.accessibilityLabel = label;
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [button.widthAnchor constraintEqualToConstant:kControlSide].active = YES;
    [button.heightAnchor constraintEqualToConstant:kControlSide].active = YES;
    return button;
}

static UILabel *timeLabel(void) {
    UILabel *label = [UILabel new];
    label.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
    label.textColor = [UIColor colorWithWhite:1 alpha:0.58];
    label.text = @"0:00";
    return label;
}

- (void)updatePlayButtonPaused:(BOOL)paused {
    NSString *symbol = paused ? @"play.fill" : @"pause.fill";
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:30 weight:UIImageSymbolWeightBold];
    UIImage *image = [UIImage systemImageNamed:symbol withConfiguration:config];
    [_play setImage:image forState:UIControlStateNormal];
    _play.accessibilityLabel = paused ? @"Play" : @"Pause";
}

- (void)refreshShuffleAppearance {
    BOOL shuffled = SGLandscapeCurrentShuffle(SGPlayerState()) || _localShuffleFallback;
    _shuffle.tintColor = shuffled ? [UIColor colorWithRed:0.12 green:0.84 blue:0.38 alpha:1.0]
                                  : [UIColor colorWithWhite:1 alpha:0.78];
}

- (void)toggleShuffle {
    [self startRestTimerIfNeeded];
    BOOL current = SGLandscapeCurrentShuffle(SGPlayerState()) || _localShuffleFallback;
    BOOL nextShuffle = !current;
    _localShuffleFallback = nextShuffle;
    SGLandscapeSetShuffle(nextShuffle);
    [self refreshShuffleAppearance];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self refreshShuffleAppearance];
    });
}

- (void)syncScrubberFromPlayer {
    if (_scrubbing) return;
    double durationSec = SGLandscapeTrackDurationSeconds(SGPlayerState());
    NSInteger posMs = SGLandscapeCurrentPositionMs();
    double elapsedSec = posMs > 0 ? (posMs / 1000.0) : 0.0;
    if (durationSec > 0) {
        elapsedSec = MIN(elapsedSec, durationSec);
        double remainingSec = MAX(0.0, durationSec - elapsedSec);
        _scrubber.enabled = YES;
        _scrubber.value = (float)(elapsedSec / durationSec);
        _elapsedLabel.text = SGLandscapeFormatSeconds(elapsedSec);
        _remainingLabel.text = [NSString stringWithFormat:@"-%@", SGLandscapeFormatSeconds(remainingSec)];
    } else {
        _scrubber.enabled = NO;
        _scrubber.value = 0.0f;
        _elapsedLabel.text = @"0:00";
        _remainingLabel.text = @"0:00";
    }
}

- (void)scrubberTouchDown:(UISlider *)sender {
    (void)sender;
    _scrubbing = YES;
    [_rest invalidate];
    _rest = nil;
}

- (void)scrubberValueChanged:(UISlider *)sender {
    double durationSec = SGLandscapeTrackDurationSeconds(SGPlayerState());
    if (durationSec <= 0) return;
    double elapsedSec = sender.value * durationSec;
    double remainingSec = MAX(0.0, durationSec - elapsedSec);
    _elapsedLabel.text = SGLandscapeFormatSeconds(elapsedSec);
    _remainingLabel.text = [NSString stringWithFormat:@"-%@", SGLandscapeFormatSeconds(remainingSec)];
}

- (void)scrubberTouchEnded:(UISlider *)sender {
    double durationSec = SGLandscapeTrackDurationSeconds(SGPlayerState());
    if (durationSec > 0) {
        NSInteger targetMs = (NSInteger)llround(sender.value * durationSec * 1000.0);
        SGLandscapeSeekToMs(targetMs);
    }
    _scrubbing = NO;
    [self startRestTimerIfNeeded];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self syncScrubberFromPlayer];
    });
}

- (void)applyFonts {
    _title.font = SGRFont(UIFontTextStyleTitle3, UIFontWeightBold, UIContentSizeCategoryExtraExtraExtraLarge);
    _artist.font = SGRFont(UIFontTextStyleCallout, UIFontWeightRegular, UIContentSizeCategoryExtraExtraExtraLarge);
    _attribution.font = SGRFont(UIFontTextStyleFootnote, UIFontWeightMedium, UIContentSizeCategoryExtraExtraExtraLarge);
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self applyFonts];
    [self.view setNeedsLayout];
}

- (void)refreshMotionArtAnimated:(BOOL)animated {
    BOOL wantAnimated = SGPlayerLandscapeMotionAllowed();
    __weak SGRLandscapeLyricsController *weakSelf = self;
    void (^arrived)(void) = !self.view.window ? nil : ^{
        SGRLandscapeLyricsController *strongSelf = weakSelf;
        if (strongSelf && strongSelf.view.window) [strongSelf refreshMotionArtAnimated:YES];
    };
    void (^apply)(void) = ^{
        [self->_motionPreview removeFromSuperview];
        self->_motionPreview = wantAnimated ? SGRPlayerMotionPreview(arrived) : nil;
        if (self->_motionPreview) {
            self->_motionPreview.frame = self.view.bounds;
            [self.view insertSubview:self->_motionPreview aboveSubview:self->_field];
        }
        [self.view bringSubviewToFront:self->_scrim];
        [self.view bringSubviewToFront:self->_cover];
        [self.view bringSubviewToFront:self->_title];
        [self.view bringSubviewToFront:self->_artist];
        [self.view bringSubviewToFront:self->_shuffle];
        [self.view bringSubviewToFront:self->_controls];
        [self.view bringSubviewToFront:self->_scrubber];
        [self.view bringSubviewToFront:self->_elapsedLabel];
        [self.view bringSubviewToFront:self->_remainingLabel];
        [self.view bringSubviewToFront:self->_stage];
        [self.view bringSubviewToFront:self->_attribution];
        [self.view bringSubviewToFront:self->_close];
        self->_field.motionHeld = SGPlayerState().isPaused || self->_motionPreview != nil;
    };
    if (animated && self.view.window) {
        [UIView transitionWithView:self.view duration:SGRCrossfade options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowAnimatedContent animations:apply completion:nil];
    } else {
        apply();
    }
    [self.view setNeedsLayout];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;

    _field = [[SGRArtworkField alloc] initWithFrame:self.view.bounds];
    _field.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _field.showsBackdrop = YES;
    _field.fluid = YES;
    NSString *identity = nil;
    UIImage *art = SGRNowPlayingArtwork(NULL, &identity);
    if (art) [_field setArtwork:art identity:identity animated:NO];
    [self.view addSubview:_field];

    _scrim = [UIView new];
    _scrim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.32];
    _scrim.userInteractionEnabled = NO;
    [self.view addSubview:_scrim];

    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _cover.layer.cornerRadius = SGRRadiusArtwork;
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    _cover.image = art;
    [self.view addSubview:_cover];

    _title = [SGMarqueeLabel new];
    _title.textColor = UIColor.whiteColor;
    _artist = [SGMarqueeLabel new];
    _artist.textColor = [UIColor colorWithWhite:1 alpha:0.65];
    [self applyFonts];
    [self.view addSubview:_title];
    [self.view addSubview:_artist];

    _shuffle = controlButton(@"shuffle", 16, @"Shuffle", @selector(toggleShuffle), self);
    [self.view addSubview:_shuffle];

    _close = controlButton(@"arrow.down.right.and.arrow.up.left", 17, @"Exit full screen", @selector(turnBack), self);
    [self.view addSubview:_close];

    _play = controlButton(@"pause.fill", 30, @"Pause", @selector(togglePlay), self);
    _controls = [[UIStackView alloc] initWithArrangedSubviews:@[
        controlButton(@"backward.fill", 24, @"Previous track", @selector(prev), self),
        _play,
        controlButton(@"forward.fill", 24, @"Next track", @selector(next), self),
    ]];
    _controls.axis = UILayoutConstraintAxisHorizontal;
    _controls.distribution = UIStackViewDistributionEqualSpacing;
    _controls.alignment = UIStackViewAlignmentCenter;
    [self.view addSubview:_controls];

    _scrubber = [UISlider new];
    _scrubber.minimumValue = 0.0f;
    _scrubber.maximumValue = 1.0f;
    _scrubber.minimumTrackTintColor = UIColor.whiteColor;
    _scrubber.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.24];
    _scrubber.thumbTintColor = UIColor.whiteColor;
    [_scrubber addTarget:self action:@selector(scrubberTouchDown:) forControlEvents:UIControlEventTouchDown];
    [_scrubber addTarget:self action:@selector(scrubberValueChanged:) forControlEvents:UIControlEventValueChanged];
    [_scrubber addTarget:self action:@selector(scrubberTouchEnded:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [self.view addSubview:_scrubber];

    _elapsedLabel = timeLabel();
    _elapsedLabel.textAlignment = NSTextAlignmentLeft;
    [self.view addSubview:_elapsedLabel];

    _remainingLabel = timeLabel();
    _remainingLabel.textAlignment = NSTextAlignmentRight;
    [self.view addSubview:_remainingLabel];

    _stage = [UIView new];
    _stage.clipsToBounds = YES;
    [self.view addSubview:_stage];

    _lyrics = [SGRKaraokeView new];
    [_stage addSubview:_lyrics];

    _attribution = [UILabel new];
    _attribution.text = SGRLandscapeAttributionText();
    _attribution.textColor = [UIColor colorWithWhite:1 alpha:0.48];
    [self applyFonts];
    [self.view addSubview:_attribution];

    _hide = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)];
    _hide.delegate = self;
    _hide.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:_hide];

    _shield = [UIView new];
    _shield.backgroundColor = UIColor.clearColor;
    _shield.hidden = YES;
    [_shield addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(wake)]];
    [self.view addSubview:_shield];

    [self playerStateDidChange:SGPlayerState()];
    SGAddPlayerStateObserver(self);

    NSNotificationName artworkNote = SGLandscapeOptionalNotification("SGRArtworkDidChangeNotification", SGRNowPlayingArtworkDidChangeNotification);
    NSNotificationName lyricsNote = SGLandscapeOptionalNotification("SGRLyricsDidChangeNotification", @"spotifyglass.redesign.lyricsDidChange");
    NSNotificationName motionNote = SGLandscapeOptionalNotification("SGRMotionDidChangeNotification", @"spotifyglass.redesign.motionDidChange");

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(artworkChanged) name:artworkNote object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(lyricsChanged) name:lyricsNote object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(motionChanged) name:motionNote object:nil];
}

- (void)dealloc {
    [_rest invalidate];
    [_scrubTimer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self refreshMotionArtAnimated:NO];
    [self syncScrubberFromPlayer];
    [_scrubTimer invalidate];
    _scrubTimer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(syncScrubberFromPlayer) userInfo:nil repeats:YES];
    [self startRestTimerIfNeeded];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_rest invalidate];
    _rest = nil;
    [_scrubTimer invalidate];
    _scrubTimer = nil;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    if (CGRectIsEmpty(bounds)) return;

    _field.frame = bounds;
    _scrim.frame = bounds;
    if (_motionPreview) {
        _motionPreview.frame = bounds;
    }

    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat left = safe.left + kSide;
    CGFloat right = bounds.size.width - safe.right - kSide;
    CGFloat top = safe.top + 16;
    CGFloat bottom = bounds.size.height - safe.bottom - 16;
    CGFloat usableW = MAX(200, right - left);
    CGFloat usableH = MAX(160, bottom - top);

    CGFloat leftColW = floor(usableW * kColumnShare);
    CGFloat stageX = left + leftColW + kCoverGap;
    CGFloat stageW = MAX(140, right - stageX);

    CGFloat sliderH = 22;
    CGFloat timeH = 14;
    CGFloat bottomBlockH = sliderH + 4 + timeH;
    CGFloat maxCoverByH = usableH - 96 - bottomBlockH;
    CGFloat side = MAX(84, MIN(leftColW, MIN(maxCoverByH, 196)));
    CGFloat coverX = left + floor((leftColW - side) * 0.5);
    _cover.frame = CGRectMake(coverX, top, side, side);

    CGFloat metaY = CGRectGetMaxY(_cover.frame) + 10;
    CGFloat shuffleW = kControlSide;
    CGFloat metaW = MAX(80, leftColW - shuffleW - 8);
    _title.frame = CGRectMake(left, metaY, metaW, 22);
    _artist.frame = CGRectMake(left, CGRectGetMaxY(_title.frame) + 2, metaW, 18);
    _shuffle.frame = CGRectMake(left + leftColW - shuffleW, metaY, shuffleW, shuffleW);

    CGFloat ctrlW = MIN(leftColW, 184);
    CGFloat ctrlX = left + floor((leftColW - ctrlW) * 0.5);
    CGFloat ctrlY = MIN(bottom - bottomBlockH - 8 - kControlSide, CGRectGetMaxY(_artist.frame) + 8);
    _controls.frame = CGRectMake(ctrlX, ctrlY, ctrlW, kControlSide);

    CGFloat scrubY = CGRectGetMaxY(_controls.frame) + 6;
    _scrubber.frame = CGRectMake(left, scrubY, leftColW, sliderH);

    CGFloat timeY = CGRectGetMaxY(_scrubber.frame) + 2;
    CGFloat halfTimeW = floor((leftColW - 8) * 0.5);
    _elapsedLabel.frame = CGRectMake(left, timeY, halfTimeW, timeH);
    _remainingLabel.frame = CGRectMake(left + leftColW - halfTimeW, timeY, halfTimeW, timeH);

    _close.frame = CGRectMake(bounds.size.width - safe.right - 16 - kControlSide, safe.top + 10, kControlSide, kControlSide);

    CGFloat attrH = 18;
    _attribution.text = SGRLandscapeAttributionText();
    [_attribution sizeToFit];
    CGFloat attrW = MIN(stageW, CGRectGetWidth(_attribution.bounds));
    _attribution.frame = CGRectMake(stageX, bottom - attrH, attrW, attrH);

    CGFloat stageH = MAX(100, bottom - attrH - 10 - top);
    _stage.frame = CGRectMake(stageX, top, stageW, stageH);
    _lyrics.frame = _stage.bounds;

    _shield.frame = bounds;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSString *title = [state.track respondsToSelector:@selector(metadata)] ? [state.track valueForKeyPath:@"metadata.title"] : nil;
    if (!title && [state.track respondsToSelector:@selector(trackTitle)]) {
        title = [state.track valueForKey:@"trackTitle"];
    }
    NSString *artist = [state.track respondsToSelector:@selector(artistName)] ? [state.track valueForKey:@"artistName"] : nil;
    _title.text = title ?: @"";
    _artist.text = artist ?: @"";
    [self updatePlayButtonPaused:state.isPaused];
    [self refreshShuffleAppearance];
    [self syncScrubberFromPlayer];
    _field.motionHeld = state.isPaused || _motionPreview != nil;
}

- (void)artworkChanged {
    NSString *identity = nil;
    UIImage *art = SGRNowPlayingArtwork(NULL, &identity);
    if (art) {
        [_field setArtwork:art identity:identity animated:YES];
        _cover.image = art;
    }
    [self refreshMotionArtAnimated:YES];
}

- (void)lyricsChanged {
    _attribution.text = SGRLandscapeAttributionText();
    if ([_lyrics respondsToSelector:@selector(reloadLyrics)]) {
        ((void (*)(id, SEL))objc_msgSend)(_lyrics, @selector(reloadLyrics));
    }
    [_lyrics setNeedsLayout];
    [self.view setNeedsLayout];
}

- (void)motionChanged {
    [self refreshMotionArtAnimated:YES];
}

- (void)prev {
    [self startRestTimerIfNeeded];
    SGLandscapeSkipPrevious();
}

- (void)togglePlay {
    [self startRestTimerIfNeeded];
    SGLandscapeTogglePlayPause();
}

- (void)next {
    [self startRestTimerIfNeeded];
    SGLandscapeSkipNext();
}

- (void)turnBack {
    [_rest invalidate];
    _rest = nil;
    [_scrubTimer invalidate];
    _scrubTimer = nil;
    SGRPlayerShowLandscape(NO);
}

- (void)tap:(UITapGestureRecognizer *)sender {
    CGPoint pt = [sender locationInView:self.view];
    if (CGRectContainsPoint(_controls.frame, pt) ||
        CGRectContainsPoint(_shuffle.frame, pt) ||
        CGRectContainsPoint(_close.frame, pt) ||
        CGRectContainsPoint(CGRectInset(_scrubber.frame, 0, -10), pt)) {
        [self startRestTimerIfNeeded];
        return;
    }
    if (_shield.hidden) {
        [self restControls];
    } else {
        [self wake];
    }
}

- (void)startRestTimerIfNeeded {
    [_rest invalidate];
    _rest = nil;
    if (!SGFlag(SGRKeyLyricsLandscapeAutoHide, NO) || _scrubbing) return;
    _rest = [NSTimer scheduledTimerWithTimeInterval:kLandscapeRest target:self selector:@selector(restControls) userInfo:nil repeats:NO];
}

- (void)restControls {
    [_rest invalidate];
    _rest = nil;
    _shield.hidden = NO;
    [UIView animateWithDuration:SGRCrossfade animations:^{
        self->_cover.alpha = 0.0;
        self->_title.alpha = 0.0;
        self->_artist.alpha = 0.0;
        self->_shuffle.alpha = 0.0;
        self->_controls.alpha = 0.0;
        self->_scrubber.alpha = 0.0;
        self->_elapsedLabel.alpha = 0.0;
        self->_remainingLabel.alpha = 0.0;
        self->_close.alpha = 0.0;
    }];
}

- (void)wake {
    _shield.hidden = YES;
    [UIView animateWithDuration:SGRCrossfade animations:^{
        self->_cover.alpha = 1.0;
        self->_title.alpha = 1.0;
        self->_artist.alpha = 1.0;
        self->_shuffle.alpha = 1.0;
        self->_controls.alpha = 1.0;
        self->_scrubber.alpha = 1.0;
        self->_elapsedLabel.alpha = 1.0;
        self->_remainingLabel.alpha = 1.0;
        self->_close.alpha = 1.0;
    }];
    [self startRestTimerIfNeeded];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    #pragma unused(gestureRecognizer, otherGestureRecognizer)
    return YES;
}

@end