#import "PlayerLyricsShift.h"
#import "Core/SGCore.h"
#import "Shared/Lyrics/LyricsShift.h"

static const CGFloat kHeight = 60, kSide = 16, kButton = 40;

static UIButton *capsule(NSString *symbolName, NSString *label) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    UIImage *glyph = [[UIImage systemImageNamed:symbolName withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]]
        imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    [button setImage:glyph forState:UIControlStateNormal];
    button.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    button.layer.cornerRadius = kButton / 2;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    button.accessibilityLabel = label;
    return button;
}

@implementation SGRLyricsShiftPanel {
    UILabel *_value;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _earlier = capsule(@"backward.fill", @"Lyrics earlier");
    _earlier.accessibilityHint = @"Each line comes a quarter of a second sooner";
    _later = capsule(@"forward.fill", @"Lyrics later");
    _later.accessibilityHint = @"Each line comes a quarter of a second later";
    [_earlier addTarget:self action:@selector(moveEarlier) forControlEvents:UIControlEventTouchUpInside];
    [_later addTarget:self action:@selector(moveLater) forControlEvents:UIControlEventTouchUpInside];
    _reset = [UIButton buttonWithType:UIButtonTypeCustom];
    _reset.accessibilityHint = @"Puts the lyrics back on time";
    [_reset addTarget:self action:@selector(putBack) forControlEvents:UIControlEventTouchUpInside];
    _value = [UILabel new];
    _value.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold];
    _value.textColor = UIColor.whiteColor;
    _value.textAlignment = NSTextAlignmentCenter;
    _value.userInteractionEnabled = NO;
    for (UIView *view in @[_earlier, _later, _reset, _value]) [self addSubview:view];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, y = (kHeight - kButton) / 2;
    CGFloat side = kButton * 1.6;
    _earlier.frame = CGRectMake(kSide, y, side, kButton);
    _later.frame = CGRectMake(width - kSide - side, y, side, kButton);
    CGFloat middle = CGRectGetMaxX(_earlier.frame) + 8;
    _reset.frame = CGRectMake(middle, y, MAX(0, CGRectGetMinX(_later.frame) - 8 - middle), kButton);
    _value.frame = _reset.frame;
}

- (void)setTrackID:(NSString *)trackID {
    _trackID = [trackID copy];
    [self show];
}

- (void)show {
    NSInteger ms = SGLyricsSongShiftMs(_trackID);
    NSString *text = SGLyricsShiftText(ms);
    _value.text = text;
    _value.textColor = [UIColor colorWithWhite:1 alpha:ms ? 1 : 0.65];
    BOOL song = _trackID.length > 0;
    _earlier.enabled = song && ms < SGLyricsShiftMostMs;
    _later.enabled = song && ms > -SGLyricsShiftMostMs;
    _reset.enabled = song && ms != 0;
    _earlier.alpha = _earlier.enabled ? 1 : 0.35;
    _later.alpha = _later.enabled ? 1 : 0.35;
    _reset.accessibilityLabel = [@"Lyrics timing, " stringByAppendingString:text];
}

- (void)moveBy:(NSInteger)ms {
    if (!_trackID.length) return;
    SGLyricsSetSongShiftMs(_trackID, SGLyricsSongShiftMs(_trackID) + ms);
    SGLog(@"lyrics timing: %@ now %@", _trackID, SGLyricsShiftText(SGLyricsSongShiftMs(_trackID)));
    [self show];
    if (self.changed) self.changed(SGLyricsShiftText(SGLyricsSongShiftMs(_trackID)));
}

- (void)moveEarlier { [self moveBy:SGLyricsShiftStepMs]; }
- (void)moveLater { [self moveBy:-SGLyricsShiftStepMs]; }
- (void)putBack { [self moveBy:-SGLyricsSongShiftMs(_trackID)]; }

@end

CGFloat SGRLyricsShiftPanelHeight(void) {
    return kHeight;
}

SGRLyricsShiftPanel *SGRLyricsShiftPanelMake(NSString *trackID) {
    SGRLyricsShiftPanel *panel = [[SGRLyricsShiftPanel alloc] initWithFrame:CGRectMake(0, 0, 320, kHeight)];
    panel.trackID = trackID;
    return panel;
}
