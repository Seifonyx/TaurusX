// The features taken from other players, checked for what the user sees:
//   - Speed, pitch and reverb's presets (Shared/Player/SpeedPitchPresets.m in SpeedPitchMenu.x's panel): three
//     capsules above the sliders, each setting speed, pitch following and reverb, the one in effect lit;
//   - a song's lyrics timing (Shared/Lyrics/LyricsShift.m, Redesigned/Player/PlayerLyricsShift.m): kept per song, on
//     quarter seconds within five, moving the line the Lyrics card shows; the ⋯'s panel's Earlier, Later and reset;
//   - the sung line in the playing bar (Redesigned/NowPlayingBar/BarLyricLine.m): over the artist's name, in its
//     place and font, the artist back between lines;
//   - Last.fm (Shared/LastFM/LastFMCore.m): which songs count and when, the call's signature against a known MD5,
//     track.scrobble's parameters, and the scrobbler following a player (start, count once, again, paused load);
//   - the black box (Diagnostics/SGBlackBox.m): how the last session ended, put in words, and its own log lines;
//   - the stutter log (Diagnostics/SGStutterLog.m), run for real: a view whose layout holds the screen 300 ms is
//     logged by name;
//   - Home's listening card (Redesigned/Home/HomeListening.m): a week added up by day against last week by the same
//     moment, and the card drawn from it, today's bar in the accent;
//   - playlist import (Shared/PlaylistImport/PlaylistImportCore.m): links of each service, their answers read, and
//     Spotify's search answer ranked;
//   - pictures decoded at the size shown (Shared/Images/SGImageSize.m): a large cover read at 64 points, a small one
//     kept as it is.
// The log ends with "borrowed checks: n of n right -- PASS".
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/SpeedPitchPresets.h"
#import "PlayerLyricsShift.h"
#import "PlayerLyricsPeek.h"
#import "BarLyricLine.h"
#import "LyricsFill.h"
#import "LyricsLook.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Shared/LastFM/LastFM.h"
#import "Diagnostics/SGBlackBox.h"
#import "Diagnostics/SGStutterLog.h"
#import "Shared/Images/SGImageSize.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Redesigned/Home/HomeListening.h"
#import "Shared/PlaylistImport/PlaylistImport.h"

extern double HarnessSpeed, HarnessReverb;
extern float HarnessPitch;
extern BOOL HarnessFollows;
extern NSInteger HarnessPositionMs;
extern NSArray<SGKaraokeLine *> *HarnessLines;
extern NSMutableArray<NSString *> *HarnessLog;

// Its layout holds the main thread, as a heavy view would.
@interface SlowLayoutView : UIView
@end
// How the slow layout was reached, shown when the stutter check is wrong.
static NSString *sg_slowStack;
@implementation SlowLayoutView
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!sg_slowStack) {
        NSArray *frames = NSThread.callStackSymbols;
        NSMutableArray *names = [NSMutableArray array];
        for (NSUInteger i = 1; i < MIN(frames.count, (NSUInteger)9); i++) {
            NSString *frame = frames[i];
            NSRange bracket = [frame rangeOfString:@"["];
            [names addObject:bracket.location != NSNotFound ? [frame substringFromIndex:bracket.location]
                                                           : [frame substringFromIndex:MIN(frame.length, (NSUInteger)59)]];
        }
        sg_slowStack = [names componentsJoinedByString:@" < "];
    }
    usleep(300000);
}
@end

static NSUInteger sg_checks, sg_failures;

static void check(NSString *name, BOOL right, NSString *detail) {
    sg_checks++;
    if (!right) sg_failures++;
    NSLog(@"[harness] check %lu %@: %@ -- %@", (unsigned long)sg_checks, name, detail, right ? @"ok" : @"WRONG");
    // The keeper's summary keeps "error:" lines, so a wrong check shows there by name.
    if (!right) NSLog(@"[harness] error: check %lu %@: %@", (unsigned long)sg_checks, name, detail);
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
    SGRListeningCard *_listening;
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

    // Home's listening card, as it sits at the top of Home.
    _listening = [[SGRListeningCard alloc] initWithFrame:CGRectMake(16, CGRectGetMaxY(_shift.frame) + 12, width - 32, SGRListeningCardHeight)];
    [_page addSubview:_listening];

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

#pragma mark word fill and line scroll

- (void)checkFill {
    double starts[] = {0, 500, 1000};
    CGFloat edges[] = {50, 120, 200};
    CGFloat early = SGRLyricsWholeWordCursor(starts, edges, 3, -5, -11), middle = SGRLyricsWholeWordCursor(starts, edges, 3, 600, -11),
            onStart = SGRLyricsWholeWordCursor(starts, edges, 3, 1000, -11), after = SGRLyricsWholeWordCursor(starts, edges, 3, 5000, -11);
    check(@"whole words light at their start", early == -11 && middle == 120 && onStart == 200 && after == 200,
          [NSString stringWithFormat:@"before %.0f, at 0.6 s %.0f, at 1 s %.0f, after %.0f", early, middle, onStart, after]);

    __block NSUInteger told = 0;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGRLyricsLookDidChangeNotification object:nil queue:nil
                                                              usingBlock:^(NSNotification *note) { told++; }];
    CGFloat normal = SGRLyricsScrollSpeed();
    SGRSetLyricsScrollSpeed(4, nil);
    CGFloat fastest = SGRLyricsScrollSpeed();
    NSTimeInterval slide = SGRLyricsScrolledDuration(0.7);
    SGRSetLyricsScrollSpeed(1, nil);
    SGRSetLyricsWholeWords(YES, nil);
    BOOL whole = SGRLyricsWholeWords();
    SGRSetLyricsWholeWords(NO, nil);
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    check(@"word fill and line scroll settings", normal == 1 && fastest == 2 && fabs(slide - 0.35) < 0.001 && whole && !SGRLyricsWholeWords() && told == 4,
          [NSString stringWithFormat:@"normal %.2g, 4x kept as %.2g, 0.7 s slides in %.2f s, whole words %d, %lu changes told",
           normal, fastest, slide, whole, (unsigned long)told]);
}

#pragma mark Last.fm

- (void)checkLastFM {
    check(@"which songs count", SGLastFMNeeded(25) == 0 && SGLastFMNeeded(200) == 100 && SGLastFMNeeded(900) == 240 &&
              !SGLastFMCounts(200, 99) && SGLastFMCounts(200, 100) && !SGLastFMCounts(20, 20) &&
              SGLastFMTakesURI(@"spotify:track:4uLU6hMCjMI75M1A2tKUQC") && SGLastFMTakesURI(@"spotify:local:a:b:c:200") &&
              !SGLastFMTakesURI(@"spotify:episode:1") && !SGLastFMTakesURI(@"spotify:ad:1"),
          [NSString stringWithFormat:@"25 s needs %.0f, 200 s needs %.0f, 15 min needs %.0f", SGLastFMNeeded(25), SGLastFMNeeded(200), SGLastFMNeeded(900)]);

    NSString *signature = SGLastFMSignature(@{@"method": @"auth.getSession", @"token": @"xyz", @"api_key": @"abc", @"format": @"json"}, @"s3cr3t");
    check(@"the call's signature", [signature isEqualToString:@"cce6b27f6873488e67a53d2096c9a776"], signature);

    SGLastFMPlay *first = [SGLastFMPlay new];
    first.uri = @"spotify:track:1"; first.track = @"Song"; first.artist = @"Band"; first.album = @"Record";
    first.duration = 201.4; first.startedAt = 1700000000.7;
    SGLastFMPlay *second = [SGLastFMPlay playWithDictionary:@{@"uri": @"spotify:track:2", @"track": @"Other", @"artist": @"Singer",
                                                              @"duration": @180, @"startedAt": @1700000300}];
    SGLastFMPlay *kept = [SGLastFMPlay playWithDictionary:first.dictionary];
    NSDictionary *parameters = SGLastFMScrobbleParameters(@[kept, second]);
    BOOL rightParameters = [parameters[@"method"] isEqualToString:@"track.scrobble"] && [parameters[@"artist[0]"] isEqualToString:@"Band"] &&
                           [parameters[@"track[1]"] isEqualToString:@"Other"] && [parameters[@"timestamp[0]"] isEqualToString:@"1700000000"] &&
                           [parameters[@"album[0]"] isEqualToString:@"Record"] && !parameters[@"album[1]"] &&
                           [parameters[@"duration[0]"] isEqualToString:@"201"] && parameters.count == 10;
    NSMutableArray *many = [NSMutableArray array];
    for (int i = 0; i < 60; i++) [many addObject:second];
    BOOL capped = SGLastFMScrobbleParameters(many)[@"artist[49]"] && !SGLastFMScrobbleParameters(many)[@"artist[50]"];
    check(@"track.scrobble's parameters", rightParameters && capped,
          [NSString stringWithFormat:@"%lu parameters, 60 plays sent as 50: %d", (unsigned long)parameters.count, capped]);

    SGLastFMScrobbler *scrobbler = [SGLastFMScrobbler new];
    NSMutableArray<NSString *> *told = [NSMutableArray array];
    scrobbler.started = ^(SGLastFMPlay *play) { [told addObject:[@"start " stringByAppendingString:play.track]]; };
    scrobbler.counted = ^(SGLastFMPlay *play) { [told addObject:[@"count " stringByAppendingString:play.track]]; };
    NSTimeInterval now = 1000;
    double position = 0;
    // Song A, 200 s long, played through in readings 5 s apart; then once more from its start.
    for (int i = 0; i <= 40; i++, now += 5, position += 5)
        [scrobbler noteURI:@"spotify:track:a" track:@"A" artist:@"Band" album:nil duration:200 position:position playing:YES now:now];
    NSUInteger afterFirst = told.count;
    [scrobbler noteURI:@"spotify:track:a" track:@"A" artist:@"Band" album:nil duration:200 position:0 playing:YES now:now];
    // Song B loaded paused, then played; a seek far ahead is not listening.
    [scrobbler noteURI:@"spotify:track:b" track:@"B" artist:@"Band" album:nil duration:300 position:0 playing:NO now:now += 5];
    [scrobbler noteURI:@"spotify:track:b" track:@"B" artist:@"Band" album:nil duration:300 position:0 playing:YES now:now += 5];
    [scrobbler noteURI:@"spotify:track:b" track:@"B" artist:@"Band" album:nil duration:300 position:200 playing:YES now:now += 5];
    double heardB = scrobbler.played;
    // An episode is never sent.
    [scrobbler noteURI:@"spotify:episode:c" track:@"Talk" artist:@"Show" album:nil duration:3000 position:0 playing:YES now:now += 5];
    NSArray *expected = @[@"start A", @"count A", @"start A", @"start B"];
    check(@"the scrobbler follows the player", [told isEqualToArray:expected] && afterFirst == 2 && heardB <= 5,
          [NSString stringWithFormat:@"%@; B heard %.0f s after the seek", [told componentsJoinedByString:@", "], heardB]);
}

#pragma mark black box and stutter log

- (void)checkBlackBox {
    NSString *clean = SGBlackBoxJudge(@{@"state": @"back", @"version": @"0.61"}), *none = SGBlackBoxJudge(nil),
             *ended = SGBlackBoxJudge(@{@"state": @"ended"});
    NSString *front = SGBlackBoxJudge(@{@"state": @"front", @"version": @"0.61"});
    NSString *starting = SGBlackBoxJudge(@{@"state": @"launching", @"version": @"0.61"});
    NSString *memory = SGBlackBoxJudge(@{@"state": @"front", @"version": @"0.61", @"memoryWarnings": @2});
    NSString *thrown = SGBlackBoxJudge(@{@"state": @"front", @"version": @"0.61", @"exception": @"NSRangeException: index 3 beyond bounds"});
    check(@"how the last session ended", !clean && !none && !ended && [front containsString:@"while on screen"] &&
              [starting containsString:@"while starting"] && [memory containsString:@"2 memory warnings"] && [memory containsString:@"out of memory"] &&
              [thrown containsString:@"NSRangeException"],
          [NSString stringWithFormat:@"%@ | %@ | %@", front, memory, thrown]);

    NSString *written = @"2026-12-03 10:00:00.000 [spotifyglass] before\n"
                    @"2026-12-03 10:00:05.000 [spotifyglass] hang 1/1\nSpotify 0x1234\n"
                    @"2026-12-03 10:00:06.500 [spotifyglass] one\n2026-12-03 10:00:07.000 [spotifyglass] two\n";
    NSString *tail = SGBlackBoxTail(written, @"2026-12-03 10:00:05.000", 300);
    NSString *lastTwo = SGBlackBoxTail(written, @"2026-12-03 10:00:05.000", 2);
    BOOL rightTail = ![tail containsString:@"before"] && [tail containsString:@"Spotify 0x1234"] && [tail hasSuffix:@"two"] &&
                     [tail componentsSeparatedByString:@"\n"].count == 4 && [lastTwo hasPrefix:@"2026-12-03 10:00:06.500"];
    NSString *stamp = SGBlackBoxStamp([NSDate dateWithTimeIntervalSince1970:0]);
    check(@"the last session's own lines", rightTail && stamp.length == 23,
          [NSString stringWithFormat:@"%lu lines kept, the last two from %@", (unsigned long)[tail componentsSeparatedByString:@"\n"].count,
           [lastTwo substringToIndex:MIN(lastTwo.length, (NSUInteger)23)]]);

    NSString *line = SGStutterDescribe(0.24, @"SGRKaraokeView", 180, @"UILabel"), *bare = SGStutterDescribe(0.15, nil, -1, nil);
    check(@"a stutter put in words", [line isEqualToString:@"stutter: 240 ms; slowest layout SGRKaraokeView 180 ms, last UILabel"] &&
              [bare hasPrefix:@"stutter: 150 ms; nothing laid out"], line);
}

// Run for real: the watch on, a view laid out slowly, and the log read back.
- (void)checkStutterThen:(void (^)(void))done {
    SGStutterLogSetOn(YES);
    SGStutterLogStart();
    BOOL watching = SGStutterLogOn();
    SlowLayoutView *slow = [[SlowLayoutView alloc] initWithFrame:CGRectMake(0, _page.bounds.size.height - 40, 40, 40)];
    [_page addSubview:slow];
    [self stutterWith:slow watching:watching tries:2 done:done];
}

// The slow layout, and the log read back after it. Tried twice when nothing at all was noted: once on the test Mac the
// slow layout ran (its stack was kept) and no frame was seen late at all, the app most likely not in front for it.
- (void)stutterWith:(SlowLayoutView *)slow watching:(BOOL)watching tries:(NSUInteger)tries done:(void (^)(void))done {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIApplicationState state = UIApplication.sharedApplication.applicationState;
        [slow setNeedsLayout];
        [slow layoutIfNeeded];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSString *noted = nil;
            @synchronized (HarnessLog) {
                // The stutter that names the slow view, else the last: a slow runner can stall again after it, elsewhere.
                for (NSString *message in HarnessLog) {
                    if (![message hasPrefix:@"stutter: "] || ![message containsString:@"ms;"]) continue;
                    if (![noted containsString:@"SlowLayoutView"]) noted = message;
                }
            }
            NSUInteger count = SGStutterCount();
            if (count == 0 && tries > 1) {
                NSLog(@"[harness] the stutter check saw no late frame (the app %@), tried again",
                      state == UIApplicationStateActive ? @"in front" : @"not in front");
                [self stutterWith:slow watching:watching tries:tries - 1 done:done];
                return;
            }
            SGStutterLogSetOn(NO);
            [slow removeFromSuperview];
            check(@"the stutter log names the slow view", watching && count >= 1 && [noted containsString:@"SlowLayoutView"],
                  [NSString stringWithFormat:@"%lu noted: %@; the app %@; laid out from %@", (unsigned long)count,
                   noted ?: @"nothing logged", state == UIApplicationStateActive ? @"in front" : @"not in front",
                   sg_slowStack ?: @"nowhere"]);
            done();
        });
    });
}

#pragma mark pictures at the size shown

- (void)checkImageSize {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIImage *(^picture)(CGSize) = ^UIImage *(CGSize size) {
        return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.systemIndigoColor setFill];
            UIRectFill(CGRectMake(0, 0, size.width, size.height));
        }];
    };
    NSData *large = UIImageJPEGRepresentation(picture(CGSizeMake(1600, 1000)), 0.9), *small = UIImagePNGRepresentation(picture(CGSizeMake(100, 80)));
    CGFloat scale = UIScreen.mainScreen.scale;
    UIImage *bar = SGImageFromData(large, 64), *kept = SGImageFromData(small, 64), *nothing = SGImageFromData([@"no picture" dataUsingEncoding:NSUTF8StringEncoding], 64);
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"harness-cover.jpg"];
    [large writeToFile:path atomically:YES];
    UIImage *fromFile = SGImageFromFile(path, 100);
    size_t barPixels = CGImageGetWidth(bar.CGImage), keptPixels = CGImageGetWidth(kept.CGImage), filePixels = CGImageGetWidth(fromFile.CGImage);
    check(@"pictures decoded at the size shown", barPixels == (size_t)ceil(64 * scale) && fabs((double)CGImageGetHeight(bar.CGImage) - 64 * scale * 1000 / 1600) <= 1 &&
              fabs(bar.size.width - 64) < 0.5 && keptPixels == 100 && !nothing && filePixels == (size_t)ceil(100 * scale),
          [NSString stringWithFormat:@"1600 px read as %zu px (%.0f pt), 100 px kept as %zu px, from a file %zu px, no picture %@", barPixels,
           bar.size.width, keptPixels, filePixels, nothing ? @"read" : @"nil"]);
}

#pragma mark Home's listening card

static SGPlay *played(int64_t end, int64_t minutes) {
    SGPlay *play = [SGPlay new];
    play.end = end;
    play.ms = minutes * 60000;
    play.uri = @"spotify:track:1";
    play.title = @"Song";
    play.artist = @"Band";
    play.album = @"";
    return play;
}

- (void)checkListening {
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    calendar.firstWeekday = 2;   // Monday
    calendar.locale = [NSLocale localeWithLocaleIdentifier:@"en_GB"];
    NSDate *now = [NSDate dateWithTimeIntervalSince1970:1796310000];   // Thursday 3 December 2026, 15:00
    NSArray *plays = @[played(1796032800, 30),   // Monday
                       played(1796241600, 60),   // Wednesday
                       played(1796288400, 15),   // Thursday morning
                       played(1796320800, 40),   // Thursday evening, not yet
                       played(1795521600, 50),   // last Tuesday
                       played(1795780800, 25),   // last Friday, past the same moment
                       played(1794916800, 90)];  // two weeks ago
    SGRListeningWeek week = SGRListeningWeekFrom(plays, now, calendar);
    BOOL rightWeek = week.today == 3 && week.minutes[0] == 30 && week.minutes[1] == 0 && week.minutes[2] == 60 && week.minutes[3] == 15 &&
                     week.minutes[4] == 0 && week.weekMs == 105 * 60000 && week.lastWeekMs == 50 * 60000;
    NSString *total = SGRListeningDuration(week.weekMs), *compared = SGRListeningCompared(week.weekMs, week.lastWeekMs);
    BOOL rightWords = [total isEqualToString:@"1 h 45 min"] && [compared isEqualToString:@"110% more than last week by now"] &&
                      [SGRListeningDuration(38 * 60000 + 5000) isEqualToString:@"38 min"] && [SGRListeningCompared(100, 0) length] == 0 &&
                      [SGRListeningCompared(1000000, 980000) isEqualToString:@"About the same as last week"];
    check(@"this week added up by day", rightWeek && rightWords,
          [NSString stringWithFormat:@"today %ld, Mon %.0f Wed %.0f Thu %.0f min, %@, %@", (long)week.today, week.minutes[0], week.minutes[2],
           week.minutes[3], total, compared]);

    [_listening showWeek:week calendar:calendar];
    [_listening layoutIfNeeded];
    CGFloat monday = _listening.bars[0].frame.size.height, wednesday = _listening.bars[2].frame.size.height,
            thursday = _listening.bars[3].frame.size.height, sunday = _listening.bars[6].frame.size.height;
    BOOL todayLit = [_listening.bars[3].backgroundColor isEqual:SGRAccent()] && ![_listening.bars[2].backgroundColor isEqual:SGRAccent()];
    BOOL sameFoot = fabs(CGRectGetMaxY(_listening.bars[0].frame) - CGRectGetMaxY(_listening.bars[6].frame)) < 0.5;
    CGFloat clearance = CGRectGetMinY(_listening.bars[2].frame) - CGRectGetMaxY(_listening.compared.frame);
    check(@"the listening card", [_listening.total.text isEqualToString:@"1 h 45 min"] && wednesday == 56 && monday == 28 && thursday == 14 &&
              sunday == 3 && todayLit && sameFoot && clearance >= 8 && [_listening.days[0].text isEqualToString:@"M"] && [_listening.days[6].text isEqualToString:@"S"],
          [NSString stringWithFormat:@"bars Mon %.0f Wed %.0f Thu %.0f Sun %.0f pt, %.0f pt under the words, today lit %d, days %@ to %@", monday, wednesday, thursday,
           sunday, clearance, todayLit, _listening.days[0].text, _listening.days[6].text]);
}

#pragma mark playlist import

static NSDictionary *jsonOf(NSString *text) {
    return [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
}

- (void)checkImport {
    SGImportLink *deezer = SGImportLinkFrom(@"Listen to this https://www.deezer.com/en/playlist/908622995 tonight");
    SGImportLink *appleAlbum = SGImportLinkFrom(@"https://music.apple.com/us/album/after-hours/1499378108?i=1499378615");
    SGImportLink *applePlaylist = SGImportLinkFrom(@"https://music.apple.com/gb/playlist/chill-mix/pl.u-abc123XYZ");
    SGImportLink *youtube = SGImportLinkFrom(@"https://music.youtube.com/playlist?list=PLx1y2&si=abc");
    SGImportLink *shortDeezer = SGImportLinkFrom(@"https://link.deezer.com/s/30abcdEF");
    SGImportLink *spotify = SGImportLinkFrom(@"https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M");
    BOOL rightLinks = deezer.source == SGImportSourceDeezer && !deezer.album && [deezer.identifier isEqualToString:@"908622995"] &&
                      appleAlbum.source == SGImportSourceAppleMusic && appleAlbum.album && [appleAlbum.identifier isEqualToString:@"1499378108"] &&
                      applePlaylist.source == SGImportSourceAppleMusic && !applePlaylist.album && [applePlaylist.identifier isEqualToString:@"pl.u-abc123XYZ"] &&
                      youtube.source == SGImportSourceYouTube && [youtube.identifier isEqualToString:@"PLx1y2"] &&
                      shortDeezer.source == SGImportSourceDeezer && !shortDeezer.identifier && !spotify;
    check(@"links recognised", rightLinks,
          [NSString stringWithFormat:@"Deezer %@, Apple album %@, Apple playlist %@, YouTube %@, short %@, Spotify's own %@", deezer.identifier,
           appleAlbum.identifier, applePlaylist.identifier, youtube.identifier, shortDeezer ? @"followed" : @"missed", spotify ? @"taken" : @"left"]);

    NSString *next = nil;
    NSArray<SGImportTrack *> *page = SGImportDeezerTracks(jsonOf(@"{\"data\":[{\"title\":\"Blinding Lights\",\"duration\":200,\"artist\":{\"name\":\"The Weeknd\"},"
                                                                 @"\"album\":{\"title\":\"After Hours\"}},{\"title\":\"\",\"artist\":{\"name\":\"x\"}}],"
                                                                 @"\"next\":\"https://api.deezer.com/playlist/1/tracks?index=1\"}"), &next);
    NSArray<SGImportTrack *> *album = SGImportDeezerTracks(jsonOf(@"{\"title\":\"After Hours\",\"tracks\":{\"data\":[{\"title\":\"Alone Again\","
                                                                  @"\"duration\":250,\"artist\":{\"name\":\"The Weeknd\"}}]}}"), NULL);
    NSString *appleName = nil, *schemaName = nil, *tubeName = nil;
    NSArray<SGImportTrack *> *apple = SGImportAppleTracks(@"<html><head><meta property=\"og:title\" content=\"Chill Mix - Playlist - Apple Music\"></head>"
        @"<script type=\"application/json\" id=\"serialized-server-data\">[{\"data\":{\"sections\":[{\"items\":[{\"title\":\"Song A\",\"artistName\":"
        @"\"Artist A\",\"duration\":215000},{\"title\":\"Song B\",\"artistName\":\"Artist B\",\"duration\":180000}]}]}}]</script></html>", &appleName);
    NSArray<SGImportTrack *> *schema = SGImportAppleTracks(@"<meta property=\"og:title\" content=\"Focus &amp; Calm on Apple Music\">"
        @"<script type=\"application/ld+json\">{\"@type\":\"MusicPlaylist\",\"name\":\"Focus\",\"track\":[{\"@type\":\"MusicRecording\","
        @"\"name\":\"Song C\",\"duration\":\"PT3M5S\",\"byArtist\":[{\"name\":\"Artist C\"}]}]}</script>", &schemaName);
    NSArray<SGImportTrack *> *tube = SGImportYouTubeTracks(@"<meta property=\"og:title\" content=\"Road Trip\"><script>var ytInitialData = "
        @"{\"contents\":{\"list\":[{\"playlistVideoRenderer\":{\"title\":{\"runs\":[{\"text\":\"Daft Punk - One More Time (Official Video)\"}]},"
        @"\"shortBylineText\":{\"runs\":[{\"text\":\"Daft Punk\"}]},\"lengthSeconds\":\"320\"}},{\"playlistVideoRenderer\":{\"title\":{\"runs\":"
        @"[{\"text\":\"Midnight City\"}]},\"shortBylineText\":{\"runs\":[{\"text\":\"M83 - Topic\"}]},\"lengthSeconds\":\"244\"}},"
        @"{\"playlistVideoRenderer\":{\"title\":{\"simpleText\":\"[Deleted video]\"}}}]}};</script>", &tubeName);
    BOOL rightDeezer = page.count == 1 && [page[0].title isEqualToString:@"Blinding Lights"] && [page[0].artist isEqualToString:@"The Weeknd"] &&
                       page[0].seconds == 200 && [next hasSuffix:@"index=1"] && album.count == 1 && [album[0].album isEqualToString:@"After Hours"];
    BOOL rightApple = apple.count == 2 && [apple[1].artist isEqualToString:@"Artist B"] && apple[0].seconds == 215 && [appleName isEqualToString:@"Chill Mix"] &&
                      schema.count == 1 && schema[0].seconds == 185 && [schema[0].artist isEqualToString:@"Artist C"] && [schemaName isEqualToString:@"Focus & Calm"];
    BOOL rightTube = tube.count == 2 && [tube[0].title isEqualToString:@"One More Time"] && [tube[0].artist isEqualToString:@"Daft Punk"] &&
                     tube[0].seconds == 320 && [tube[1].artist isEqualToString:@"M83"] && [tubeName isEqualToString:@"Road Trip"];
    check(@"the services' songs read", rightDeezer && rightApple && rightTube && SGImportISODuration(@"PT1H2M3S") == 3723,
          [NSString stringWithFormat:@"Deezer %lu+%lu, Apple \"%@\" %lu, schema \"%@\" %lu, YouTube \"%@\": %@ by %@, %@ by %@", (unsigned long)page.count,
           (unsigned long)album.count, appleName, (unsigned long)apple.count, schemaName, (unsigned long)schema.count, tubeName,
           tube.firstObject.title, tube.firstObject.artist, tube.lastObject.title, tube.lastObject.artist]);

    SGImportTrack *wanted = page.firstObject;
    NSDictionary *answer = jsonOf(@"{\"tracks\":{\"items\":[{\"name\":\"Blinding Lights - Cover\",\"uri\":\"spotify:track:cover\",\"duration_ms\":199000,"
        @"\"artists\":[{\"name\":\"Someone Else\"}],\"album\":{\"name\":\"Covers\"}},{\"name\":\"Blinding Lights\",\"uri\":\"spotify:track:0VjIjW4GlUZAMYd2vXMi3b\","
        @"\"duration_ms\":200040,\"artists\":[{\"name\":\"The Weeknd\"}],\"album\":{\"name\":\"After Hours\"}}]}}");
    NSDictionary *best = SGImportBestMatch(wanted, answer);
    SGImportTrack *old = [SGImportTrack new];
    old.title = @"Here Comes the Sun";
    old.artist = @"The Beatles";
    old.seconds = 185;
    NSDictionary *remaster = SGImportBestMatch(old, jsonOf(@"{\"tracks\":{\"items\":[{\"name\":\"Here Comes The Sun - Remastered 2009\",\"uri\":\"spotify:track:sun\","
        @"\"duration_ms\":185733,\"artists\":[{\"name\":\"The Beatles\"}],\"album\":{\"name\":\"Abbey Road\"}}]}}"));
    NSDictionary *nothing = SGImportBestMatch(wanted, jsonOf(@"{\"tracks\":{\"items\":[{\"name\":\"Something Else\",\"uri\":\"spotify:track:x\","
        @"\"duration_ms\":100000,\"artists\":[{\"name\":\"Nobody\"}],\"album\":{\"name\":\"-\"}}]}}"));
    check(@"Spotify's answer ranked", [best[@"uri"] isEqualToString:@"spotify:track:0VjIjW4GlUZAMYd2vXMi3b"] && [best[@"sure"] boolValue] &&
              [remaster[@"uri"] isEqualToString:@"spotify:track:sun"] && [remaster[@"title"] hasSuffix:@"Remastered 2009"] && !nothing,
          [NSString stringWithFormat:@"%@ (sure %@), remaster %@, a stranger %@", best[@"uri"], best[@"sure"], remaster[@"uri"] ?: @"missed",
           nothing ? @"taken" : @"left"]);
}

- (void)runChecks {
    [self checkPresets];
    [self checkShiftStore];
    [self checkShiftPanel];
    [self checkBarLine];
    [self checkFill];
    [self checkLastFM];
    [self checkBlackBox];
    [self checkImageSize];
    [self checkListening];
    [self checkImport];
    NSLog(@"[harness] keep the screenshot");
    [self checkStutterThen:^{
        NSLog(@"[harness] borrowed checks: %lu of %lu right -- %@", (unsigned long)(sg_checks - sg_failures), (unsigned long)sg_checks,
              sg_failures ? @"FAIL" : @"PASS");
    }];
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
