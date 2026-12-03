#import <math.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Shared/Player/PlayerState.h"
#import "PlayerTrace.h"
#import "SGRSpectrum.h"

BOOL SGRTraceEnabled(void) {
    static BOOL enabled;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ enabled = SGFlag(SGRKeyPlayerTrace, YES); });
    return enabled;
}

#pragma mark - The recorder

enum { kBins = 240 };
const NSUInteger SGRTraceBins = kBins;
// Songs remembered, the latest kept; a song's slices are a few kilobytes.
static const NSUInteger kSongsKept = 24;
// Readings a second while a song plays. The spectrum analyses about 47 times a second; a few of them are enough
// for a bar that stands for over a second of song.
static const NSTimeInterval kReadEvery = 0.125;
// The loudness of a reading in dB, summed over the bands, mapped from this range onto 0 to 1.
static const float kQuietDB = -54, kLoudDB = -10;

typedef struct {
    float sum[kBins];
    uint16_t count[kBins];
} SGRTraceSong;

static NSMutableDictionary<NSString *, NSMutableData *> *sg_songs;
static NSMutableArray<NSString *> *sg_order;
static uint64_t sg_lastGeneration, sg_writes;

static SGRTraceSong *songFor(NSString *uri, BOOL create) {
    if (!uri.length) return NULL;
    if (!sg_songs) {
        sg_songs = [NSMutableDictionary dictionary];
        sg_order = [NSMutableArray array];
    }
    NSMutableData *data = sg_songs[uri];
    if (!data && create) {
        data = [NSMutableData dataWithLength:sizeof(SGRTraceSong)];
        sg_songs[uri] = data;
        [sg_order addObject:uri];
        while (sg_order.count > kSongsKept) {
            [sg_songs removeObjectForKey:sg_order.firstObject];
            [sg_order removeObjectAtIndex:0];
        }
    }
    return data ? (SGRTraceSong *)data.mutableBytes : NULL;
}

static NSString *currentURI(SPTPlayerState *state) {
    return SGURIString(state.track.URI);
}

// The loudness of the spectrum's last analysis, 0 to 1; NO when there has been no new one since the last reading.
static BOOL loudness(float *value) {
    float levels[SGRSpectrumBands];
    uint64_t generation = SGRSpectrumRead(levels);
    if (generation == sg_lastGeneration) return NO;
    sg_lastGeneration = generation;
    double power = 0;
    for (int band = 0; band < SGRSpectrumBands; band++) power += pow(10, levels[band] / 10.0);
    float db = (float)(10 * log10(power + 1e-12));
    *value = fminf(1, fmaxf(0, (db - kQuietDB) / (kLoudDB - kQuietDB)));
    return YES;
}

void SGRTraceRecordNow(void) {
    SPTPlayerState *state = SGPlayerState();
    if (!state || state.isPaused || !state.isPlaying || state.duration <= 0) return;
    NSString *uri = currentURI(state);
    if (!uri.length) return;
    float value = 0;
    if (!loudness(&value)) return;
    double share = state.position / state.duration;
    if (!(share >= 0 && share < 1)) return;
    SGRTraceSong *song = songFor(uri, YES);
    NSUInteger bin = MIN((NSUInteger)(share * kBins), (NSUInteger)kBins - 1);
    if (song->count[bin] == UINT16_MAX) return;
    song->sum[bin] += value;
    song->count[bin]++;
    sg_writes++;
}

NSArray<NSNumber *> *SGRTraceRecorded(NSString *trackURI) {
    SGRTraceSong *song = songFor(trackURI, NO);
    NSMutableArray<NSNumber *> *values = [NSMutableArray arrayWithCapacity:kBins];
    for (NSUInteger i = 0; i < kBins; i++) [values addObject:@(song && song->count[i] ? song->sum[i] / song->count[i] : -1)];
    return values;
}

@interface SGRTraceRecorder : NSObject <SGPlayerStateObserver>
@end

@implementation SGRTraceRecorder {
    NSTimer *_timer;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    BOOL playing = state && state.isPlaying && !state.isPaused;
    if (playing == (_timer != nil)) return;
    if (playing) {
        _timer = [NSTimer timerWithTimeInterval:kReadEvery repeats:YES block:^(NSTimer *timer) { SGRTraceRecordNow(); }];
        _timer.tolerance = kReadEvery / 2;
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    } else {
        [_timer invalidate];
        _timer = nil;
    }
    // The spectrum runs only while something reads it: here, only while a song plays.
    SGRSpectrumSetReading(self, playing);
}
@end

static SGRTraceRecorder *sg_recorder;

void SGRTraceStart(void) {
    if (sg_recorder || !SGRTraceEnabled()) return;
    sg_recorder = [SGRTraceRecorder new];
    SGAddPlayerStateObserver(sg_recorder);
    SGLog(@"redesign player: the trace records the loudness of what plays");
}

#pragma mark - The view

// Bars every 4pt, 2pt wide; the quietest is 3pt tall and the loudest the view's height.
static const CGFloat kStep = 4, kBarWidth = 2, kQuietest = 3, kDot = 2, kPlayheadWidth = 3;
// How much of the scale a song's loudness is drawn over, under its loudest slice so far: quieter than that, the
// quietest bar.
static const float kSpan = 0.6f, kLoudestAtLeast = 0.35f;

@implementation SGRTraceView {
    CAShapeLayer *_heard, *_coming, *_playhead;
    float _levels[kBins];
    NSUInteger _levelCount;
    NSArray<NSNumber *> *_barHeights;
    NSUInteger _heardBars, _comingDots;
    CGRect _playheadFrame;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = NO;
    self.accessibilityElementsHidden = YES;
    _heard = [CAShapeLayer layer];
    _heard.fillColor = [UIColor colorWithWhite:1 alpha:0.92].CGColor;
    _coming = [CAShapeLayer layer];
    _coming.fillColor = [UIColor colorWithWhite:1 alpha:SGRIncreaseContrast() ? 0.45 : 0.28].CGColor;
    _playhead = [CAShapeLayer layer];
    _playhead.fillColor = SGRChosenInk().CGColor;
    for (CAShapeLayer *layer in @[_coming, _heard, _playhead]) {
        layer.actions = @{@"path": NSNull.null, @"position": NSNull.null, @"bounds": NSNull.null};
        [self.layer addSublayer:layer];
    }
    for (NSUInteger i = 0; i < kBins; i++) _levels[i] = -1;
    return self;
}

- (void)setProgress:(CGFloat)progress {
    progress = isfinite(progress) ? MIN(1, MAX(0, progress)) : 0;
    if (fabs(progress - _progress) < 0.0005) return;
    _progress = progress;
    [self setNeedsLayout];
}

- (void)setLevels:(const float *)levels count:(NSUInteger)count {
    count = MIN(count, (NSUInteger)kBins);
    if (count == _levelCount && (!count || !memcmp(levels, _levels, count * sizeof(float)))) return;
    if (count) memcpy(_levels, levels, count * sizeof(float));
    _levelCount = count;
    [self setNeedsLayout];
}

- (NSUInteger)heardBars { return _heardBars; }
- (NSUInteger)comingDots { return _comingDots; }
- (NSArray<NSNumber *> *)barHeights { return _barHeights ?: @[]; }
- (CGRect)playheadFrame { return _playheadFrame; }

// A bar's loudness: the slices it stands for that were heard, averaged; below 0 where none was.
- (float)levelForBar:(NSUInteger)bar of:(NSUInteger)bars {
    if (!_levelCount || !bars) return -1;
    NSUInteger from = bar * _levelCount / bars, to = MAX(from + 1, (bar + 1) * _levelCount / bars);
    float sum = 0;
    NSUInteger heard = 0;
    for (NSUInteger i = from; i < MIN(to, _levelCount); i++) {
        if (_levels[i] < 0) continue;
        sum += _levels[i];
        heard++;
    }
    return heard ? sum / heard : -1;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    CGFloat width = bounds.size.width, height = bounds.size.height, mid = CGRectGetMidY(bounds);
    for (CAShapeLayer *layer in @[_coming, _heard, _playhead]) layer.frame = bounds;
    if (width < kStep * 4 || height < kQuietest) return;

    NSUInteger bars = (NSUInteger)floor((width + kStep - kBarWidth) / kStep);
    CGFloat head = round(width * _progress);
    float loudest = kLoudestAtLeast;
    for (NSUInteger i = 0; i < _levelCount; i++) loudest = fmaxf(loudest, _levels[i]);
    float floorLevel = loudest - kSpan;

    UIBezierPath *heard = [UIBezierPath bezierPath], *coming = [UIBezierPath bezierPath];
    NSMutableArray<NSNumber *> *heights = [NSMutableArray array];
    NSUInteger heardBars = 0, comingDots = 0;
    for (NSUInteger i = 0; i < bars; i++) {
        CGFloat x = i * kStep;
        if (x + kBarWidth <= head - kPlayheadWidth) {
            float level = [self levelForBar:i of:bars];
            float share = level < 0 ? 0 : fminf(1, fmaxf(0, (level - floorLevel) / kSpan));
            CGFloat h = round(kQuietest + (height - kQuietest) * share * share);
            [heard appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, mid - h / 2, kBarWidth, h) cornerRadius:kBarWidth / 2]];
            [heights addObject:@(h)];
            heardBars++;
        } else if (x >= head + kPlayheadWidth) {
            [coming appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x, mid - kDot / 2, kDot, kDot)]];
            comingDots++;
        }
    }
    CGRect playhead = CGRectMake(MIN(MAX(0, head - kPlayheadWidth / 2), width - kPlayheadWidth), 0, kPlayheadWidth, height);
    _heard.path = heard.CGPath;
    _coming.path = coming.CGPath;
    _playhead.path = [UIBezierPath bezierPathWithRoundedRect:playhead cornerRadius:kPlayheadWidth / 2].CGPath;
    _barHeights = heights;
    _heardBars = heardBars;
    _comingDots = comingDots;
    _playheadFrame = playhead;
}
@end

#pragma mark - On the slider

static char kTraceKey, kWritesKey, kURIKey;
// The trace's height, centred on the slider's track.
static const CGFloat kTraceHeight = 26;

static SGRTraceView *traceOf(UISlider *slider, BOOL create) {
    SGRTraceView *trace = objc_getAssociatedObject(slider, &kTraceKey);
    if (!trace && create) {
        trace = [[SGRTraceView alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(slider, &kTraceKey, trace, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return trace;
}

void SGRTraceStyleSlider(UISlider *slider, BOOL held) {
    if (!slider) return;
    BOOL drawn = SGRTraceEnabled() && !held;
    UIColor *minimum = drawn ? UIColor.clearColor : UIColor.whiteColor;
    UIColor *maximum = drawn ? UIColor.clearColor : [UIColor colorWithWhite:1 alpha:0.24];
    UIColor *thumb = held ? UIColor.whiteColor : UIColor.clearColor;
    if (![slider.minimumTrackTintColor isEqual:minimum]) slider.minimumTrackTintColor = minimum;
    if (![slider.maximumTrackTintColor isEqual:maximum]) slider.maximumTrackTintColor = maximum;
    if (![slider.thumbTintColor isEqual:thumb]) slider.thumbTintColor = thumb;
    if (!SGRTraceEnabled()) return;
    SGRTraceView *trace = traceOf(slider, YES);
    if (trace.superview != slider) {
        [slider insertSubview:trace atIndex:0];
        SGRTraceFollowSlider(slider);
        static dispatch_once_t once;
        dispatch_once(&once, ^{ SGLog(@"redesign player: the trace drawn over the progress bar at %@", NSStringFromCGRect(trace.frame)); });
    }
    CGFloat alpha = drawn ? 1 : 0;
    if (trace.alpha != alpha) SGRAnimate(SGRMotionFade, ^{ trace.alpha = alpha; }, nil);
}

void SGRTraceFollowSlider(UISlider *slider) {
    SGRTraceView *trace = traceOf(slider, NO);
    if (!trace || trace.superview != slider) return;
    CGRect bounds = slider.bounds;
    CGRect track = [slider trackRectForBounds:bounds];
    CGRect frame = CGRectMake(CGRectGetMinX(track), round(CGRectGetMidY(track) - kTraceHeight / 2), CGRectGetWidth(track), kTraceHeight);
    if (!CGRectEqualToRect(trace.frame, frame)) trace.frame = frame;
    float span = slider.maximumValue - slider.minimumValue;
    trace.progress = span > 0 ? (slider.value - slider.minimumValue) / span : 0;

    NSString *uri = currentURI(SGPlayerState());
    NSNumber *writes = objc_getAssociatedObject(trace, &kWritesKey);
    NSString *shown = objc_getAssociatedObject(trace, &kURIKey);
    if (writes && writes.unsignedLongLongValue == sg_writes && (shown == uri || [shown isEqualToString:uri])) return;
    objc_setAssociatedObject(trace, &kWritesKey, @(sg_writes), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(trace, &kURIKey, uri, OBJC_ASSOCIATION_COPY_NONATOMIC);
    float levels[kBins];
    SGRTraceSong *song = songFor(uri, NO);
    for (NSUInteger i = 0; i < kBins; i++) levels[i] = song && song->count[i] ? song->sum[i] / song->count[i] : -1;
    [trace setLevels:levels count:kBins];
}
