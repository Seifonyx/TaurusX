// The test runner (App/TestRunner/TestRunner.m), as the developer's computer uses it: a test-run.json put in
// Documents/spoti.pw is run, its taps made as a finger's on the app's own views, and a results file written. Checks:
//   1 with Test builds off, a run put there is left alone
//   2 with it on, the run is taken (the file goes) and its tap reaches the button by its title, as a finger's
//   3 the results file has each step, the tap, a recorded frame log in which the bar's change shows, and "== done"
//   4 a step it does not know ends the run with "== failed at step n"
//   5 a shot step saves a JPEG picture of the screen beside the results
//   6 an ask step says on the banner what to do, and the run goes on once that is on the screen; asked for something
//     never done, the run stops saying so
//   7 on video (allowed here; refused, as when the owner says no, for 1-6): each step says where in the video it began,
//     a shot is the moment in it and no picture, and the results end naming the video
//   8 a lockclips step sends the lock screen's newest clips (Caches/spoti.pw/Lyrics/*.mov), oldest first, as
//     <id>-lock-<k>.mp4, and nothing else from that folder
//   9 an ask outlasts the app being busy: the main thread held 6.5 s while it waits, the run goes on and finishes,
//     saying how long the app was busy (on the phone it ended the run), and the freeze watch logs where main was stuck
//  10 an ask's seconds go on while the phone sleeps: 40 s of sleep in an ask of 30 ends it at once, the results sent
//     (the phone locked through an ask of 300 s ended it 17 minutes on)
// The log ends with "testrunner checks: n of 10 right -- PASS".
#import <UIKit/UIKit.h>
#import "TestRunner.h"

extern NSString *const SGKeyUpdateTestBuilds;
extern BOOL HarnessVideoAllowed;
extern NSMutableArray<NSString *> *HarnessLongLogs;
extern double SGTestRunnerSlept;

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic) NSUInteger taps;
@property (nonatomic) BOOL askShown, askWent;
@property (nonatomic, strong) NSTimer *watch;
@property (nonatomic) CFAbsoluteTime putAt;
@end

static NSUInteger checks, failures;

static void check(BOOL right, NSString *what) {
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check %lu %@ -- %@", (unsigned long)checks, what, right ? @"ok" : @"WRONG");
}

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:@"Death Metal" forState:UIControlStateNormal];
    button.frame = CGRectMake(95, 300, 200, 60);
    [button addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    [self.window.rootViewController.view addSubview:button];
    [self.window makeKeyAndVisible];
    [NSFileManager.defaultManager createDirectoryAtPath:SGTestRunFolder() withIntermediateDirectories:YES attributes:nil error:nil];
    [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyUpdateTestBuilds];
    // The run starts without the Start prompt here (no one to tap it).
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"spotifyglass.testrunner.startWithoutAsking"];
    [self put:@{@"id": @"tap-1", @"steps": @[@{@"do": @"tap", @"text": @"Death Metal"}, @{@"do": @"wait", @"s": @0.3},
                                             @{@"do": @"record", @"s": @0.4, @"label": @"after the tap"}, @{@"do": @"state"}]}];
    [self performSelector:@selector(first) withObject:nil afterDelay:2.5];
    return YES;
}

- (void)tapped {
    self.taps++;
}

- (NSString *)request {
    return [SGTestRunFolder() stringByAppendingPathComponent:@"test-run.json"];
}

- (void)put:(NSDictionary *)run {
    [[NSJSONSerialization dataWithJSONObject:run options:0 error:nil] writeToFile:self.request atomically:YES];
}

- (NSString *)results:(NSString *)name {
    return [NSString stringWithContentsOfFile:[[SGTestRunFolder() stringByAppendingPathComponent:@"test-results"]
                                               stringByAppendingPathComponent:name] encoding:NSUTF8StringEncoding error:nil];
}

- (void)first {
    BOOL left = [NSFileManager.defaultManager fileExistsAtPath:self.request];
    check(left && self.taps == 0, [NSString stringWithFormat:@"Test builds off: run left there %d, taps %lu", left, (unsigned long)self.taps]);
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyUpdateTestBuilds];
    [self performSelector:@selector(second) withObject:nil afterDelay:4];
}

- (void)second {
    BOOL taken = ![NSFileManager.defaultManager fileExistsAtPath:self.request];
    check(taken && self.taps == 1, [NSString stringWithFormat:@"Test builds on: run taken %d, the button tapped %lu time(s) (1)", taken,
                                    (unsigned long)self.taps]);
    [self checkResultsTries:0];
}

// The run's results once it has ended, looked for every quarter second for up to 6 s: on a slow runner the run can
// still be writing them 4 s on.
- (void)checkResultsTries:(int)tries {
    NSString *out = [self results:@"tap-1.txt"] ?: @"";
    if (![out containsString:@"== "] && tries < 24) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self checkResultsTries:tries + 1];
        });
        return;
    }
    NSLog(@"[harness] results:\n%@", out);
    BOOL full = [out containsString:@"step 1: tap"] && [out containsString:@"tapped 195,330"] && [out containsString:@"step 3: record (after the tap)"]
        && [out containsString:@"\"Death Metal\"@0,0 | mod cover"] && [out containsString:@"== done"];
    check(full, @"the results: each step, the tap, the frames with the bar's change, done");
    [self put:@{@"id": @"bad-1", @"steps": @[@{@"do": @"wait", @"s": @0.1}, @{@"do": @"fly"}]}];
    [self performSelector:@selector(third) withObject:nil afterDelay:3];
}

- (void)third {
    NSString *out = [self results:@"bad-1.txt"] ?: @"";
    check([out containsString:@"== failed at step 2: unknown step \"fly\""], @"an unknown step ends the run as failed at it");
    [self put:@{@"id": @"shot-1", @"steps": @[@{@"do": @"shot"}]}];
    [self performSelector:@selector(fourth) withObject:nil afterDelay:3];
}

- (void)fourth {
    NSString *out = [self results:@"shot-1.txt"] ?: @"";
    NSString *file = [[SGTestRunFolder() stringByAppendingPathComponent:@"test-results"] stringByAppendingPathComponent:@"shot-1-shot-1.jpg"];
    NSData *jpeg = [NSData dataWithContentsOfFile:file];
    UIImage *picture = jpeg ? [UIImage imageWithData:jpeg] : nil;
    const unsigned char *bytes = jpeg.bytes;
    BOOL isJPEG = jpeg.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8;
    check([out containsString:@"shot 1: shot-1-shot-1.jpg"] && [out containsString:@"== done"] && isJPEG &&
          picture.size.width * picture.scale >= self.window.bounds.size.width,
          [NSString stringWithFormat:@"a shot step saves a picture of the screen beside the results: %@ %lu bytes, %.0fx%.0f px", isJPEG ? @"JPEG" : @"no JPEG",
           (unsigned long)jpeg.length, picture.size.width * picture.scale, picture.size.height * picture.scale]);
    // An ask: when the banner says it, the box is opened (shown) a little later, as a person would.
    [self put:@{@"id": @"ask-1", @"steps": @[@{@"do": @"ask", @"text": @"Open the box", @"until": @{@"id": @"harness.box"}, @"s": @20},
                                             @{@"do": @"wait", @"s": @0.1}]}];
    __weak HarnessDelegate *weakSelf = self;
    self.watch = [NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *timer) {
        HarnessDelegate *me = weakSelf;
        if (!me || me.askShown) return;
        NSMutableArray<UIWindow *> *windows = [NSMutableArray array];
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
            if ([scene isKindOfClass:UIWindowScene.class]) [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
        for (UIWindow *window in windows) {
            if (window == me.window) continue;
            NSMutableArray<UIView *> *views = [NSMutableArray arrayWithObject:window];
            while (views.count) {
                UIView *view = views.lastObject;
                [views removeLastObject];
                if ([view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqualToString:@"Open the box"] && view.window) me.askShown = YES;
                [views addObjectsFromArray:view.subviews];
            }
        }
        if (me.askShown) {
            [timer invalidate];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UIView *box = [[UIView alloc] initWithFrame:CGRectMake(40, 500, 120, 80)];
                box.backgroundColor = UIColor.grayColor;
                box.accessibilityIdentifier = @"harness.box";
                [me.window.rootViewController.view addSubview:box];
            });
        }
    }];
    [self performSelector:@selector(fifth) withObject:nil afterDelay:9];
}

- (void)fifth {
    [self.watch invalidate];
    NSString *out = [self results:@"ask-1.txt"] ?: @"";
    NSRange done = [out rangeOfString:@"  done after "];
    double after = done.location != NSNotFound ? [[out substringFromIndex:NSMaxRange(done)] doubleValue] : -1;
    BOOL went = done.location != NSNotFound && after >= 0.5 && after < 8 && [out containsString:@"step 2: wait"] && [out containsString:@"== done"];
    [self put:@{@"id": @"ask-2", @"steps": @[@{@"do": @"ask", @"text": @"Open nothing", @"until": @{@"id": @"harness.never"}, @"s": @1}]}];
    self.askWent = went;
    NSLog(@"[harness] ask-1 results:\n%@", out);
    [self performSelector:@selector(sixth) withObject:nil afterDelay:4];
}

- (void)sixth {
    NSString *out = [self results:@"ask-2.txt"] ?: @"";
    BOOL stopped = [out containsString:@"== failed at step 1: \"Open nothing\" was not done in 1 s"];
    check(self.askShown && self.askWent && stopped,
          [NSString stringWithFormat:@"an ask: the banner said it %d, the run went on once it was done %d, never done it stopped %d",
           self.askShown, self.askWent, stopped]);
    // On video: the run's steps say where in it they began, a shot is a moment in it (no picture), the end names it.
    HarnessVideoAllowed = YES;
    [self put:@{@"id": @"video-1", @"steps": @[@{@"do": @"wait", @"s": @0.3}, @{@"do": @"shot"}]}];
    [self performSelector:@selector(seventh) withObject:nil afterDelay:3];
}

- (void)seventh {
    NSString *out = [self results:@"video-1.txt"] ?: @"";
    NSLog(@"[harness] video-1 results:\n%@", out);
    NSString *picture = [[SGTestRunFolder() stringByAppendingPathComponent:@"test-results"] stringByAppendingPathComponent:@"video-1-shot-1.jpg"];
    NSRange at = [out rangeOfString:@"shot 1: at "];
    double moment = at.location != NSNotFound ? [[out substringFromIndex:NSMaxRange(at)] doubleValue] : -1;
    BOOL right = [out containsString:@"video: the run is recorded"] && [out containsString:@"step 2: shot @ "]
        && moment >= 0.25 && moment < 2 && ![NSFileManager.defaultManager fileExistsAtPath:picture]
        && [out containsString:@"== done"] && [out containsString:@"== video: video-1-video.mp4, "];
    check(right, [NSString stringWithFormat:@"on video, a shot is the moment in it (%.2f s), no picture, the video named at the end", moment]);
    // The lock screen's clips: three passages made 30, 20 and 10 s ago and a line clip (.mp4, not one of them).
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *lyrics = [caches URLByAppendingPathComponent:@"spoti.pw/Lyrics" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:lyrics withIntermediateDirectories:YES attributes:nil error:nil];
    NSArray<NSString *> *names = @[@"t-p100-w.mov", @"t-p200-w.mov", @"t-pb300-w.mov", @"t-line.mp4"];
    NSArray<NSNumber *> *ages = @[@30, @20, @10, @5];
    for (NSUInteger i = 0; i < names.count; i++) {
        NSString *file = [lyrics URLByAppendingPathComponent:names[i]].path;
        [[names[i] dataUsingEncoding:NSUTF8StringEncoding] writeToFile:file atomically:YES];
        [NSFileManager.defaultManager setAttributes:@{NSFileModificationDate: [NSDate dateWithTimeIntervalSinceNow:-ages[i].doubleValue]}
                                       ofItemAtPath:file error:nil];
    }
    [self put:@{@"id": @"lock-1", @"video": @NO, @"steps": @[@{@"do": @"lockclips", @"n": @2}]}];
    [self performSelector:@selector(eighth) withObject:nil afterDelay:3];
}

- (void)eighth {
    NSString *out = [self results:@"lock-1.txt"] ?: @"";
    NSLog(@"[harness] lock-1 results:\n%@", out);
    NSString *folder = [SGTestRunFolder() stringByAppendingPathComponent:@"test-results"];
    NSString *first = [NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"lock-1-lock-1.mp4"] encoding:NSUTF8StringEncoding error:nil];
    NSString *second = [NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"lock-1-lock-2.mp4"] encoding:NSUTF8StringEncoding error:nil];
    BOOL third = [NSFileManager.defaultManager fileExistsAtPath:[folder stringByAppendingPathComponent:@"lock-1-lock-3.mp4"]];
    BOOL right = [out containsString:@"3 lock-screen clip(s) kept, the newest 2 sent"]
        && [out containsString:@"lock 1: lock-1-lock-1.mp4 from t-p200-w.mov"] && [out containsString:@"lock 2: lock-1-lock-2.mp4 from t-pb300-w.mov"]
        && [first isEqualToString:@"t-p200-w.mov"] && [second isEqualToString:@"t-pb300-w.mov"] && !third && [out containsString:@"== done"];
    check(right, [NSString stringWithFormat:@"lockclips sends the newest clips, oldest first: %@, %@, a third %d", first ?: @"none", second ?: @"none", third]);
    // The app busy while an ask waits: main held 6.5 s, then what it waits for shown.
    [self put:@{@"id": @"busy-1", @"video": @NO, @"steps": @[@{@"do": @"ask", @"text": @"Open the other box", @"until": @{@"id": @"harness.box2"}, @"s": @30},
                                                            @{@"do": @"wait", @"s": @0.1}]}];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        usleep(6500000);
        UIView *box = [[UIView alloc] initWithFrame:CGRectMake(40, 600, 120, 80)];
        box.backgroundColor = UIColor.grayColor;
        box.accessibilityIdentifier = @"harness.box2";
        [self.window.rootViewController.view addSubview:box];
    });
    [self performSelector:@selector(ninth) withObject:nil afterDelay:13];
}

- (void)ninth {
    NSString *out = [self results:@"busy-1.txt"] ?: @"";
    NSLog(@"[harness] busy-1 results:\n%@", out);
    NSUInteger samples = 0;
    @synchronized (NSNull.null) {
        for (NSString *tag in HarnessLongLogs) if ([tag isEqualToString:@"hang test run"]) samples++;
    }
    BOOL right = [out containsString:@"  the app was busy "] && [out containsString:@"  done after "] && [out containsString:@"step 2: wait"]
        && [out containsString:@"== done"] && ![out containsString:@"did not answer"] && samples > 0;
    check(right, [NSString stringWithFormat:@"an ask outlasts the app being busy 6.5 s: the run goes on, saying so; the freeze sampled %lu time(s)",
                  (unsigned long)samples]);
    // The phone asleep 40 s, a second into an ask of 30: the ask is over as it wakes.
    [self put:@{@"id": @"asleep-1", @"video": @NO, @"steps": @[@{@"do": @"ask", @"text": @"Lock the phone", @"until": @{@"text": @"Never shown"}, @"s": @30}]}];
    self.putAt = CFAbsoluteTimeGetCurrent();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ SGTestRunnerSlept = 40; });
    [self asleepTries:40];
}

// Looked for every quarter second, for 10 s at most.
- (void)asleepTries:(int)tries {
    NSString *out = [self results:@"asleep-1.txt"] ?: @"";
    if (![out containsString:@"== failed"] && tries > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self asleepTries:tries - 1]; });
        return;
    }
    NSLog(@"[harness] asleep-1 results:\n%@", out);
    double took = CFAbsoluteTimeGetCurrent() - self.putAt;
    BOOL right = [out containsString:@"was not done in 30 s"] && took < 10;
    check(right, [NSString stringWithFormat:@"an ask's seconds go on in sleep: 40 s asleep in an ask of 30, over %.1f s after it was put", took]);
    NSLog(@"[harness] testrunner checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
