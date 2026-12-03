// The features taken from other players, checked for what the user sees:
//   - Speed, pitch and reverb's presets (Shared/Player/SpeedPitchPresets.m in SpeedPitchMenu.x's panel): three
//     capsules above the sliders, each setting speed, pitch following and reverb, the one in effect lit;
//   - a song's lyrics timing (Shared/Lyrics/LyricsShift.m, Redesigned/Player/PlayerLyricsShift.m): kept per song, on
//     quarter seconds within five, moving the line the Lyrics card shows; the ⋯'s panel's Earlier, Later and reset;
//   - the sung line in the playing bar (Redesigned/NowPlayingBar/BarLyricLine.m): over the artist's name, in its
//     place and font, the artist back between lines.
// The log ends with "borrowed checks: n of n right -- PASS".
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/SpeedPitchPresets.h"
#import "PlayerLyricsShift.h"
#import "PlayerLyricsPeek.h"
#import "BarLyricLine.h"

extern double HarnessSpeed, HarnessReverb;
extern float HarnessPitch;
extern BOOL HarnessFollows;
extern NSInteger HarnessPositionMs;
extern NSArray<SGKaraokeLine *> *HarnessLines;

static NSUInteger sg_checks, sg_failures;

static void check(NSString *name, BOOL right, NSString *detail) {
    sg_checks++;
    if (!right) sg_failures++;
    NSLog(@"[harness] check %lu %@: %@ -- %@", (unsigned long)sg_checks, name, detail, right ? @"ok" : @"WRONG");
}

static SGKaraokeLine *timedLine(NSString *text, NSInteger start, NSInteger end) {
    SGKaraokeWord *word = [SGKaraokeWord new];
    word.text = text;
    word.start = start;
    word.end = end;
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.words = @[word];
    line.start = start;
    line.end = end;
    line.timing = SGKaraokeTimingLine;
    return line;
}

static void collect(UIView *view, Class kind, NSMutableArray *into) {
    if ([view isKindOfClass:kind]) [into addObject:view];
    for (UIView *sub in view.subviews) collect(sub, kind, into);
}

static UIButton *buttonTitled(UIView *root, NSString *title) {
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    collect(root, UIButton.class, buttons);
    for (UIButton *button in buttons) if ([[button titleForState:UIControlStateNormal] isEqualToString:title]) return button;
    return nil;
}

static CGFloat alphaOf(UIColor *color) {
    CGFloat white = 0, alpha = 0;
    [color getWhite:&white alpha:&alpha];
    return alpha;
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate {
    UIView *_page, *_panel, *_card;
    UILabel *_artist;
    SGRLyricsShiftPanel *_shift;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyLyricsSongShifts];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];
    _page = root.view;
    CGFloat width = _page.bounds.size.width;

    // The ⋯'s panel of Speed, pitch and reverb, as the redesign's menu shows it.
    _panel = SGSpeedPitchPanelMake();
    _panel.frame = CGRectMake(0, 60, width, SGSpeedPitchPanelHeight());
    _panel.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
    [_page addSubview:_panel];

    // The Lyrics Timing panel under it.
    _shift = SGRLyricsShiftPanelMake(@"harness-shift");
    _shift.frame = CGRectMake(0, CGRectGetMaxY(_panel.frame) + 12, width, SGRLyricsShiftPanelHeight());
    _shift.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
    [_page addSubview:_shift];

    // The playing bar's card: cover, title and artist in a row, as Spotify's labels are found by their identifiers.
    _card = [[UIView alloc] initWithFrame:CGRectMake(12, _page.bounds.size.height - 150, width - 24, 64)];
    _card.backgroundColor = [UIColor colorWithRed:0x1B / 255.0 green:0x1D / 255.0 blue:0x22 / 255.0 alpha:1];
    _card.layer.cornerRadius = 24;
    UIView *cover = [[UIView alloc] initWithFrame:CGRectMake(8, 8, 48, 48)];
    cover.backgroundColor = UIColor.systemIndigoColor;
    cover.layer.cornerRadius = 24;
    [_card addSubview:cover];
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(66, 10, _card.bounds.size.width - 66 - 60, 44)];
    [_card addSubview:row];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 2, 160, 20)];
    title.text = @"Midnight Drive";
    title.textColor = UIColor.whiteColor;
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    title.accessibilityIdentifier = @"now-playing-title-label";
    [row addSubview:title];
    _artist = [[UILabel alloc] initWithFrame:CGRectMake(0, 22, 110, 18)];
    _artist.text = @"The Harness";
    _artist.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    _artist.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    _artist.accessibilityIdentifier = @"now-playing-subtitle-label";
    [row addSubview:_artist];
    [_page addSubview:_card];

    HarnessLines = @[timedLine(@"Headlights on the empty road", 1000, 3000), timedLine(@"We keep on driving", 3000, 5000),
                     timedLine(@"Into the morning", 12000, 14000)];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self runChecks];
    });
    return YES;
}

#pragma mark presets

- (void)checkPresets {
    [_panel layoutIfNeeded];
    UIButton *normal = buttonTitled(_panel, @"Normal"), *slowed = buttonTitled(_panel, @"Slowed + reverb"),
             *nightcore = buttonTitled(_panel, @"Nightcore");
    NSMutableArray<UISlider *> *sliders = [NSMutableArray array];
    collect(_panel, UISlider.class, sliders);
    CGFloat firstSlider = CGFLOAT_MAX;
    for (UISlider *slider in sliders) firstSlider = MIN(firstSlider, [slider convertRect:slider.bounds toView:_panel].origin.y);
    BOOL row = normal && slowed && nightcore && fabs(normal.frame.origin.y - nightcore.frame.origin.y) < 0.5 &&
               CGRectGetMaxX(nightcore.frame) <= _panel.bounds.size.width && CGRectGetMaxY(normal.frame) <= firstSlider &&
               normal.bounds.size.width >= 80;
    check(@"preset row", row, [NSString stringWithFormat:@"Normal %@, Slowed %@, Nightcore %@, first slider at y %.0f",
          NSStringFromCGRect(normal.frame), NSStringFromCGRect(slowed.frame), NSStringFromCGRect(nightcore.frame), firstSlider]);
    check(@"Normal lit at the start", alphaOf(normal.backgroundColor) > alphaOf(slowed.backgroundColor) && normal.selected,
          [NSString stringWithFormat:@"Normal fill %.2f, Slowed fill %.2f", alphaOf(normal.backgroundColor), alphaOf(slowed.backgroundColor)]);

    [slowed sendActionsForControlEvents:UIControlEventTouchUpInside];
    BOOL slowRight = fabs(HarnessSpeed - 0.85) < 0.001 && HarnessFollows && fabs(HarnessReverb - 45) < 0.01 && slowed.selected && !normal.selected &&
                     SGCurrentSoundPreset() == SGSoundPresetSlowed;
    check(@"Slowed + reverb", slowRight, [NSString stringWithFormat:@"speed %.2f, follows %d, reverb %.0f, lit %d, summary %@",
          HarnessSpeed, HarnessFollows, HarnessReverb, slowed.selected, SGSpeedPitchSummary()]);
    // Pitch folds away while it follows speed, so the panel is a slider shorter.
    check(@"panel height follows", fabs(SGSpeedPitchPanelHeight() - (48 + 72 * 2 + 44 * 3 + 12)) < 0.5,
          [NSString stringWithFormat:@"%.0f pt", SGSpeedPitchPanelHeight()]);

    [nightcore sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(@"Nightcore", fabs(HarnessSpeed - 1.25) < 0.001 && HarnessFollows && HarnessReverb == 0 && nightcore.selected && !slowed.selected,
          [NSString stringWithFormat:@"speed %.2f, follows %d, reverb %.0f, lit %d", HarnessSpeed, HarnessFollows, HarnessReverb, nightcore.selected]);

    [normal sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(@"Normal", HarnessSpeed == 1 && HarnessReverb == 0 && normal.selected && SGCurrentSoundPreset() == SGSoundPresetNormal,
          [NSString stringWithFormat:@"speed %.2f, reverb %.0f, lit %d", HarnessSpeed, HarnessReverb, normal.selected]);
    // Leave Slowed on, for the screenshot.
    [slowed sendActionsForControlEvents:UIControlEventTouchUpInside];
}

#pragma mark lyrics timing

- (void)checkShiftStore {
    SGLyricsSetSongShiftMs(@"t1", 260);
    NSInteger stepped = SGLyricsSongShiftMs(@"t1");
    SGLyricsSetSongShiftMs(@"t2", 9000);
    NSInteger most = SGLyricsSongShiftMs(@"t2");
    SGLyricsSetSongShiftMs(@"t3", -1500);
    BOOL texts = [SGLyricsShiftText(250) isEqualToString:@"0.25 s earlier"] && [SGLyricsShiftText(-1500) isEqualToString:@"1.5 s later"] &&
                 [SGLyricsShiftText(0) isEqualToString:@"On time"];
    NSInteger moved = SGLyricsShiftedPositionMs(1000, @"t1"), unknown = SGLyricsShiftedPositionMs(-1, @"t1"),
              other = SGLyricsShiftedPositionMs(1000, @"none");
    SGLyricsSetSongShiftMs(@"t1", 0);
    NSDictionary *kept = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyLyricsSongShifts];
    BOOL forgot = kept[@"t1"] == nil && SGLyricsSongShiftMs(@"t1") == 0;
    check(@"lyrics timing kept per song", stepped == 250 && most == 5000 && texts && moved == 1250 && unknown == -1 && other == 1000 && forgot,
          [NSString stringWithFormat:@"260 -> %ld, 9000 -> %ld, texts %d, 1000 ms -> %ld, unknown -> %ld, other song -> %ld, 0 forgets %d",
           (long)stepped, (long)most, texts, (long)moved, (long)unknown, (long)other, forgot]);

    // The Lyrics card finds its line by the moved position: at 2.4 s, three quarters of a second earlier is the next line.
    NSString *plain = SGRLyricsPeekLine(HarnessLines, 2400);
    SGLyricsSetSongShiftMs(@"harness", 750);
    NSString *early = SGRLyricsPeekLine(HarnessLines, SGLyricsShiftedPositionMs(2400, @"harness"));
    SGLyricsSetSongShiftMs(@"harness", 0);
    check(@"lyrics timing moves the line", [plain isEqualToString:@"Headlights on the empty road"] && [early isEqualToString:@"We keep on driving"],
          [NSString stringWithFormat:@"on time \"%@\", 0.75 s earlier \"%@\"", plain, early]);
}

- (void)checkShiftPanel {
    [_shift layoutIfNeeded];
    __block NSString *said = nil;
    _shift.changed = ^(NSString *summary) { said = summary; };
    BOOL placed = CGRectGetMaxX(_shift.later.frame) <= _shift.bounds.size.width && _shift.earlier.frame.origin.x >= 0 &&
                  CGRectGetMaxX(_shift.earlier.frame) <= _shift.reset.frame.origin.x && _shift.earlier.bounds.size.height >= 40;
    BOOL resetOff = !_shift.reset.enabled;
    [_shift.earlier sendActionsForControlEvents:UIControlEventTouchUpInside];
    [_shift.earlier sendActionsForControlEvents:UIControlEventTouchUpInside];
    NSInteger twoEarlier = SGLyricsSongShiftMs(@"harness-shift");
    NSString *afterEarlier = said;
    [_shift.later sendActionsForControlEvents:UIControlEventTouchUpInside];
    NSInteger oneLater = SGLyricsSongShiftMs(@"harness-shift");
    [_shift.reset sendActionsForControlEvents:UIControlEventTouchUpInside];
    NSInteger reset = SGLyricsSongShiftMs(@"harness-shift");
    check(@"Lyrics Timing panel", placed && resetOff && twoEarlier == 500 && [afterEarlier isEqualToString:@"0.5 s earlier"] && oneLater == 250 &&
          reset == 0 && [said isEqualToString:@"On time"],
          [NSString stringWithFormat:@"Earlier %@ Later %@, reset off at first %d; two Earlier -> %ld (\"%@\"), Later -> %ld, reset -> %ld (\"%@\")",
           NSStringFromCGRect(_shift.earlier.frame), NSStringFromCGRect(_shift.later.frame), resetOff, (long)twoEarlier, afterEarlier,
           (long)oneLater, (long)reset, said]);
    // A quarter earlier, for the screenshot.
    [_shift.earlier sendActionsForControlEvents:UIControlEventTouchUpInside];
}

#pragma mark the bar's line

- (void)checkBarLine {
    NSString *sung = SGRBarLyricLineText(HarnessLines, 1500), *between = SGRBarLyricLineText(HarnessLines, 8000),
             *before = SGRBarLyricLineText(HarnessLines, 200), *unknown = SGRBarLyricLineText(HarnessLines, -1);
    check(@"bar line text", [sung isEqualToString:@"Headlights on the empty road"] && !between && !before && !unknown,
          [NSString stringWithFormat:@"1.5 s \"%@\", 8 s %@, 0.2 s %@, unknown %@", sung, between, before, unknown]);

    SGRBarLyricLineShow(_card, _artist, sung, NO);
    UILabel *line = SGRBarLyricLineLabelIn(_card);
    CGRect artistFrame = [_artist convertRect:_artist.bounds toView:_card];
    BOOL over = line && line.superview == _card && fabs(line.frame.origin.x - artistFrame.origin.x) < 0.5 &&
                fabs(line.frame.origin.y - artistFrame.origin.y) < 0.5 && line.frame.size.width >= artistFrame.size.width &&
                [line.text isEqualToString:sung] && [line.font isEqual:_artist.font] && line.alpha > 0.99 && _artist.alpha < 0.01;
    check(@"bar line over the artist", over, [NSString stringWithFormat:@"line %@ \"%@\" alpha %.2f; artist %@ alpha %.2f",
          NSStringFromCGRect(line.frame), line.text, line.alpha, NSStringFromCGRect(artistFrame), _artist.alpha]);

    SGRBarLyricLineShow(_card, _artist, nil, NO);
    BOOL back = line.alpha < 0.01 && _artist.alpha > 0.99;
    SGRBarLyricLineShow(_card, _artist, sung, NO);
    SGRBarLyricLineShow(_card, _artist, sung, YES);
    BOOL held = line.alpha < 0.01 && _artist.alpha > 0.99;
    check(@"artist between lines and while held", back && held,
          [NSString stringWithFormat:@"between: line %.2f artist %.2f; held: line %.2f artist %.2f", line.alpha, _artist.alpha, line.alpha, _artist.alpha]);
    // Sung, for the screenshot.
    SGRBarLyricLineShow(_card, _artist, @"We keep on driving", NO);
}

- (void)runChecks {
    [self checkPresets];
    [self checkShiftStore];
    [self checkShiftPanel];
    [self checkBarLine];
    NSLog(@"[harness] keep the screenshot");
    NSLog(@"[harness] borrowed checks: %lu of %lu right -- %@", (unsigned long)(sg_checks - sg_failures), (unsigned long)sg_checks,
          sg_failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
