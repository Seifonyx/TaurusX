// Lock-screen lyrics in the words look (Shared/LockScreenLyrics/LyricsArtwork.x, its passages drawn by the real
// SGLyricsPassage.m) with the phone's screen going off mid-song and on again. The harness plays the lock screen: each
// artwork offered is asked for its video a tenth of a second later and "shown" 120 ms after the answer; with the screen
// off it asks for nothing and the clip it shows stands still, as the phone's does. Spotify is in the background
// throughout. On the phone, the screen coming on showed that paused clip, seconds behind the song, until the passage
// ran out. Passages are drawn as slowly as the phone draws them (build.sh): on 4 December the phone took 8 s to move
// again, three stills in a row, each passage planned too soon and drawn late. Checks:
//   1 a moving passage was up before the screen went off (the run itself works)
//   2 nothing was offered while the screen was off (nothing drawn that no one sees)
//   3 within 1.5 s of the screen coming on, something showing where the song is: a still of it, or a passage
//     starting with it
//   4 within 2 s, a moving passage again, starting within half a second of the song, with one still at most before it
//     (4 December, the phone: 3.2 s with a first passage of 6 to 8 s; now a short one, then longer ones)
//   5 from then on it keeps moving: every passage after it on time (within half a second of the song) and no still,
//     the short ones after the wake each handing over to the next
// The log ends with "lockwake checks: n of 5 right -- PASS".
#import <MediaPlayer/MediaPlayer.h>
#import <UIKit/UIKit.h>
#import <notify.h>
#import <objc/runtime.h>
#import "Shared/Player/PlayerState.h"

extern CFAbsoluteTime HarnessStartedAt;
extern NSMutableDictionary<NSString *, NSNumber *> *HarnessClipStarts;
extern void (^HarnessOffered)(MPMediaItemAnimatedArtwork *artwork);
extern id<SGPlayerStateObserver> HarnessObserver;
NSInteger HarnessPositionMs(void);

typedef void (^PreviewHandler)(CGSize, void (^)(UIImage *));
typedef void (^VideoHandler)(CGSize, void (^)(NSURL *));

@interface HarnessOffer : NSObject
@property (nonatomic, copy) NSString *artworkID;
@property (nonatomic, copy) PreviewHandler preview;
@property (nonatomic, copy) VideoHandler video;
@property (nonatomic) NSInteger offeredAtMs;
@end
@implementation HarnessOffer
@end

@interface HarnessShown : NSObject
@property (nonatomic, copy) NSString *artworkID;
@property (nonatomic) NSInteger atMs;
@end
@implementation HarnessShown
@end

static NSMapTable *sg_handlers;                   // artwork -> HarnessOffer
static NSMutableArray<HarnessOffer *> *sg_offers;
static NSMutableArray<HarnessShown *> *sg_shown;
static NSString *sg_latest;
static BOOL sg_dark;
static int sg_screen = -1;
static id (*origInit)(id, SEL, NSString *, id, id);

static id spyInit(id self, SEL _cmd, NSString *artworkID, id preview, id video) {
    id made = origInit(self, _cmd, artworkID, preview, video);
    HarnessOffer *offer = [HarnessOffer new];
    offer.artworkID = artworkID;
    offer.preview = preview;
    offer.video = video;
    [sg_handlers setObject:offer forKey:made];
    return made;
}

// Spotify stays in the background: the lock screen is up.
static UIApplicationState backgroundState(id self, SEL _cmd) { return UIApplicationStateBackground; }

// A passage's start, from its ID (trk-p123-...: 12.3 s); -1 for a still.
static double passageStart(NSString *artworkID) {
    static NSRegularExpression *pattern;
    if (!pattern) pattern = [NSRegularExpression regularExpressionWithPattern:@"-p([0-9]+)-" options:0 error:nil];
    NSTextCheckingResult *match = [pattern firstMatchInString:artworkID options:0 range:NSMakeRange(0, artworkID.length)];
    return match ? [[artworkID substringWithRange:[match rangeAtIndex:1]] doubleValue] / 10.0 : -1;
}

static void lockScreenAsks(HarnessOffer *offer) {
    if (sg_dark || ![offer.artworkID isEqualToString:sg_latest]) return;
    offer.preview(CGSizeMake(300, 400), ^(UIImage *image) {});
    offer.video(CGSizeMake(300, 400), ^(NSURL *file) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!file || sg_dark || ![offer.artworkID isEqualToString:sg_latest]) return;
            HarnessShown *shown = [HarnessShown new];
            shown.artworkID = offer.artworkID;
            shown.atMs = HarnessPositionMs() + 120;
            [sg_shown addObject:shown];
            double from = passageStart(offer.artworkID);
            NSLog(@"[harness] shown %@ at %ld ms%@", shown.artworkID, (long)shown.atMs,
                  from >= 0 ? [NSString stringWithFormat:@", %ld ms off the song", (long)(shown.atMs - llround(from * 1000))] : @"");
        });
    });
}

static void offered(MPMediaItemAnimatedArtwork *artwork) {
    HarnessOffer *offer = [sg_handlers objectForKey:artwork];
    if (!offer) return;
    offer.offeredAtMs = HarnessPositionMs();
    [sg_offers addObject:offer];
    sg_latest = offer.artworkID;
    NSLog(@"[harness] offered %@ at %ld ms%@", offer.artworkID, (long)offer.offeredAtMs, sg_dark ? @" (screen off)" : @"");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        lockScreenAsks(offer);
    });
}

static void setScreen(BOOL dark) {
    sg_dark = dark;
    notify_set_state(sg_screen, dark ? 1 : 0);
    notify_post("pw.taurus.lockwake.blanked");
    NSLog(@"[harness] the screen went %@ at %ld ms", dark ? @"off" : @"on", (long)HarnessPositionMs());
}

static UIImage *coverImage(void) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64, 64)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.systemRedColor setFill];
        UIRectFill(CGRectMake(0, 0, 64, 32));
        [UIColor.systemBlueColor setFill];
        UIRectFill(CGRectMake(0, 32, 64, 32));
    }];
}

static void at(double seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic) UIWindow *window;
@end

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    self.window.rootViewController.view.backgroundColor = UIColor.blackColor;
    [self.window makeKeyAndVisible];
    if (@available(iOS 26.0, *)) {
        [self performSelector:@selector(run) withObject:nil afterDelay:0.5];
    } else {
        NSLog(@"[harness] lockwake checks: 0 of 5 right -- FAIL (needs iOS 26)");
    }
    return YES;
}

- (void)run API_AVAILABLE(ios(26.0)) {
    sg_handlers = [NSMapTable weakToStrongObjectsMapTable];
    sg_offers = [NSMutableArray array];
    sg_shown = [NSMutableArray array];
    HarnessClipStarts = [NSMutableDictionary dictionary];
    Method init = class_getInstanceMethod(MPMediaItemAnimatedArtwork.class,
        @selector(initWithArtworkID:previewImageRequestHandler:videoAssetFileURLRequestHandler:));
    origInit = (id (*)(id, SEL, NSString *, id, id))method_setImplementation(init, (IMP)spyInit);
    HarnessOffered = ^(MPMediaItemAnimatedArtwork *artwork) { offered(artwork); };
    method_setImplementation(class_getInstanceMethod(UIApplication.class, @selector(applicationState)), (IMP)backgroundState);
    notify_register_check("pw.taurus.lockwake.blanked", &sg_screen);
    notify_set_state(sg_screen, 0);

    UIImage *cover = coverImage();
    MPMediaItemArtwork *artwork = [[MPMediaItemArtwork alloc] initWithBoundsSize:cover.size
        requestHandler:^UIImage *(CGSize size) { return cover; }];
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = @{MPMediaItemPropertyTitle: @"Song", MPMediaItemPropertyArtwork: artwork};
    HarnessStartedAt = CFAbsoluteTimeGetCurrent();
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:UIApplication.sharedApplication];
    [HarnessObserver playerStateDidChange:SGPlayerState()];

    __block NSInteger offAt = 0, onAt = 0;
    at(11.0, ^{
        offAt = HarnessPositionMs();
        setScreen(YES);
    });
    at(16.0, ^{
        onAt = HarnessPositionMs();
        setScreen(NO);
        // The lock screen shows what it had, paused, unless something new is offered.
    });
    at(30.0, ^{
        NSUInteger checks = 0, failures = 0;
        NSMutableArray *wrong;

        // 1
        wrong = [NSMutableArray array];
        HarnessShown *before = nil;
        for (HarnessShown *shown in sg_shown)
            if (shown.atMs < offAt && passageStart(shown.artworkID) >= 0) before = shown;
        if (!before) [wrong addObject:@"no moving passage was up before the screen went off"];
        checks++;
        if (wrong.count) failures++;
        NSLog(@"[harness] check 1 before the screen went off: %@ -- %@", before.artworkID ?: @"nothing moving",
              wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

        // 2
        wrong = [NSMutableArray array];
        NSUInteger dark = 0;
        for (HarnessOffer *offer in sg_offers)
            if (offer.offeredAtMs > offAt + 50 && offer.offeredAtMs < onAt) dark++;
        if (dark) [wrong addObject:[NSString stringWithFormat:@"%lu offered with the screen off", (unsigned long)dark]];
        checks++;
        if (wrong.count) failures++;
        NSLog(@"[harness] check 2 with the screen off: %lu offers -- %@", (unsigned long)dark,
              wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

        // 3
        wrong = [NSMutableArray array];
        HarnessShown *first = nil;
        for (HarnessShown *shown in sg_shown) if (shown.atMs >= onAt) { first = shown; break; }
        double firstFrom = first ? passageStart(first.artworkID) : -1;
        NSInteger firstOff = firstFrom >= 0 ? first.atMs - llround(firstFrom * 1000) : 0;
        if (!first) [wrong addObject:@"nothing new shown after the screen came on: the paused clip stayed"];
        else if (first.atMs - onAt > 1500) [wrong addObject:[NSString stringWithFormat:@"the paused clip stayed %ld ms", (long)(first.atMs - onAt)]];
        if (first && labs(firstOff) > 500) [wrong addObject:[NSString stringWithFormat:@"what came started %ld ms off the song", (long)firstOff]];
        checks++;
        if (wrong.count) failures++;
        NSLog(@"[harness] check 3 the screen on: %@ shown %ld ms after -- %@", first.artworkID ?: @"nothing", (long)(first.atMs - onAt),
              wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

        // 4
        wrong = [NSMutableArray array];
        HarnessShown *moving = nil;
        for (HarnessShown *shown in sg_shown) if (shown.atMs >= onAt && passageStart(shown.artworkID) >= 0) { moving = shown; break; }
        NSInteger movingOff = moving ? moving.atMs - llround(passageStart(moving.artworkID) * 1000) : 0;
        NSUInteger stills = 0;
        for (HarnessShown *shown in sg_shown)
            if (shown.atMs >= onAt && (!moving || shown.atMs < moving.atMs) && passageStart(shown.artworkID) < 0) stills++;
        if (!moving) [wrong addObject:@"no moving passage after the screen came on"];
        else if (moving.atMs - onAt > 2000) [wrong addObject:[NSString stringWithFormat:@"moving again only %ld ms after", (long)(moving.atMs - onAt)]];
        if (moving && labs(movingOff) > 500) [wrong addObject:[NSString stringWithFormat:@"started %ld ms off the song", (long)movingOff]];
        if (stills > 1) [wrong addObject:[NSString stringWithFormat:@"%lu stills before it: passages planned too soon", (unsigned long)stills]];
        checks++;
        if (wrong.count) failures++;
        NSLog(@"[harness] check 4 moving again: %@ %ld ms after, %ld ms off the song, %lu still(s) before -- %@", moving.artworkID ?: @"nothing",
              (long)(moving.atMs - onAt), (long)movingOff, (unsigned long)stills, wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

        // 5
        wrong = [NSMutableArray array];
        NSUInteger after = 0, stillsAfter = 0;
        NSInteger worst = 0;
        for (HarnessShown *shown in sg_shown) {
            if (!moving || shown.atMs <= moving.atMs) continue;
            double start = passageStart(shown.artworkID);
            if (start < 0) {
                stillsAfter++;
                continue;
            }
            after++;
            NSInteger off = shown.atMs - llround(start * 1000);
            if (labs(off) > labs(worst)) worst = off;
        }
        if (after < 2) [wrong addObject:[NSString stringWithFormat:@"only %lu passage(s) after it in %ld ms", (unsigned long)after,
                                         (long)(HarnessPositionMs() - moving.atMs)]];
        if (stillsAfter) [wrong addObject:[NSString stringWithFormat:@"%lu still(s) after it: a passage came late", (unsigned long)stillsAfter]];
        if (labs(worst) > 500) [wrong addObject:[NSString stringWithFormat:@"one started %ld ms off the song", (long)worst]];
        checks++;
        if (wrong.count) failures++;
        NSLog(@"[harness] check 5 keeps moving: %lu passage(s) after, the furthest %ld ms off the song, %lu still(s) -- %@",
              (unsigned long)after, (long)worst, (unsigned long)stillsAfter, wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

        NSLog(@"[harness] lockwake checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
              failures ? @"FAIL" : @"PASS");
    });
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
