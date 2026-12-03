#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Player.h"
#import "PlayerLyricsPeek.h"

// The card's height, how much of it stays under the bottom edge, and its side margin.
static const CGFloat kHeight = 64, kUnder = 14, kMargin = 8, kRadius = 16, kPadding = 18;
// How long a pause between lines shows the note rather than the line just sung.
static const NSInteger kBreakMs = 2500;
static const NSTimeInterval kLineEvery = 0.4;

static char kPeekKey;
static __weak SGRLyricsPeek *sg_peek;
// Whether the bottom edge was free of Spotify's own card at the footer's last layout.
static BOOL sg_room = YES;

BOOL SGRLyricsPeekEnabled(void) {
    static BOOL enabled;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ enabled = SGFlag(SGRKeyPlayerLyricsPeek, YES); });
    return enabled;
}

NSString *SGRLyricsPeekLine(NSArray *lines, NSInteger positionMs) {
    if (!lines.count || SGKaraokeLinesTiming(lines) == SGKaraokeTimingNone) return nil;
    NSInteger index = SGKaraokeLeadLine(lines, positionMs);
    if (index < 0) return @"♪";
    SGKaraokeLine *current = lines[index];
    BOOL nextFarOff = index + 1 == (NSInteger)lines.count || ((SGKaraokeLine *)lines[index + 1]).start - positionMs > kBreakMs;
    if (positionMs > current.end + kBreakMs && nextFarOff) return @"♪";
    NSString *text = SGKaraokeLineText(current);
    return text.length ? text : @"♪";
}

@implementation SGRLyricsPeek {
    CAGradientLayer *_navy;
    NSTimer *_timer;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.layer.cornerRadius = kRadius;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.masksToBounds = YES;
    self.layer.borderWidth = 1;
    self.layer.borderColor = [SGRChosenInk() colorWithAlphaComponent:0.16].CGColor;
    _navy = [CAGradientLayer layer];
    _navy.colors = @[(id)[UIColor colorWithRed:0x15 / 255.0 green:0x26 / 255.0 blue:0x4F / 255.0 alpha:1].CGColor, (id)SGRDusk().CGColor];
    [self.layer insertSublayer:_navy atIndex:0];

    _titleLabel = [UILabel new];
    _titleLabel.text = @"Lyrics";
    _titleLabel.textColor = SGRPrimary();
    _titleLabel.font = [SGRDisplayFont(UIFontTextStyleHeadline, UIFontWeightBold, UIContentSizeCategoryExtraLarge) fontWithSize:17];
    _lineLabel = [UILabel new];
    _lineLabel.textColor = SGRChosenInk();
    _lineLabel.font = SGRFont(UIFontTextStyleFootnote, UIFontWeightMedium, UIContentSizeCategoryExtraLarge);
    _lineLabel.textAlignment = NSTextAlignmentRight;
    _lineLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    for (UILabel *label in @[_titleLabel, _lineLabel]) {
        label.userInteractionEnabled = NO;
        [self addSubview:label];
    }
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = @"Lyrics";
    self.accessibilityHint = @"Shows the lyrics";
    [self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    return self;
}

- (void)tapped {
    SGRPlayerToggleLyrics();
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    SGRAnimate(SGRMotionPress, ^{ self.transform = highlighted ? CGAffineTransformMakeScale(0.98, 0.98) : CGAffineTransformIdentity; }, nil);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _navy.frame = self.bounds;
    [CATransaction commit];
    // The text in the part above the bottom edge: kUnder of the card is off screen.
    CGFloat shown = self.bounds.size.height - kUnder, width = self.bounds.size.width;
    [_titleLabel sizeToFit];
    CGFloat titleWidth = ceil(_titleLabel.bounds.size.width);
    CGFloat middle = round(MIN(shown / 2, 26));
    _titleLabel.frame = CGRectMake(kPadding, round(middle - _titleLabel.font.lineHeight / 2), titleWidth, ceil(_titleLabel.font.lineHeight));
    CGFloat lineX = kPadding + titleWidth + 16;
    _lineLabel.frame = CGRectMake(lineX, round(middle - _lineLabel.font.lineHeight / 2), MAX(0, width - kPadding - lineX), ceil(_lineLabel.font.lineHeight));
}

- (void)showLine {
    NSString *track = SGKaraokePlayingTrack();
    NSString *line = track ? SGRLyricsPeekLine(SGKaraokeLinesForTrack(track), SGLyricsShiftedPositionMs(SGKaraokePositionMs(), track)) : nil;
    line = line ?: @"";
    if (![_lineLabel.text isEqualToString:line]) {
        _lineLabel.text = line;
        self.accessibilityValue = line.length && ![line isEqualToString:@"♪"] ? line : nil;
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self follow];
}

// The line is read while the card shows, a few times a second.
- (void)follow {
    BOOL showing = self.window && !self.hidden && self.alpha > 0.01;
    if (showing && !_timer) {
        __weak SGRLyricsPeek *weakSelf = self;
        _timer = [NSTimer timerWithTimeInterval:kLineEvery repeats:YES block:^(NSTimer *timer) { [weakSelf showLine]; }];
        _timer.tolerance = 0.1;
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
        [self showLine];
    } else if (!showing && _timer) {
        [_timer invalidate];
        _timer = nil;
    }
}

- (void)dealloc {
    [_timer invalidate];
}
@end

SGRLyricsPeek *SGRLyricsPeekIn(UIView *player) {
    return player ? objc_getAssociatedObject(player, &kPeekKey) : nil;
}

static BOOL wanted(void) {
    return SGRLyricsPeekEnabled() && SGRPlayerLyricsAvailable() && !SGRPlayerLyricsOpen();
}

static void show(SGRLyricsPeek *peek, BOOL shown) {
    CGFloat alpha = shown ? 1 : 0;
    peek.userInteractionEnabled = shown;
    peek.accessibilityElementsHidden = !shown;
    if (peek.alpha == alpha) {
        [peek follow];
        return;
    }
    BOOL animated = peek.window && !SGRPlayerIsTransitioning();
    void (^change)(void) = ^{ peek.alpha = alpha; };
    if (animated) SGRAnimate(SGRMotionFade, change, ^(BOOL finished) { [peek follow]; });
    else {
        change();
        [peek follow];
    }
    if (shown) [peek follow];
}

CGFloat SGRLyricsPeekPlace(UIView *player, BOOL room) {
    CGFloat height = player.bounds.size.height;
    if (!player || !SGRLyricsPeekEnabled()) return height;
    SGRLyricsPeek *peek = objc_getAssociatedObject(player, &kPeekKey);
    if (!peek) {
        peek = [[SGRLyricsPeek alloc] initWithFrame:CGRectZero];
        peek.alpha = 0;
        objc_setAssociatedObject(player, &kPeekKey, peek, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (peek.superview != player) [player addSubview:peek];
    sg_peek = peek;
    CGRect frame = CGRectMake(kMargin, height - kHeight + kUnder, MAX(0, player.bounds.size.width - kMargin * 2), kHeight);
    if (!CGRectEqualToRect(peek.frame, frame) && CGAffineTransformIsIdentity(peek.transform)) peek.frame = frame;
    sg_room = room;
    BOOL shown = room && wanted();
    show(peek, shown);
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"redesign player: lyrics card at %@, %@", NSStringFromCGRect(frame), shown ? @"shown" : @"hidden for now"); });
    return shown ? CGRectGetMinY(frame) : height;
}

void SGRLyricsPeekRefresh(void) {
    SGRLyricsPeek *peek = sg_peek;
    if (!peek.superview) return;
    // The footer lays the row out again, standing it clear of the card or letting it down.
    [peek.superview setNeedsLayout];
    show(peek, sg_room && wanted());
}
