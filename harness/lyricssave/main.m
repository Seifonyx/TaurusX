// Saving lyrics for offline (Shared/Lyrics/LyricsDownload.m, LyricsSaved.m, LyricsOfflinePage.m), run for real on
// stand-ins for Spotify's Web API and the lyrics loader (stubs.m). Checks:
//   - the pure parts: Liked Songs' links kept as one, the addresses that name a context, the counts' wording;
//   - a playlist saves every song it is missing, three at a time and no more, skipping songs saved already, and a second
//     start while it runs waits its turn (the same one twice is not queued twice);
//   - each saved playlist and album is remembered with its name and songs, with how many have lyrics, and says so;
//   - a downloaded page opened again soon after does not start again;
//   - a song kept as it played belongs to no playlist and is listed on its own;
//   - deleting an album's lyrics keeps the songs a saved playlist has too;
//   - stopping a run ends it at once and says where it stopped;
//   - a playlist whose next page is the same page is read once, not forever;
//   - the Saved Lyrics page lists what is saved, by name (its screenshot is kept).
// The log ends with "lyricssave checks: n of n right -- PASS".
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Lyrics/LyricsDownload.h"

extern NSMutableSet<NSString *> *HarnessSaved;
extern NSMutableArray<NSString *> *HarnessAsked;
extern NSUInteger HarnessMostInFlight;
extern double HarnessAnswerDelay;

static NSUInteger sg_checks, sg_failures;

static void check(NSString *name, BOOL right, NSString *detail) {
    sg_checks++;
    if (!right) sg_failures++;
    NSLog(@"[harness] check %lu %@: %@ -- %@", (unsigned long)sg_checks, name, detail, right ? @"ok" : @"WRONG");
    if (!right) NSLog(@"[harness] error: check %lu %@: %@", (unsigned long)sg_checks, name, detail);
}

// Runs `then` once `ready` answers YES, or after `seconds` whatever it says.
static void whenReady(BOOL (^ready)(void), double seconds, void (^then)(void)) {
    if (ready() || seconds <= 0) {
        then();
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        whenReady(ready, seconds - 0.05, then);
    });
}

static void eachView(UIView *view, void (^fn)(UIView *)) {
    fn(view);
    for (UIView *sub in view.subviews) eachView(sub, fn);
}

// Every text the page shows: its labels and its rows' content.
static NSString *textsIn(UIView *root) {
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    eachView(root, ^(UIView *view) {
        if ([view isKindOfClass:UILabel.class] && ((UILabel *)view).text.length) [texts addObject:((UILabel *)view).text];
        if ([view isKindOfClass:UITableViewCell.class]) {
            id content = ((UITableViewCell *)view).contentConfiguration;
            if ([content isKindOfClass:UIListContentConfiguration.class]) {
                UIListContentConfiguration *list = content;
                if (list.text) [texts addObject:list.text];
                if (list.secondaryText) [texts addObject:list.secondaryText];
            }
        }
    });
    return [texts componentsJoinedByString:@" | "];
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];

    [self checkPureParts];
    [self checkEmptyPage];
    // Saved before: t1 from an earlier run, p1 as it played.
    SGLyricsSavedTrackIDs();
    [HarnessSaved addObjectsFromArray:@[@"t1", @"p1"]];
    [self savePlaylist];
    return YES;
}

- (void)checkPureParts {
    BOOL liked = [SGLyricsDownloadContext(@"spotify:user:someone:collection") isEqualToString:@"spotify:collection:tracks"]
        && [SGLyricsDownloadContext(@"spotify:collection") isEqualToString:@"spotify:collection:tracks"]
        && [SGLyricsDownloadContext(@"spotify:playlist:PL1") isEqualToString:@"spotify:playlist:PL1"]
        && !SGLyricsDownloadContext(@"spotify:artist:A1");
    BOOL named = [SGLyricsDownloadNameAddress(@"spotify:playlist:PL1") isEqualToString:@"https://api.spotify.com/v1/playlists/PL1?fields=name"]
        && [SGLyricsDownloadNameAddress(@"spotify:album:AL1") isEqualToString:@"https://api.spotify.com/v1/albums/AL1"]
        && !SGLyricsDownloadNameAddress(@"spotify:collection:tracks");
    NSString *a = SGLyricsDownloadCount(12, 80), *b = SGLyricsDownloadCount(80, 80), *c = SGLyricsDownloadCount(1, 1), *d = SGLyricsDownloadCount(0, 1);
    BOOL counts = [a isEqualToString:@"12 of 80 songs"] && [b isEqualToString:@"80 songs"] && [c isEqualToString:@"1 song"]
        && [d isEqualToString:@"0 of 1 song"];
    check(@"Liked Songs kept as one, names asked for, counts worded", liked && named && counts,
          [NSString stringWithFormat:@"liked %d, named %d; %@ / %@ / %@ / %@", liked, named, a, b, c, d]);
}

- (void)savePlaylist {
    SGLyricsDownloadStart(@"spotify:playlist:PL1");
    SGLyricsDownloadStart(@"spotify:album:AL1");
    SGLyricsDownloadStart(@"spotify:playlist:PL1");
    SGLyricsDownloadStart(@"spotify:album:AL1");
    NSArray *waiting = SGLyricsDownloadWaiting();
    NSString *status = SGLyricsDownloadStatusFor(@"spotify:playlist:PL1"), *albumStatus = SGLyricsDownloadStatusFor(@"spotify:album:AL1");
    check(@"one at a time, the next waiting once", SGLyricsDownloading() && [waiting isEqual:@[@"spotify:album:AL1"]]
          && [status isEqualToString:@"Reading the songs"] && [albumStatus isEqualToString:@"Waiting"],
          [NSString stringWithFormat:@"waiting %@; playlist \"%@\", album \"%@\"", waiting, status, albumStatus]);

    __block BOOL sawProgress = NO;
    whenReady(^BOOL {
        NSString *now = SGLyricsDownloadStatusFor(@"spotify:playlist:PL1");
        if ([now hasPrefix:@"Saving, "]) sawProgress = YES;
        return !SGLyricsDownloading();
    }, 10, ^{ [self checkSaved:sawProgress]; });
}

- (void)checkSaved:(BOOL)sawProgress {
    NSArray *asked = [HarnessAsked copy];
    BOOL everySong = [asked isEqual:@[@"t2", @"t3", @"t4", @"t5", @"n6", @"t7", @"a1", @"a2"]];
    check(@"every missing song asked for, three at a time, none saved before asked again",
          everySong && HarnessMostInFlight == 3 && sawProgress,
          [NSString stringWithFormat:@"asked %@; at most %lu at once; progress shown %d", [asked componentsJoinedByString:@","],
           (unsigned long)HarnessMostInFlight, sawProgress]);

    NSDictionary *playlist = SGLyricsSavedContext(@"spotify:playlist:PL1"), *album = SGLyricsSavedContext(@"spotify:album:AL1");
    NSArray *contexts = SGLyricsSavedContexts();
    NSString *playlistStatus = SGLyricsDownloadStatusFor(@"spotify:playlist:PL1"), *albumStatus = SGLyricsDownloadStatusFor(@"spotify:album:AL1");
    BOOL right = [playlist[@"name"] isEqualToString:@"Night Drive"] && [playlist[@"songs"] count] == 7 && SGLyricsSavedCountIn(playlist) == 6
        && [album[@"name"] isEqualToString:@"Lune"] && [album[@"kind"] isEqualToString:@"Album"] && SGLyricsSavedCountIn(album) == 3
        && contexts.count == 2 && [contexts.firstObject[@"uri"] isEqualToString:@"spotify:album:AL1"]
        && [playlistStatus isEqualToString:@"Saved 6 of 7 songs"] && [albumStatus isEqualToString:@"Saved 3 songs"];
    check(@"each saved playlist remembered by name, with its songs and how many have lyrics", right,
          [NSString stringWithFormat:@"playlist %@ %lu songs %lu saved \"%@\"; album %@ %@ %lu saved \"%@\"; %lu kept, newest %@",
           playlist[@"name"], (unsigned long)[playlist[@"songs"] count], (unsigned long)SGLyricsSavedCountIn(playlist), playlistStatus,
           album[@"name"], album[@"kind"], (unsigned long)SGLyricsSavedCountIn(album), albumStatus, (unsigned long)contexts.count,
           contexts.firstObject[@"uri"]]);

    SGLyricsDownloadCatchUp(@"spotify:playlist:PL1");
    check(@"a downloaded page opened again soon after does not start again", !SGLyricsDownloading(),
          [NSString stringWithFormat:@"downloading %d", SGLyricsDownloading()]);

    NSArray *loose = SGLyricsLooseTrackIDs();
    check(@"a song kept as it played is listed on its own", [loose isEqual:@[@"p1"]], [loose componentsJoinedByString:@","]);

    [self showPageThen:^{
        SGLyricsForgetContext(@"spotify:album:AL1");
        BOOL kept = [HarnessSaved containsObject:@"t7"] && ![HarnessSaved containsObject:@"a1"] && ![HarnessSaved containsObject:@"a2"]
            && !SGLyricsSavedContext(@"spotify:album:AL1") && SGLyricsSavedContext(@"spotify:playlist:PL1");
        check(@"deleting an album's lyrics keeps the songs a saved playlist has", kept,
              [NSString stringWithFormat:@"saved now %@", [[HarnessSaved.allObjects sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","]]);
        [self stopRun];
    }];
}

// With nothing saved yet, the Saved Lyrics page shows Vesper's pixel player above its note, in the page's middle.
- (void)checkEmptyPage {
    UIViewController *page = SGLyricsOfflineCacheSection().rows.firstObject.page();
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
    navigation.view.frame = self.window.rootViewController.view.bounds;
    [self.window.rootViewController.view addSubview:navigation.view];
    [navigation.view layoutIfNeeded];
    __block UIView *art = nil;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:navigation.view];
    while (stack.count) {
        UIView *view = stack.lastObject; [stack removeLastObject];
        if ([view.accessibilityIdentifier isEqualToString:@"vesper.art"]) art = view;
        [stack addObjectsFromArray:view.subviews];
    }
    CGRect frame = art ? [art convertRect:art.bounds toView:navigation.view] : CGRectZero;
    NSString *texts = textsIn(navigation.view);
    check(@"nothing saved: Vesper's pixel player above the note", art && [texts containsString:@"Nothing saved yet"] &&
          CGRectIntersectsRect(frame, navigation.view.bounds) && fabs(CGRectGetMidX(frame) - CGRectGetMidX(navigation.view.bounds)) <= 1,
          [NSString stringWithFormat:@"art %@ at %@ | %@", art ? @"shown" : @"missing", NSStringFromCGRect(frame), texts]);
    [navigation.view removeFromSuperview];
}

- (void)showPageThen:(void (^)(void))then {
    SGModSection *offline = SGLyricsOfflineCacheSection();
    UIViewController *page = offline.rows.firstObject.page();
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
    navigation.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    navigation.view.frame = self.window.rootViewController.view.bounds;
    [self.window.rootViewController addChildViewController:navigation];
    [self.window.rootViewController.view addSubview:navigation.view];
    [navigation didMoveToParentViewController:self.window.rootViewController];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [navigation.view layoutIfNeeded];
        NSString *texts = textsIn(navigation.view);
        BOOL right = [offline.rows.firstObject.title isEqualToString:@"Saved lyrics"] && [texts containsString:@"Night Drive"]
            && [texts containsString:@"Playlist · 6 of 7 songs"] && [texts containsString:@"Lune"] && [texts containsString:@"Songs you played"];
        check(@"the Saved Lyrics page lists each playlist by name and the songs played", right, texts);
        NSLog(@"[harness] keep the screenshot");
        then();
    });
}

- (void)stopRun {
    HarnessAnswerDelay = 1.0;
    SGLyricsDownloadStart(@"spotify:playlist:PL2");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGLyricsDownloadRun run = {nil, nil, 0, 0};
        BOOL running = SGLyricsDownloadCurrent(&run);
        NSString *name = running ? run.name : nil;
        SGLyricsDownloadStop(@"spotify:playlist:PL2");
        NSString *status = SGLyricsDownloadStatusFor(@"spotify:playlist:PL2");
        NSDictionary *kept = SGLyricsSavedContext(@"spotify:playlist:PL2");
        BOOL right = running && [name isEqualToString:@"Long Drive"] && !SGLyricsDownloading() && [status isEqualToString:@"Stopped at 0 of 30 songs"]
            && [kept[@"songs"] count] == 30 && !kept[@"date"];
        check(@"stopping ends the run at once and says where", right,
              [NSString stringWithFormat:@"was running %d as \"%@\"; now %d, \"%@\"; kept %lu songs, dated %d", running, name,
               SGLyricsDownloading(), status, (unsigned long)[kept[@"songs"] count], kept[@"date"] != nil]);
        // A late answer for a stopped run changes nothing.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            check(@"a late answer after stopping starts nothing", !SGLyricsDownloading()
                  && [SGLyricsDownloadStatusFor(@"spotify:playlist:PL2") isEqualToString:@"Stopped at 0 of 30 songs"],
                  SGLyricsDownloadStatusFor(@"spotify:playlist:PL2"));
            [self readLoop];
        });
    });
}

// A playlist whose next page is the same page again (as the stand-in for a playlist's second page once answered): the
// songs are read once and saved, not read forever with the run stuck on "Reading the songs".
- (void)readLoop {
    HarnessAnswerDelay = 0.05;
    SGLyricsDownloadStart(@"spotify:playlist:PL3");
    whenReady(^BOOL { return !SGLyricsDownloading(); }, 3, ^{
        NSDictionary *kept = SGLyricsSavedContext(@"spotify:playlist:PL3");
        check(@"a page that names itself as the next ends the reading", !SGLyricsDownloading() && [kept[@"songs"] count] == 1,
              [NSString stringWithFormat:@"downloading %d; kept %lu songs; \"%@\"", SGLyricsDownloading(),
               (unsigned long)[kept[@"songs"] count], SGLyricsDownloadStatusFor(@"spotify:playlist:PL3")]);
        NSLog(@"[harness] lyricssave checks: %lu of %lu right -- %@", (unsigned long)(sg_checks - sg_failures),
              (unsigned long)sg_checks, sg_failures ? @"FAIL" : @"PASS");
    });
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
