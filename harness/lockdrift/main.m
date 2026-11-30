// Lock-screen lyrics against the song (Shared/LockScreenLyrics/LyricsArtwork.x), with the harness playing the lock
// screen: each artwork offered is asked for its video a tenth of a second later (or late, where a check says so), and
// the clip it gets back is "shown" 120 ms after the answer. A clip's first frame is a song time (stubs.m notes it as
// the clip is written), so each clip shown is measured against where the song is as it starts. Checks:
//   1 the cover comes after the first lines went out over none: they are offered again under new IDs, and the old
//     clips' files are left for the lock screen that may be opening them (a launch's lines were redrawn under the
//     same IDs with their files deleted, and the lock screen kept the plain cover until the star was switched again)
//   2 the lyrics switched off and on mid-line, the line's clip drawn and ready: what shows starts with the song (the
//     ready clip from the line's start was handed over, seconds behind the song all line long)
//   3 the lock screen asks for a line's clip 1.5 s late: the line is put right with a clip that starts with the song
//   4 an ask for a clip no longer shown is answered with a clip, not nothing (nothing, and the lock screen gave up)
// The log ends with "lockdrift checks: n of 4 right -- PASS".
#import <MediaPlayer/MediaPlayer.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Shared/Player/PlayerState.h"

extern BOOL HarnessLyricsOn;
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
@property (nonatomic) NSInteger atMs, driftMs;
@end
@implementation HarnessShown
@end

static NSMapTable *sg_handlers;                   // artwork -> HarnessOffer
static NSMutableArray<HarnessOffer *> *sg_offers;
static NSMutableArray<HarnessShown *> *sg_shown;
static NSString *sg_latest;
static NSSet<NSString *> *sg_lateLines;           // ID prefixes asked for late, the first time
static NSMutableSet<NSString *> *sg_askedLate;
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

static void lockScreenAsks(HarnessOffer *offer) {
    offer.preview(CGSizeMake(300, 400), ^(UIImage *image) {});
    offer.video(CGSizeMake(300, 400), ^(NSURL *file) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![offer.artworkID isEqualToString:sg_latest]) return;
            NSNumber *start;
            @synchronized (HarnessClipStarts) { start = HarnessClipStarts[file.path]; }
            HarnessShown *shown = [HarnessShown new];
            shown.artworkID = offer.artworkID;
            shown.atMs = HarnessPositionMs() + 120;
            shown.driftMs = start && start.integerValue >= 0 ? shown.atMs - start.integerValue : 99999;
            [sg_shown addObject:shown];
            NSLog(@"[harness] shown %@ at %ld ms, %ld ms off the song", shown.artworkID, (long)shown.atMs, (long)shown.driftMs);
        });
    });
}

static void offered(MPMediaItemAnimatedArtwork *artwork) {
    HarnessOffer *offer = [sg_handlers objectForKey:artwork];
    if (!offer) return;
    offer.offeredAtMs = HarnessPositionMs();
    [sg_offers addObject:offer];
    sg_latest = offer.artworkID;
    NSLog(@"[harness] offered %@ at %ld ms", offer.artworkID, (long)offer.offeredAtMs);
    double wait = 0.1;
    for (NSString *prefix in sg_lateLines) {
        if (![offer.artworkID hasPrefix:prefix] || [offer.artworkID containsString:@"-j"] || [sg_askedLate containsObject:prefix]) continue;
        [sg_askedLate addObject:prefix];
        wait = 1.5;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        lockScreenAsks(offer);
    });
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

static HarnessShown *firstShownAfter(NSInteger ms, NSString *prefix) {
    for (HarnessShown *shown in sg_shown)
        if (shown.atMs >= ms && (!prefix || [shown.artworkID hasPrefix:prefix])) return shown;
    return nil;
}

static HarnessShown *lastShownWith(NSString *prefix) {
    HarnessShown *found = nil;
    for (HarnessShown *shown in sg_shown)
        if ([shown.artworkID hasPrefix:prefix]) found = shown;
    return found;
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
        NSLog(@"[harness] lockdrift checks: 0 of 4 right -- FAIL (needs iOS 26)");
    }
    return YES;
}

- (void)run API_AVAILABLE(ios(26.0)) {
    sg_handlers = [NSMapTable weakToStrongObjectsMapTable];
    sg_offers = [NSMutableArray array];
    sg_shown = [NSMutableArray array];
    sg_askedLate = [NSMutableSet set];
    sg_lateLines = [NSSet setWithObject:@"trk-2-"];
    HarnessClipStarts = [NSMutableDictionary dictionary];
    Method init = class_getInstanceMethod(MPMediaItemAnimatedArtwork.class,
        @selector(initWithArtworkID:previewImageRequestHandler:videoAssetFileURLRequestHandler:));
    origInit = (id (*)(id, SEL, NSString *, id, id))method_setImplementation(init, (IMP)spyInit);
    HarnessOffered = ^(MPMediaItemAnimatedArtwork *artwork) { offered(artwork); };

    HarnessStartedAt = CFAbsoluteTimeGetCurrent();
    [HarnessObserver playerStateDidChange:SGPlayerState()];

    __block NSUInteger offersBeforeCover = 0;
    __block NSString *firstFile = nil;
    __block NSInteger coverAt = 0;
    at(2.0, ^{
        offersBeforeCover = sg_offers.count;
        NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        NSURL *folder = [caches URLByAppendingPathComponent:@"spoti.pw/Lyrics" isDirectory:YES];
        firstFile = sg_offers.count ? [folder URLByAppendingPathComponent:[sg_offers.firstObject.artworkID stringByAppendingPathExtension:@"mov"]].path : nil;
        UIImage *cover = coverImage();
        MPMediaItemArtwork *artwork = [[MPMediaItemArtwork alloc] initWithBoundsSize:cover.size
            requestHandler:^UIImage *(CGSize size) { return cover; }];
        MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = @{MPMediaItemPropertyTitle: @"Song", MPMediaItemPropertyArtwork: artwork};
        coverAt = HarnessPositionMs();
        NSLog(@"[harness] the cover came at %ld ms", (long)coverAt);
    });
    at(5.0, ^{
        HarnessLyricsOn = NO;
        [HarnessObserver playerStateDidChange:SGPlayerState()];
        NSLog(@"[harness] lyrics off at %ld ms", (long)HarnessPositionMs());
    });
    __block NSInteger onAt = 0;
    at(6.5, ^{
        HarnessLyricsOn = YES;
        onAt = HarnessPositionMs();
        [HarnessObserver playerStateDidChange:SGPlayerState()];
        NSLog(@"[harness] lyrics on at %ld ms", (long)onAt);
    });
    __block NSURL *oldAnswer = nil;
    __block BOOL oldAnswered = NO;
    at(12.5, ^{
        HarnessOffer *first = sg_offers.firstObject;
        first.video(CGSizeMake(300, 400), ^(NSURL *file) {
            oldAnswer = file;
            oldAnswered = YES;
        });
    });
    at(16.0, ^{
        NSUInteger checks = 0, failures = 0;
        NSMutableArray *wrong;

        // 1
        wrong = [NSMutableArray array];
        HarnessOffer *redrawn = nil;
        for (NSUInteger i = offersBeforeCover; i < sg_offers.count; i++) {
            if ([sg_offers[i].artworkID hasSuffix:@"-g1"]) { redrawn = sg_offers[i]; break; }
        }
        if (!offersBeforeCover) [wrong addObject:@"no lines offered before the cover"];
        if (!redrawn) [wrong addObject:@"no lines offered again under new IDs after the cover"];
        if (redrawn && redrawn.offeredAtMs - coverAt > 2500) [wrong addObject:@"offered again over 2.5 s after the cover came"];
        if (firstFile && ![NSFileManager.defaultManager fileExistsAtPath:firstFile]) [wrong addObject:@"the first clip's file was deleted under the lock screen"];
        checks++;
        if (wrong.count) failures++;
        NSLog(@"[harness] check 1 the cover came late: %lu offers before it, then %@ at %ld ms -- %@", (unsigned long)offersBeforeCover,
              redrawn.artworkID ?: @"none", (long)redrawn.offeredAtMs, wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

        // 2
        wrong = [NSMutableArray array];
        HarnessShown *back = firstShownAfter(onAt, nil);
        if (!back) [wrong addObject:@"nothing shown after the lyrics came back on"];
        else if (labs(back.driftMs) > 400) [wrong addObject:[NSString stringWithFormat:@"started %ld ms off the song", (long)back.driftMs]];
        if (back && back.atMs - onAt > 4000) [wrong addObject:@"took over 4 s to come back"];
        checks++;
        if (wrong.count) failures++;
        NSLog(@"[harness] check 2 lyrics off and on mid-line: %@ shown %ld ms after, %ld ms off the song -- %@", back.artworkID ?: @"nothing",
              (long)(back.atMs - onAt), (long)back.driftMs, wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

        // 3
        wrong = [NSMutableArray array];
        HarnessShown *late = firstShownAfter(0, @"trk-2-");
        HarnessShown *fixed = lastShownWith(@"trk-2-");
        NSUInteger lineOffers = 0;
        for (HarnessOffer *offer in sg_offers) if ([offer.artworkID hasPrefix:@"trk-2-"]) lineOffers++;
        if (!late) [wrong addObject:@"line 2 never shown"];
        if (late && labs(late.driftMs) < 1000) [wrong addObject:@"the late ask was not late (harness)"];
        if (!fixed || fixed == late) [wrong addObject:@"not put right"];
        else if (labs(fixed.driftMs) > 400) [wrong addObject:[NSString stringWithFormat:@"put right %ld ms off the song", (long)fixed.driftMs]];
        if (lineOffers > 4) [wrong addObject:[NSString stringWithFormat:@"%lu offers for one line", (unsigned long)lineOffers]];
        checks++;
        if (wrong.count) failures++;
        NSLog(@"[harness] check 3 asked 1.5 s late: first %ld ms off, then %@ %ld ms off, %lu offers -- %@", (long)late.driftMs,
              fixed.artworkID ?: @"nothing", (long)fixed.driftMs, (unsigned long)lineOffers,
              wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

        // 4
        wrong = [NSMutableArray array];
        if (!oldAnswered) [wrong addObject:@"never answered"];
        else if (!oldAnswer) [wrong addObject:@"answered with nothing"];
        checks++;
        if (wrong.count) failures++;
        NSLog(@"[harness] check 4 asked for %@ after it was gone: %@ -- %@", sg_offers.firstObject.artworkID,
              oldAnswer.lastPathComponent ?: @"nothing", wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

        NSLog(@"[harness] lockdrift checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
              failures ? @"FAIL" : @"PASS");
    });
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
