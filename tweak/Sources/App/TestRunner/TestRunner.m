// The test runner: steps the developer's computer puts on the phone are run in the app the way a finger and the player's
// own buttons would, and what the screen did is written back, frame by frame. So a fix is checked on the phone by the
// developer without anyone recording the screen (1 December: a day of recordings looked at frame by frame).
//
// Only with Settings > About > Test builds on (SGKeyUpdateTestBuilds), which only the developer's phone has; off, it
// looks at nothing. A run is a file test-run.json put in Documents/spoti.pw (over USB, as the screen dump's request is):
//
//     {"id": "skip-1", "steps": [{"do": "tap", "text": "Death Metal"}, {"do": "wait", "s": 1},
//                                {"do": "next"}, {"do": "record", "s": 1.5, "label": "after next"}]}
//
// It is taken away when read, and Documents/spoti.pw/test-results/<id>.txt gets a line per step and, for record, a line
// for each frame in which what the bar, the player's cover cells or the background show changed. The file ends with
// "== done" (or "== failed at step n: why").
//
// Steps: ask {text, until {text|id|label|class}, s}: the banner tells the phone's owner what to do ("Open Settings")
// and the run goes on once what until names is on the screen (or fails after s, 60 by default); wait {s}; tap {text|id|label|class [index] | at "x,y"}; swipe {from "x,y" | a view, by "dx,dy" [duration]};
// open (the player, as the pill's tap opens it); next; previous; pause; resume; record {s [label]}; dump {label}; state; log {filter, n}: the app's log lines since the
// run began that hold filter, the last n; shot {label}: a picture of the screen, saved beside the results as
// <id>-shot-<n>.jpg and sent with them (3 December: to see Vesper's own screens, and as proof of a fix); recording
// {text, then, s}: the owner's own screen recording, picked once made and sent as <id>-recording-<n>.mp4; lockclips {n}:
// the lock screen's lyric clips for the song playing, the newest n, sent as <id>-lock-<k>.mp4 (what the lock screen
// played, with no recording).
//
// A run is on video unless it says "video": false (4 December: videos instead of pictures): the app's screen from the
// first step to the end, <id>-video.mp4 beside the results (TestVideo.m), each step's line saying where in it it began,
// and a shot only the moment in it. When iOS's "Allow screen recording" is refused, shots are pictures as before.
//
// Touches are made as Diagnostics/Driver.m makes them (a UITouch with the IOHIDEvent UIKit's recognizers read, sent
// through -[UIApplication sendEvent:]); that file is compiled only with SG_DRIVER, so the part needed is here.
#import <time.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
#import <objc/message.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Core/SGGlass.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Diagnostics/Diagnostics.h"
#import "TestRunner.h"
#import "Diagnostics/SGHangSampler.h"
#import "App/About/About.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"
#import "Redesigned/Player/Player.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/LocalFiles/LocalFiles.h"

#ifndef SG_VERSION
#define SG_VERSION "?"
#endif

NSString *SGTestRunFolder(void) {
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [documents stringByAppendingPathComponent:@"spoti.pw"];
}

dispatch_queue_t SGTestRunQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("spotifyglass.testrunner", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static void fail(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2) __attribute__((noreturn));
static void fail(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *reason = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    @throw [NSException exceptionWithName:@"SGTestRunner" reason:reason userInfo:nil];
}

// The runner's clock: seconds that go on while the phone sleeps. CACurrentMediaTime stops then: on 4 December an ask of
// 300 s, the phone locked through it as asked, ended 17 minutes on, and the results came that late.
#ifdef SG_TESTRUNNER_CLOCK_HOOK
double SGTestRunnerSlept;   // the harness's stand-in for the phone asleep: seconds added to the clock
#endif
static double runnerNow(void) {
    double now = clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1e9;
#ifdef SG_TESTRUNNER_CLOCK_HOOK
    now += SGTestRunnerSlept;
#endif
    return now;
}

// Runs `block` on main from the runner's queue and hands back its result; an exception inside comes back out here.
// No answer within `wait` seconds: nil, and *late set (the block still runs when main gets to it, its result unused).
static id onMainWithin(id (^block)(void), NSTimeInterval wait, BOOL *late) {
    __block id result = nil;
    __block NSException *raised = nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            result = block();
        } @catch (NSException *exception) {
            raised = exception;
        }
        dispatch_semaphore_signal(done);
    });
    BOOL slow = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC))) != 0;
    if (late) *late = slow;
    if (slow) return nil;
    if (raised) @throw raised;
    return result;
}

static id onMain(id (^block)(void)) {
    BOOL late = NO;
    id result = onMainWithin(block, 5, &late);
    if (late) fail(@"the main thread did not answer in 5 s");
    return result;
}

#pragma mark - touches (Diagnostics/Driver.m)

@interface UITouch (SGTestRunner)
- (void)setWindow:(UIWindow *)window;
- (void)setView:(UIView *)view;
- (void)setPhase:(UITouchPhase)phase;
- (void)setTimestamp:(NSTimeInterval)timestamp;
- (void)setTapCount:(NSUInteger)count;
- (void)_setLocationInWindow:(CGPoint)location resetPrevious:(BOOL)reset;
- (void)_setIsFirstTouchForView:(BOOL)first;
- (void)_setHidEvent:(void *)event;
- (void)setGestureView:(UIView *)view;
@end

@interface UIEvent (SGTestRunner)
- (void)_clearTouches;
- (void)_addTouch:(UITouch *)touch forDelayedDelivery:(BOOL)delayed;
- (void)_setHIDEvent:(void *)event;
@end

@interface UIApplication (SGTestRunner)
- (UIEvent *)_touchesEvent;
@end

typedef void *SGHIDEventRef;
static SGHIDEventRef (*sg_createDigitizer)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, double, double, double,
                                           double, double, Boolean, Boolean, uint32_t);
static SGHIDEventRef (*sg_createFinger)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, double, double, double, double, double, double,
                                        double, double, double, double, Boolean, Boolean, uint32_t);
static void (*sg_appendEvent)(SGHIDEventRef, SGHIDEventRef, uint32_t);
static void (*sg_setInteger)(SGHIDEventRef, uint32_t, long);

static void requireTouches(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_createDigitizer = dlsym(RTLD_DEFAULT, "IOHIDEventCreateDigitizerEvent");
        sg_createFinger = dlsym(RTLD_DEFAULT, "IOHIDEventCreateDigitizerFingerEventWithQuality");
        sg_appendEvent = dlsym(RTLD_DEFAULT, "IOHIDEventAppendEvent");
        sg_setInteger = dlsym(RTLD_DEFAULT, "IOHIDEventSetIntegerValue");
    });
    if (!sg_createDigitizer || !sg_createFinger || !sg_appendEvent || !sg_setInteger) fail(@"IOHIDEvent functions not found, touches cannot be made");
    if (![UIApplication.sharedApplication respondsToSelector:@selector(_touchesEvent)] || ![UITouch instancesRespondToSelector:@selector(_setHidEvent:)])
        fail(@"UIKit's private touch setters are missing on this iOS");
}

static const uint32_t kDigitizer = 11, kHand = 3, kRange = 1 << 0, kTouch = 1 << 1, kPosition = 1 << 2;
static const uint32_t kDisplayIntegrated = (kDigitizer << 16) + 25;

static SGHIDEventRef hidFor(UITouch *touch) {
    uint64_t now = mach_absolute_time();
    SGHIDEventRef hand = sg_createDigitizer(kCFAllocatorDefault, now, kHand, 0, 0, kTouch, 0, 0, 0, 0, 0, 0, 0, 1, 0);
    sg_setInteger(hand, kDisplayIntegrated, 1);
    BOOL moved = touch.phase == UITouchPhaseMoved, down = touch.phase != UITouchPhaseEnded && touch.phase != UITouchPhaseCancelled;
    CGPoint at = [touch locationInView:touch.window];
    SGHIDEventRef finger = sg_createFinger(kCFAllocatorDefault, now, 1, 2, moved ? kPosition : kRange | kTouch, at.x, at.y, 0, 0, 0, 5, 5, 1, 1, 1,
                                           down, down, 0);
    sg_setInteger(finger, kDisplayIntegrated, 1);
    sg_appendEvent(hand, finger, 0);
    CFRelease(finger);
    return hand;
}

static void deliver(UITouch *touch) {
    SGHIDEventRef hid = hidFor(touch);
    [touch _setHidEvent:hid];
    UIEvent *event = [UIApplication.sharedApplication _touchesEvent];
    [event _clearTouches];
    [event _setHIDEvent:hid];
    [event _addTouch:touch forDelayedDelivery:NO];
    CFRelease(hid);
    [UIApplication.sharedApplication sendEvent:event];
}

static NSArray<UIWindow *> *windows(void) {
    NSMutableArray<UIWindow *> *all = [NSMutableArray array];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows)
            if (!window.hidden) [all addObject:window];
    }
    return all;
}

// The highest window that takes a touch at `screen`.
static UIWindow *windowAt(CGPoint screen) {
    NSArray<UIWindow *> *all = [windows().reverseObjectEnumerator.allObjects sortedArrayWithOptions:NSSortStable
                                                                                    usingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
        return a.windowLevel > b.windowLevel ? NSOrderedAscending : a.windowLevel < b.windowLevel ? NSOrderedDescending : NSOrderedSame;
    }];
    for (UIWindow *window in all)
        if ([window hitTest:[window convertPoint:screen fromWindow:nil] withEvent:nil]) return window;
    return nil;
}

// A finger down at `from`, moved to `to` over `duration` s at 60 Hz, lifted at `to`; the pauses on the runner's queue.
static NSString *finger(CGPoint from, CGPoint to, NSTimeInterval duration) {
    requireTouches();
    __block UITouch *touch = nil;
    NSString *hit = onMain(^id {
        UIWindow *window = windowAt(from);
        if (!window) fail(@"no window takes a touch at {%.0f, %.0f}", from.x, from.y);
        CGPoint at = [window convertPoint:from fromWindow:nil];
        UIView *view = [window hitTest:at withEvent:nil];
        touch = [UITouch new];
        [touch setWindow:window];
        [touch _setLocationInWindow:at resetPrevious:YES];
        [touch setView:view];
        if ([touch respondsToSelector:@selector(setGestureView:)]) [touch setGestureView:view];
        [touch setPhase:UITouchPhaseBegan];
        [touch _setIsFirstTouchForView:YES];
        [touch setTapCount:1];
        [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
        deliver(touch);
        return NSStringFromClass(view.class) ?: @"nil";
    });
    void (^move)(CGPoint, UITouchPhase) = ^(CGPoint point, UITouchPhase phase) {
        onMain(^id {
            [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
            [touch _setLocationInWindow:[touch.window convertPoint:point fromWindow:nil] resetPrevious:NO];
            [touch setPhase:phase];
            deliver(touch);
            return nil;
        });
    };
    @try {
        NSUInteger steps = duration > 0 ? MAX(2, (NSUInteger)(duration * 60)) : 0;
        for (NSUInteger i = 1; i <= steps; i++) {
            usleep(1000000 / 60);
            CGFloat t = (CGFloat)i / steps;
            move(CGPointMake(from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t), i == steps ? UITouchPhaseEnded : UITouchPhaseMoved);
        }
        if (!steps) {
            usleep(80000);
            move(to, UITouchPhaseEnded);
        }
    } @catch (NSException *exception) {
        // A finger left down would hold every later touch: lifted whatever happened.
        dispatch_async(dispatch_get_main_queue(), ^{
            [touch setPhase:UITouchPhaseCancelled];
            deliver(touch);
        });
        @throw exception;
    }
    return hit;
}

#pragma mark - views

static NSString *textOf(UIView *view) {
    if ([view isKindOfClass:UIButton.class]) return ((UIButton *)view).currentTitle;
    if ([view isKindOfClass:UILabel.class]) return ((UILabel *)view).text;
    return nil;
}

static BOOL isShown(UIView *view) {
    if (!view.window) return NO;
    for (UIView *v = view; v; v = v.superview)
        if (v.hidden || v.alpha < 0.01) return NO;
    CGRect frame = [view convertRect:view.bounds toView:nil];
    return frame.size.width > 0 && frame.size.height > 0 && CGRectIntersectsRect(frame, view.window.bounds);
}

static BOOL matches(UIView *view, NSDictionary *step) {
    if (step[@"class"] && ![NSStringFromClass(view.class) isEqualToString:step[@"class"]]) return NO;
    if (step[@"id"] && ![view.accessibilityIdentifier isEqualToString:step[@"id"]]) return NO;
    if (step[@"label"] && ![view.accessibilityLabel isEqualToString:step[@"label"]]) return NO;
    if (step[@"text"] && ![[textOf(view) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] isEqualToString:step[@"text"]])
        return NO;
    return YES;
}

// The middle of the view a step names on screen (with index, that one of the shown matches), or its at=x,y.
static CGPoint pointFor(NSDictionary *step, NSString *atKey) {
    if ([step[atKey] isKindOfClass:NSString.class]) {
        NSArray<NSString *> *parts = [step[atKey] componentsSeparatedByString:@","];
        if (parts.count != 2) fail(@"%@ takes x,y", atKey);
        return CGPointMake(parts[0].doubleValue, parts[1].doubleValue);
    }
    if (!step[@"text"] && !step[@"id"] && !step[@"label"] && !step[@"class"]) fail(@"say where: %@=x,y, or text, id, label or class", atKey);
    NSValue *found = onMain(^id {
        NSMutableArray<UIView *> *shown = [NSMutableArray array];
        for (UIWindow *window in windows()) {
            SGForEachView(window, ^(UIView *view) {
                if (!matches(view, step) || !isShown(view)) return;
                // Its middle on the screen, where the finger goes: a copy of the bar parked mostly off it is shown
                // but cannot be tapped (1 December: a tap sent to 546,669 on a 390-wide screen).
                CGRect frame = [view.window convertRect:[view convertRect:view.bounds toView:nil] toWindow:nil];
                if (CGRectContainsPoint(view.window.screen.bounds, CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)))) [shown addObject:view];
            });
        }
        NSUInteger index = [step[@"index"] unsignedIntegerValue];
        if (index >= shown.count) fail(@"%lu shown view(s) match, none at index %lu", (unsigned long)shown.count, (unsigned long)index);
        UIView *view = shown[index];
        CGRect frame = [view.window convertRect:[view convertRect:view.bounds toView:nil] toWindow:nil];
        return [NSValue valueWithCGPoint:CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame))];
    });
    return found.CGPointValue;
}

#pragma mark - the frame log

// Any picture on the screen wider than the player's cover box (342) that is a cover of the mod's, the overlay that holds
// one, or the published artwork: a cover drawn large for a moment (asked about on 2 December: "a large photo of the
// cover flashes when opening the player"). "" when there is none.
static NSString *bigCoversNow(void) {
    UIImage *published = SGRNowPlayingArtwork(NULL, NULL);
    NSMutableArray<NSString *> *found = [NSMutableArray array];
    for (UIWindow *window in windows()) {
        SGForEachView(window, ^(UIView *view) {
            if (found.count >= 4 || ![view isKindOfClass:UIImageView.class]) return;
            UIImage *image = ((UIImageView *)view).image;
            BOOL overlay = [NSStringFromClass(view.class) isEqualToString:@"SGCoverOverlay"];
            if (!image || !(overlay || SGIsMarkedCover(image) || image == published)) return;
            if (view.hidden || view.alpha < 0.01) return;
            for (UIView *v = view.superview; v; v = v.superview)
                if (v.hidden || v.alpha < 0.01) return;
            CGRect f = [view convertRect:view.bounds toView:nil];
            if (f.size.width <= 360 || !CGRectIntersectsRect(f, window.bounds)) return;
            [found addObject:[NSString stringWithFormat:@"%@ %.0fx%.0f at %.0f,%.0f a%.2f", overlay ? @"overlay" : (image == published ? @"published" : @"mod picture"),
                              f.size.width, f.size.height, f.origin.x, f.origin.y, view.alpha]];
        });
    }
    return found.count ? [@" || BIG: " stringByAppendingString:[found componentsJoinedByString:@", "]] : @"";
}

// What the screen shows: the bar, the pill, the player's cover cells, the background's picture, any big cover.
static NSString *screenNow(void) {
    NSString *identity = nil;
    SGRNowPlayingArtwork(NULL, &identity);
    NSString *background = identity.length > 48 ? [@"…" stringByAppendingString:[identity substringFromIndex:identity.length - 48]] : identity;
    return [NSString stringWithFormat:@"bar: %@%@ || player: %@ || background: %@%@", SGRNowPlayingBarNow(), SGRNowPlayingPillNow(),
            SGRPlayerCoversNow(), background ?: @"none", bigCoversNow()];
}

@interface SGFrameRecorder : NSObject
@property (nonatomic, strong) NSMutableArray<NSString *> *lines;
@property (nonatomic, copy) NSString *last;
@property (nonatomic) CFTimeInterval started;
@property (nonatomic) NSUInteger frames;
@end

@implementation SGFrameRecorder
- (void)tick:(CADisplayLink *)link {
    self.frames++;
    NSString *now = screenNow();
    NSString *track = SGPlayerState().track.trackTitle ?: @"";
    NSString *line = [NSString stringWithFormat:@"playing '%@' || %@", track, now];
    if ([line isEqualToString:self.last]) return;
    self.last = line;
    [self.lines addObject:[NSString stringWithFormat:@"  %6.0f ms f%-4lu %@", (runnerNow() - self.started) * 1000, (unsigned long)self.frames, line]];
}
@end

static NSArray<NSString *> *record(NSTimeInterval seconds) {
    SGFrameRecorder *recorder = [SGFrameRecorder new];
    recorder.lines = [NSMutableArray array];
    __block CADisplayLink *link = nil;
    onMain(^id {
        recorder.started = runnerNow();
        link = [CADisplayLink displayLinkWithTarget:recorder selector:@selector(tick:)];
        [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        [recorder tick:link];
        return nil;
    });
    usleep((useconds_t)(seconds * 1e6));
    return onMain(^id {
        [link invalidate];
        [recorder.lines addObject:[NSString stringWithFormat:@"  (%lu frames, %lu changes)", (unsigned long)recorder.frames,
                                   (unsigned long)recorder.lines.count]];
        return [recorder.lines copy];
    });
}

#pragma mark - running

static id<SPTPlayer> player(void) {
    id<SPTPlayer> playing = SGPlaybackPlayer();
    if (!playing) fail(@"no player");
    return playing;
}

// How long the app's log was when the run began: the log step reads only what came after.
static NSUInteger sg_logStart;

// The log's lines since the run began that hold `filter` (all when none), the last `n`.
static NSArray<NSString *> *logLines(NSString *filter, NSUInteger n) {
    usleep(300000);   // the log is written on a queue of its own
    NSString *all = SGLogContents() ?: @"";
    NSString *since = all.length >= sg_logStart ? [all substringFromIndex:sg_logStart] : all;
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSString *line in [since componentsSeparatedByString:@"\n"])
        if (line.length && (!filter.length || [line containsString:filter])) [lines addObject:[@"  log: " stringByAppendingString:line]];
    if (lines.count > n) [lines removeObjectsInRange:NSMakeRange(0, lines.count - n)];
    return lines.count ? lines : @[[NSString stringWithFormat:@"  log: nothing%@", filter.length ? [@" with " stringByAppendingString:filter] : @""]];
}

// One step; its result is the lines written for it.
static NSString *sg_resultPath;
static NSUInteger sg_shots;

// The app's windows as the screen shows them, bottom to top, at the screen's scale (at most 2x), as a JPEG.
static NSArray<NSString *> *shot(void) {
    // On video, a shot is the moment in it: the video shows that and what came before and after.
    double inVideo = SGTestVideoNow();
    if (inVideo >= 0) {
        sg_shots++;
        return @[[NSString stringWithFormat:@"  shot %lu: at %.2f s of the video", (unsigned long)sg_shots, inVideo]];
    }
    NSData *jpeg = onMain(^id {
        UIWindowScene *scene = nil;
        for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes)
            if ([candidate isKindOfClass:UIWindowScene.class] && candidate.activationState == UISceneActivationStateForegroundActive) scene = (UIWindowScene *)candidate;
        NSArray<UIWindow *> *windows = [(scene.windows ?: @[]) sortedArrayUsingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
            return [@(a.windowLevel) compare:@(b.windowLevel)];
        }];
        CGRect screen = scene.screen.bounds;
        if (CGRectIsEmpty(screen)) return nil;
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        format.scale = MIN(scene.screen.scale, 2);
        format.opaque = YES;
        UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:screen.size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.blackColor setFill];
            UIRectFill(screen);
            for (UIWindow *window in windows) {
                if (window.hidden || window.alpha < 0.01) continue;
                [window drawViewHierarchyInRect:window.frame afterScreenUpdates:NO];
            }
        }];
        return UIImageJPEGRepresentation(image, 0.72);
    });
    if (!jpeg.length) fail(@"no screen to take a picture of");
    if (!sg_resultPath) fail(@"no run to keep the picture with");
    sg_shots++;
    NSString *file = [NSString stringWithFormat:@"%@-shot-%lu.jpg", sg_resultPath.lastPathComponent.stringByDeletingPathExtension, (unsigned long)sg_shots];
    NSString *path = [sg_resultPath.stringByDeletingLastPathComponent stringByAppendingPathComponent:file];
    if (![jpeg writeToFile:path atomically:YES]) fail(@"the picture could not be saved");
    return @[[NSString stringWithFormat:@"  shot %lu: %@ (%lu KB)", (unsigned long)sg_shots, file, (unsigned long)(jpeg.length / 1024)]];
}

static void askBanner(NSString *text, NSTimeInterval limit);

// The phone's owner asked to do something only a person does (open Settings): the banner says it, with the seconds
// left, and the run goes on as soon as what `until` names is on the screen (3 December: a run waited 15 s for Settings
// with only the run's name showing, so it was never opened). Without `until` it waits the s given.
static NSArray<NSString *> *ask(NSDictionary *step) {
    NSString *text = [step[@"text"] isKindOfClass:NSString.class] ? step[@"text"] : nil;
    if (!text.length) fail(@"ask takes text: what to do");
    NSDictionary *until = [step[@"until"] isKindOfClass:NSDictionary.class] ? step[@"until"] : nil;
    if (until && !until[@"text"] && !until[@"id"] && !until[@"label"] && !until[@"class"]) fail(@"until takes text, id, label or class");
    NSTimeInterval limit = step[@"s"] ? MAX([step[@"s"] doubleValue], 1) : 60;
    CFTimeInterval start = runnerNow();
    askBanner(text, limit);
    NSMutableArray<NSString *> *notes = [NSMutableArray array];
    while (runnerNow() - start < limit) {
        if (until) {
            // A wait outlasts the app being busy for a while: on 4 December, back from the lock screen, opening a
            // settings page held the main thread over 5 s and the run ended there, the owner's part done.
            BOOL late = NO;
            CFTimeInterval asked = runnerNow();
            NSNumber *seen = onMainWithin(^id {
                __block BOOL found = NO;
                for (UIWindow *window in windows()) {
                    SGForEachView(window, ^(UIView *view) {
                        if (!found && matches(view, until) && isShown(view)) found = YES;
                    });
                    if (found) break;
                }
                return @(found);
            }, 5, &late);
            if (late) {
                // Answered once it can; how long it took goes in the results.
                onMainWithin(^id { return nil; }, 60, NULL);
                [notes addObject:[NSString stringWithFormat:@"  the app was busy %.1f s, %.0f s in", runnerNow() - asked, asked - start]];
                continue;
            }
            if (seen.boolValue) {
                askBanner(nil, 0);
                usleep(600000);   // what was opened settles
                return [notes arrayByAddingObject:[NSString stringWithFormat:@"  done after %.1f s", runnerNow() - start]];
            }
        }
        usleep(250000);
    }
    askBanner(nil, 0);
    if (until) fail(@"\"%@\" was not done in %.0f s", text, limit);
    return @[];
}

// The owner's own screen recording, which sees the lock screen and everything the app's video cannot: the banner says to
// start one (Control Center) and what to do; once it has been made and stopped and Spotify is in front again, the photo
// picker shows the screen recordings and the one picked is made small and sent with the results.
static NSUInteger sg_recordings;
static NSArray<NSString *> *ownRecording(NSDictionary *step) {
    NSString *text = [step[@"text"] isKindOfClass:NSString.class] ? step[@"text"]
                   : @"Start a screen recording in Control Center, do what the test asks, then stop it and come back";
    NSString *then = [step[@"then"] isKindOfClass:NSString.class] ? step[@"then"]
                   : @"Recording. When you're done, stop the recording and come back to Spotify";
    NSTimeInterval limit = step[@"s"] ? MAX([step[@"s"] doubleValue], 10) : 600;
    if (!sg_resultPath) fail(@"no run to keep the recording with");
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    SGTestVideoPause(YES);
    __block BOOL away = NO;
    id observer = onMain(^id {
        return [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil
                                                                 queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { away = YES; }];
    });
    CFTimeInterval start = runnerNow(), began = -1;
    askBanner(text, limit);
    BOOL done = NO;
    while (runnerNow() - start < limit) {
        BOOL late = NO;
        BOOL front = [onMainWithin(^id { return @(UIApplication.sharedApplication.applicationState == UIApplicationStateActive); }, 5, &late) boolValue];
        if (late) continue;   // busy a moment (see ask)
        BOOL captured = front && SGTestVideoScreenCaptured();
        if (captured && began < 0) {
            began = runnerNow();
            askBanner(then, limit - (began - start));
            [lines addObject:[NSString stringWithFormat:@"  the screen recording started after %.1f s", began - start]];
        }
        if (front && !captured && (began >= 0 || away)) {
            done = YES;
            break;
        }
        usleep(250000);
    }
    onMain(^id { [NSNotificationCenter.defaultCenter removeObserver:observer]; return nil; });
    if (!done) {
        askBanner(nil, 0);
        SGTestVideoPause(NO);
        fail(@"no screen recording was made in %.0f s", limit);
    }
    [lines addObject:[NSString stringWithFormat:@"  done after %.1f s%@", runnerNow() - start, away ? @" (Spotify was left)" : @""]];
    askBanner(@"Pick the recording you just made", 180);
    usleep(800000);   // Control Center closed, the recording saved
    sg_recordings++;
    NSString *base = [sg_resultPath.stringByDeletingPathExtension stringByAppendingFormat:@"-recording-%lu", (unsigned long)sg_recordings];
    NSURL *picked = [NSURL fileURLWithPath:[base stringByAppendingPathExtension:@"original"]];
    NSURL *small = [NSURL fileURLWithPath:[base stringByAppendingPathExtension:@"mp4"]];
    BOOL got = SGTestVideoPickRecording(picked, 180);
    askBanner(nil, 0);
    if (!got) {
        SGTestVideoPause(NO);
        [lines addObject:@"  no recording picked"];
        return lines;
    }
    unsigned long long original = [NSFileManager.defaultManager attributesOfItemAtPath:picked.path error:nil].fileSize;
    double seconds = 0;
    BOOL shrunk = SGTestVideoShrink(picked, small, 30ull * 1024 * 1024, &seconds);
    [NSFileManager.defaultManager removeItemAtURL:picked error:nil];
    SGTestVideoPause(NO);
    if (!shrunk) fail(@"the recording picked (%.1f MB) could not be made smaller", original / 1048576.0);
    unsigned long long bytes = [NSFileManager.defaultManager attributesOfItemAtPath:small.path error:nil].fileSize;
    [lines addObject:[NSString stringWithFormat:@"  recording %lu: %@, %.1f s, %.1f MB (from %.1f MB)", (unsigned long)sg_recordings,
                      small.lastPathComponent, seconds, bytes / 1048576.0, original / 1048576.0]];
    SGLog(@"test runner: the owner's recording %lu kept, %.1f s", (unsigned long)sg_recordings, seconds);
    return lines;
}

// lockclips {n}: the lock screen's lyric clips for the song playing, the newest n (6 by default), oldest first, each
// made smaller and sent as <id>-lock-<k>.mp4 (as it is when it cannot be). They are what the lock screen played, frame
// by frame, with nobody recording it: on 4 December the owner found an iPhone's screen recording ends when the side
// button is pressed, so the screen going dark and waking could not be recorded. LyricsArtwork.x keeps them in
// Caches/spoti.pw/Lyrics as <track>-p<from>-<look>.mov (a bridge still: -pb), and clears it when the song changes.
static NSUInteger sg_lockClips;

static NSArray<NSString *> *lockClips(NSDictionary *step) {
    if (!sg_resultPath) fail(@"no run to keep the clips with");
    NSUInteger most = step[@"n"] ? MAX([step[@"n"] unsignedIntegerValue], 1) : 6;
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *folder = [caches URLByAppendingPathComponent:@"spoti.pw/Lyrics" isDirectory:YES];
    NSArray<NSURL *> *files = [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder
        includingPropertiesForKeys:@[NSURLContentModificationDateKey] options:0 error:nil] ?: @[];
    NSDate *(^made)(NSURL *) = ^NSDate *(NSURL *file) {
        NSDate *date = nil;
        [file getResourceValue:&date forKey:NSURLContentModificationDateKey error:nil];
        return date ?: NSDate.distantPast;
    };
    NSMutableArray<NSURL *> *clips = [NSMutableArray array];
    for (NSURL *file in files)
        if ([file.pathExtension isEqualToString:@"mov"]) [clips addObject:file];
    NSUInteger kept = clips.count;
    [clips sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) { return [made(b) compare:made(a)]; }];
    if (clips.count > most) [clips removeObjectsInRange:NSMakeRange(most, clips.count - most)];
    NSMutableArray<NSString *> *lines = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"  %lu lock-screen clip(s) kept, the newest %lu sent",
                                                                         (unsigned long)kept, (unsigned long)clips.count]];
    for (NSURL *file in clips.reverseObjectEnumerator) {
        sg_lockClips++;
        NSString *base = [sg_resultPath.stringByDeletingPathExtension stringByAppendingFormat:@"-lock-%lu", (unsigned long)sg_lockClips];
        NSURL *to = [NSURL fileURLWithPath:[base stringByAppendingPathExtension:@"mp4"]];
        double seconds = 0, ago = -[made(file) timeIntervalSinceNow];
        BOOL shrunk = SGTestVideoShrink(file, to, 8ull * 1024 * 1024, &seconds);
        BOOL copied = NO;
        if (!shrunk) {
            [NSFileManager.defaultManager removeItemAtURL:to error:nil];
            copied = [NSFileManager.defaultManager copyItemAtURL:file toURL:to error:nil];
        }
        [lines addObject:[NSString stringWithFormat:@"  lock %lu: %@ from %@, made %.1f s ago%@", (unsigned long)sg_lockClips,
                          to.lastPathComponent, file.lastPathComponent, ago,
                          shrunk ? [NSString stringWithFormat:@", %.1f s", seconds] : copied ? @", sent as it is" : @", NOT kept"]];
    }
    SGLog(@"test runner: %lu lock-screen clip(s) kept for the run", (unsigned long)clips.count);
    return lines;
}

static NSArray<NSString *> *runStep(NSDictionary *step) {
    NSString *what = step[@"do"];
    if ([what isEqualToString:@"ask"]) return ask(step);
    if ([what isEqualToString:@"wait"]) {
        // By the clock that goes on in sleep, a quarter second at a time.
        double until = runnerNow() + [step[@"s"] doubleValue];
        for (double left = until - runnerNow(); left > 0; left = until - runnerNow()) usleep((useconds_t)(MIN(left, 0.25) * 1e6));
        return @[];
    }
    if ([what isEqualToString:@"tap"]) {
        CGPoint at = pointFor(step, @"at");
        NSString *hit = finger(at, at, 0);
        return @[[NSString stringWithFormat:@"  tapped %.0f,%.0f on %@", at.x, at.y, hit]];
    }
    if ([what isEqualToString:@"swipe"]) {
        CGPoint from = pointFor(step, @"from");
        NSArray<NSString *> *by = [step[@"by"] isKindOfClass:NSString.class] ? [step[@"by"] componentsSeparatedByString:@","] : nil;
        if (by.count != 2) fail(@"swipe takes by=dx,dy");
        CGPoint to = CGPointMake(from.x + by[0].doubleValue, from.y + by[1].doubleValue);
        NSString *hit = finger(from, to, step[@"duration"] ? [step[@"duration"] doubleValue] : 0.25);
        return @[[NSString stringWithFormat:@"  swiped %.0f,%.0f to %.0f,%.0f on %@", from.x, from.y, to.x, to.y, hit]];
    }
    if ([what isEqualToString:@"open"]) {
        onMain(^id { SGRNowPlayingOpenPlayer(); return nil; });
        return @[];
    }
    if ([what isEqualToString:@"next"]) {
        onMain(^id { [player() skipToNextTrackWithOptions:nil]; return nil; });
        return @[];
    }
    if ([what isEqualToString:@"previous"]) {
        onMain(^id { [player() skipToPreviousTrackWithOptions:nil]; return nil; });
        return @[];
    }
    if ([what isEqualToString:@"pause"]) {
        onMain(^id { [player() pause:nil]; return nil; });
        return @[];
    }
    if ([what isEqualToString:@"resume"]) {
        onMain(^id { [player() resume:nil]; return nil; });
        return @[];
    }
    if ([what isEqualToString:@"record"]) {
        NSTimeInterval seconds = MIN(MAX([step[@"s"] doubleValue], 0.1), 10);
        return record(seconds);
    }
    if ([what isEqualToString:@"log"]) {
        NSString *filter = [step[@"filter"] isKindOfClass:NSString.class] ? step[@"filter"] : nil;
        return logLines(filter, step[@"n"] ? [step[@"n"] unsignedIntegerValue] : 40);
    }
    if ([what isEqualToString:@"shot"]) return shot();
    if ([what isEqualToString:@"recording"]) return ownRecording(step);
    if ([what isEqualToString:@"lockclips"]) return lockClips(step);
    if ([what isEqualToString:@"dump"]) {
        NSString *tree = onMain(^id { return SGScreenTree(); });
        return [@[@"  --- screen ---"] arrayByAddingObjectsFromArray:[tree componentsSeparatedByString:@"\n"]];
    }
    if ([what isEqualToString:@"state"]) {
        NSString *now = onMain(^id { return screenNow(); });
        SPTPlayerState *state = SGPlayerState();
        return @[[NSString stringWithFormat:@"  playing '%@' paused %d, %lu to come || %@", state.track.trackTitle ?: @"",
                  state.isPaused, (unsigned long)([state.future isKindOfClass:NSArray.class] ? state.future.count : 0), now]];
    }
    fail(@"unknown step \"%@\"", what ?: @"");
}

static void writeLines(NSString *path, NSArray<NSString *> *lines) {
    NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:path];
    [file seekToEndOfFile];
    [file writeData:[[[lines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
    [file closeFile];
}

#pragma mark - the look

// The test controls in the redesign's own look (asked on 2 December: "does it follow the app's design?", then "make it
// actually look excellent, collapse-able so I don't have to restart the app each time I want to test and remove the X"):
// dark glass like the now playing bar's with a soft shadow, white text, the accent colour (Spotify's green while none
// is picked), SF Symbols.
static UIColor *runnerAccent(void) {
    return SGRAccentColor() ?: [UIColor colorWithRed:0x1E / 255.0 green:0xD7 / 255.0 blue:0x60 / 255.0 alpha:1];
}

// Glass of the given corner radius in a view that casts its shadow; the glass fills the view and follows its size, and
// what is put in `content` is clipped to its shape (iOS 26's glass does not clip, and the card shrinks to a pill).
@interface SGRunnerGlass : UIView
@property (nonatomic, strong) UIVisualEffectView *glass;
@property (nonatomic, strong) UIView *content;
@property (nonatomic) CGFloat radius;
@end

@implementation SGRunnerGlass
- (instancetype)initWithFrame:(CGRect)frame radius:(CGFloat)radius {
    if ((self = [super initWithFrame:frame])) {
        _radius = radius;
        self.backgroundColor = UIColor.clearColor;
        self.layer.shadowColor = UIColor.blackColor.CGColor;
        self.layer.shadowOpacity = 0.26;
        self.layer.shadowRadius = 16;
        self.layer.shadowOffset = CGSizeMake(0, 8);
        _glass = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
        _glass.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        _glass.frame = self.bounds;
        _glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_glass];
        _content = [[UIView alloc] initWithFrame:self.bounds];
        _content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _content.clipsToBounds = YES;
        _content.layer.cornerCurve = kCACornerCurveContinuous;
        [_glass.contentView addSubview:_content];
        [self shape];
    }
    return self;
}
- (void)setRadius:(CGFloat)radius {
    _radius = radius;
    [self shape];
}
- (void)shape {
    SGShapeGlass(_glass, _radius, NO);
    _content.layer.cornerRadius = _radius;
    // A hairline edge on the blur of iOS before 26; the glass draws its own.
    if (_glass.clipsToBounds) {
        _glass.layer.borderWidth = 0.5;
        _glass.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:_radius].CGPath;
}
@end

static UIImage *runnerSymbol(NSString *name, CGFloat size, UIFontWeight weight) {
    return [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:weight]];
}

static UIWindowScene *activeScene(void) {
    UIWindowScene *scene = nil;
    for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes)
        if ([candidate isKindOfClass:UIWindowScene.class] && candidate.activationState == UISceneActivationStateForegroundActive)
            scene = (UIWindowScene *)candidate;
    return scene;
}

static CGFloat topInset(UIWindowScene *scene) {
    return scene.statusBarManager.statusBarFrame.size.height + 6;
}

#pragma mark - the banner

// A banner at the top of the screen while a run goes, so the phone's owner knows a test is driving the app and when it
// ends (asked for on 1 December): the run's name, a ring that fills as it goes, "12/36 · 25 s"; then a check and
// "Finished in 31 s", or a stop sign and the step it stopped at, for two and a half seconds. Its window takes no
// touches, and the frame log does not look at it.
static UIWindow *sg_bannerWindow;
static SGRunnerGlass *sg_bannerGlass;
static UILabel *sg_bannerTitle, *sg_bannerCount;
static CAShapeLayer *sg_bannerTrack, *sg_bannerRing;
static UIImageView *sg_bannerMark;
static NSTimer *sg_bannerTimer;
static CFTimeInterval sg_runStarted, sg_runEstimate;
static NSUInteger sg_runStep, sg_runSteps;
static NSString *sg_runName;
// While an ask step waits: what to do, and when it gives up (main queue only).
static NSString *sg_askText;
static CFTimeInterval sg_askEnds;

// How long a step should take, for the countdown.
static NSTimeInterval estimateOf(NSDictionary *step) {
    NSString *what = step[@"do"];
    if ([what isEqualToString:@"ask"]) return 5;
    if ([what isEqualToString:@"wait"] || [what isEqualToString:@"record"]) return [step[@"s"] doubleValue];
    if ([what isEqualToString:@"swipe"]) return (step[@"duration"] ? [step[@"duration"] doubleValue] : 0.25) + 0.05;
    if ([what isEqualToString:@"log"]) return 0.35;
    if ([what isEqualToString:@"lockclips"]) return 2;
    return 0.1;
}

static void makeBanner(void) {
    if (sg_bannerWindow) return;
    UIWindowScene *scene = activeScene();
    if (!scene) return;
    sg_bannerWindow = [[UIWindow alloc] initWithWindowScene:scene];
    sg_bannerWindow.windowLevel = UIWindowLevelAlert + 1;
    sg_bannerWindow.userInteractionEnabled = NO;
    sg_bannerWindow.backgroundColor = UIColor.clearColor;
    CGRect screen = scene.coordinateSpace.bounds;
    CGFloat width = MIN(screen.size.width - 24, 360), height = 46;
    sg_bannerWindow.frame = CGRectMake((screen.size.width - width) / 2, topInset(scene), width, height + 24);
    sg_bannerGlass = [[SGRunnerGlass alloc] initWithFrame:CGRectMake(0, 0, width, height) radius:height / 2];
    [sg_bannerWindow addSubview:sg_bannerGlass];
    UIView *content = sg_bannerGlass.content;

    CGRect ring = CGRectMake(12, (height - 26) / 2, 26, 26);
    UIBezierPath *circle = [UIBezierPath bezierPathWithArcCenter:CGPointMake(13, 13) radius:11 startAngle:-M_PI_2 endAngle:1.5 * M_PI clockwise:YES];
    sg_bannerTrack = [CAShapeLayer layer];
    sg_bannerRing = [CAShapeLayer layer];
    for (CAShapeLayer *layer in @[sg_bannerTrack, sg_bannerRing]) {
        layer.frame = ring;
        layer.path = circle.CGPath;
        layer.fillColor = UIColor.clearColor.CGColor;
        layer.lineWidth = 3;
        layer.lineCap = kCALineCapRound;
        [content.layer addSublayer:layer];
    }
    sg_bannerTrack.strokeColor = [UIColor colorWithWhite:1 alpha:0.16].CGColor;
    sg_bannerRing.strokeEnd = 0;
    sg_bannerMark = [[UIImageView alloc] initWithFrame:ring];
    sg_bannerMark.contentMode = UIViewContentModeCenter;
    [content addSubview:sg_bannerMark];

    sg_bannerCount = [[UILabel alloc] init];
    sg_bannerCount.font = [UIFont monospacedDigitSystemFontOfSize:12.5 weight:UIFontWeightMedium];
    sg_bannerCount.textColor = SGRSecondary();
    sg_bannerCount.textAlignment = NSTextAlignmentRight;
    [content addSubview:sg_bannerCount];
    sg_bannerTitle = [[UILabel alloc] init];
    sg_bannerTitle.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
    sg_bannerTitle.textColor = SGRPrimary();
    // Wrapped over as many lines as it takes, the banner growing to hold them: on one line, an instruction to the phone's
    // owner was cut in its middle and half its words could not be read (4 December).
    sg_bannerTitle.numberOfLines = 0;
    sg_bannerTitle.lineBreakMode = NSLineBreakByWordWrapping;
    [content addSubview:sg_bannerTitle];
}

static const CGFloat kBannerLine = 46;   // the banner's height for one line

static void layoutBanner(void) {
    CGFloat width = sg_bannerGlass.bounds.size.width;
    CGFloat countWidth = ceil([sg_bannerCount sizeThatFits:CGSizeMake(200, kBannerLine)].width);
    CGFloat titleWidth = width - 16 - countWidth - 8 - 48;
    CGFloat titleHeight = ceil([sg_bannerTitle sizeThatFits:CGSizeMake(titleWidth, CGFLOAT_MAX)].height);
    BOOL oneLine = titleHeight <= ceil(sg_bannerTitle.font.lineHeight) + 1;
    CGFloat height = oneLine ? kBannerLine : titleHeight + 26;
    if (fabs(sg_bannerGlass.bounds.size.height - height) > 0.5) {
        // Bounds and centre, not frame: the banner may be sliding in (a transform) as it grows.
        sg_bannerGlass.bounds = CGRectMake(0, 0, width, height);
        sg_bannerGlass.center = CGPointMake(width / 2, height / 2);
        sg_bannerGlass.radius = oneLine ? height / 2 : 22;
        CGRect window = sg_bannerWindow.frame;
        window.size.height = height + 24;
        sg_bannerWindow.frame = window;
    }
    // The mark and the seconds level with the first line; the lines centred in the banner.
    CGFloat firstLine = oneLine ? height / 2 : 13 + sg_bannerTitle.font.lineHeight / 2;
    sg_bannerCount.frame = CGRectMake(width - 16 - countWidth, firstLine - 10, countWidth, 20);
    sg_bannerTitle.frame = CGRectMake(48, (height - titleHeight) / 2, titleWidth, titleHeight);
    CGRect ring = CGRectMake(12, firstLine - 13, 26, 26);
    sg_bannerMark.frame = ring;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    sg_bannerTrack.frame = sg_bannerRing.frame = ring;
    [CATransaction commit];
}

// In from above, or out upwards.
static void slideBanner(BOOL in) {
    if (in && !sg_bannerWindow.hidden && sg_bannerGlass.alpha > 0.99) return;
    if (in) {
        sg_bannerWindow.hidden = NO;
        sg_bannerGlass.transform = CGAffineTransformMakeTranslation(0, -24);
        sg_bannerGlass.alpha = 0;
    }
    [UIView animateWithDuration:in ? 0.5 : 0.35 delay:0 usingSpringWithDamping:in ? 0.78 : 1 initialSpringVelocity:0
                        options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        sg_bannerGlass.transform = in ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0, -16);
        sg_bannerGlass.alpha = in ? 1 : 0;
    } completion:^(BOOL finished) {
        if (!in && finished && !sg_bannerTimer) sg_bannerWindow.hidden = YES;
    }];
}

static void updateBanner(void) {
    makeBanner();
    CFTimeInterval spent = runnerNow() - sg_runStarted;
    NSTimeInterval left = MAX(0, sg_runEstimate - spent);
    // The ring fills by time (smooth) but never past the steps done, nor back.
    double byTime = sg_runEstimate > 0 ? MIN(1, spent / sg_runEstimate) : 0;
    double bySteps = sg_runSteps ? (double)sg_runStep / sg_runSteps : 0;
    CGFloat fill = MAX(sg_bannerRing.strokeEnd, MIN(byTime, bySteps));
    sg_bannerRing.strokeColor = runnerAccent().CGColor;
    [CATransaction begin];
    [CATransaction setAnimationDuration:0.25];
    sg_bannerRing.strokeEnd = fill;
    [CATransaction commit];
    if (sg_askText) {
        // Asking: a hand where the ring was, what to do as the title, the seconds left to do it.
        sg_bannerTrack.hidden = sg_bannerRing.hidden = YES;
        sg_bannerMark.image = runnerSymbol(@"hand.point.up.left.fill", 17, UIFontWeightSemibold);
        sg_bannerMark.tintColor = runnerAccent();
        sg_bannerTitle.text = sg_askText;
        sg_bannerCount.text = [NSString stringWithFormat:@"%.0f s", ceil(MAX(0, sg_askEnds - runnerNow()))];
    } else {
        sg_bannerTrack.hidden = sg_bannerRing.hidden = NO;
        sg_bannerMark.image = nil;
        sg_bannerTitle.text = sg_runName;
        sg_bannerCount.text = [NSString stringWithFormat:@"%lu/%lu · %.0f s", (unsigned long)sg_runStep, (unsigned long)sg_runSteps, ceil(left)];
    }
    layoutBanner();
    slideBanner(YES);
}

static void askBanner(NSString *text, NSTimeInterval limit) {
    dispatch_async(dispatch_get_main_queue(), ^{
        sg_askText = text;
        sg_askEnds = runnerNow() + limit;
        if (text) [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeWarning];
        if (sg_bannerTimer) updateBanner();
    });
}

static void startBanner(NSString *name, NSArray *steps) {
    NSTimeInterval estimate = 0;
    for (id step in steps)
        if ([step isKindOfClass:NSDictionary.class]) estimate += estimateOf(step);
    dispatch_async(dispatch_get_main_queue(), ^{
        sg_runStarted = runnerNow();
        sg_runEstimate = estimate;
        sg_runSteps = steps.count;
        sg_runStep = 1;
        sg_runName = name;
        sg_bannerRing.strokeEnd = 0;
        [sg_bannerTimer invalidate];
        sg_bannerTimer = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) { updateBanner(); }];
        updateBanner();
    });
}

static void stepBanner(NSUInteger step) {
    dispatch_async(dispatch_get_main_queue(), ^{ sg_runStep = step; });
}

static void endBanner(NSString *text, BOOL ok) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [sg_bannerTimer invalidate];
        sg_bannerTimer = nil;
        makeBanner();
        sg_bannerTrack.hidden = sg_bannerRing.hidden = YES;
        sg_bannerMark.image = runnerSymbol(ok ? @"checkmark.circle.fill" : @"exclamationmark.octagon.fill", 22, UIFontWeightSemibold);
        sg_bannerMark.tintColor = ok ? runnerAccent() : UIColor.systemRedColor;
        sg_bannerMark.transform = CGAffineTransformMakeScale(0.4, 0.4);
        sg_bannerTitle.text = text;
        sg_bannerCount.text = @"";
        layoutBanner();
        slideBanner(YES);
        [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.55 initialSpringVelocity:0 options:0 animations:^{
            sg_bannerMark.transform = CGAffineTransformIdentity;
        } completion:nil];
        UINotificationFeedbackGenerator *haptic = [UINotificationFeedbackGenerator new];
        [haptic notificationOccurred:ok ? UINotificationFeedbackTypeSuccess : UINotificationFeedbackTypeError];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!sg_bannerTimer) slideBanner(NO);
        });
    });
}

// The run's video ended: its line, the last of the results.
static void endVideo(NSString *resultPath) {
    if (!SGTestVideoRecording()) return;
    double seconds = 0;
    unsigned long long bytes = 0;
    BOOL written = SGTestVideoStop(&seconds, &bytes);
    NSString *file = [resultPath.lastPathComponent.stringByDeletingPathExtension stringByAppendingString:@"-video.mp4"];
    writeLines(resultPath, @[written ? [NSString stringWithFormat:@"== video: %@, %.1f s, %.1f MB", file, seconds, bytes / 1048576.0]
                                     : @"== video: not written"]);
}

void SGTestRun(NSDictionary *run, NSString *resultPath) {
    NSArray *steps = [run[@"steps"] isKindOfClass:NSArray.class] ? run[@"steps"] : @[];
    [NSFileManager.defaultManager createFileAtPath:resultPath contents:nil attributes:nil];
    sg_resultPath = resultPath;
    sg_shots = 0;
    sg_recordings = 0;
    sg_lockClips = 0;
    writeLines(resultPath, @[[NSString stringWithFormat:@"== run %@, %lu step(s), build %s, at %@", run[@"id"] ?: @"?",
                              (unsigned long)steps.count, SG_VERSION, NSDate.date]]);
    sg_logStart = (SGLogContents() ?: @"").length;
    // A freeze during the run logs where the main thread was stuck (each one over a second).
    SGHangSamplerWatchFreezes(@"test run");
    startBanner([run[@"id"] description] ?: @"A test", steps);
    // The run on video unless it says {"video": false}; without it (not allowed), its shots are pictures again.
    if (![run[@"video"] isEqual:@NO]) {
        NSString *video = [resultPath.stringByDeletingPathExtension stringByAppendingString:@"-video.mp4"];
        NSString *why = nil;
        BOOL recording = SGTestVideoStart(video, &why);
        writeLines(resultPath, @[recording ? @"   video: the run is recorded; times below are into it"
                                           : [NSString stringWithFormat:@"   video: not recorded (%@), shots are pictures", why ?: @"?"]]);
    }
    CFTimeInterval started = runnerNow();
    for (NSUInteger i = 0; i < steps.count; i++) {
        NSDictionary *step = [steps[i] isKindOfClass:NSDictionary.class] ? steps[i] : @{};
        stepBanner(i + 1);
        NSString *label = step[@"label"] ? [NSString stringWithFormat:@" (%@)", step[@"label"]] : @"";
        double inVideo = SGTestVideoNow();
        NSString *when = inVideo >= 0 ? [NSString stringWithFormat:@" @ %.2f s of the video", inVideo] : @"";
        writeLines(resultPath, @[[NSString stringWithFormat:@"%7.0f ms step %lu: %@%@%@", (runnerNow() - started) * 1000,
                                  (unsigned long)i + 1, step[@"do"] ?: @"?", label, when]]);
        @try {
            NSArray<NSString *> *lines = runStep(step);
            if (lines.count) writeLines(resultPath, lines);
        } @catch (NSException *exception) {
            writeLines(resultPath, @[[NSString stringWithFormat:@"== failed at step %lu: %@", (unsigned long)i + 1, exception.reason ?: exception.name]]);
            SGLog(@"test runner: %@ failed at step %lu: %@", run[@"id"] ?: @"?", (unsigned long)i + 1, exception.reason);
            endBanner([NSString stringWithFormat:@"Test stopped at step %lu of %lu", (unsigned long)i + 1, (unsigned long)steps.count], NO);
            endVideo(resultPath);
            SGHangSamplerStopFreezes();
            return;
        }
    }
    writeLines(resultPath, @[[NSString stringWithFormat:@"== done in %.1f s", runnerNow() - started]]);
    endVideo(resultPath);
    SGHangSamplerStopFreezes();
    SGLog(@"test runner: %@ done, %lu step(s)", run[@"id"] ?: @"?", (unsigned long)steps.count);
    endBanner([NSString stringWithFormat:@"Test finished in %.0f s", runnerNow() - started], YES);
}

#pragma mark - asking first

// A run waits for the phone's owner to start it (asked for on 1 December: the phone may be in their hand doing other
// things). It is a card at the top of the screen, not an alert (an alert held the screen, so the playlist a test needs
// could not be opened first): the run's name, "Ready · 36 steps · about 31 s", and Start. Swiped up or its handle
// tapped, it shrinks to a small pill at the right edge, which can be dragged up and down and is tapped to bring the
// card back: the run keeps waiting there however long the app is used or put away, so it never takes a restart to get
// back to it (asked for on 2 December, with the close button gone). Its window is only the card's or the pill's size,
// so the app around it is used as usual.
@interface SGTestPromptStrip : UIWindow
@property (nonatomic, copy) void (^onStart)(void);
@property (nonatomic) BOOL collapsed;
@property (nonatomic, strong) SGRunnerGlass *card;
@property (nonatomic, strong) UIView *full, *small;
@property (nonatomic, strong) UIView *pulse;
@property (nonatomic) CGFloat pillY;   // the pill's top, where it was dragged to
@property (nonatomic) CGFloat dragFrom;
- (CGRect)cardFrame;
- (CGRect)pillFrame;
@end

static const CGFloat kCardHeight = 82, kPillWidth = 58, kPillHeight = 44, kEdge = 10;

@implementation SGTestPromptStrip
- (CGRect)cardFrame {
    CGRect screen = self.windowScene.coordinateSpace.bounds;
    CGFloat width = MIN(screen.size.width - 2 * kEdge, 400);
    return CGRectMake((screen.size.width - width) / 2, topInset(self.windowScene), width, kCardHeight);
}

- (CGRect)pillFrame {
    CGRect screen = self.windowScene.coordinateSpace.bounds;
    CGFloat top = topInset(self.windowScene);
    CGFloat y = MIN(MAX(self.pillY ?: top, top), screen.size.height - kPillHeight - 110);
    return CGRectMake(screen.size.width - kPillWidth - kEdge, y, kPillWidth, kPillHeight);
}

- (void)startTapped {
    UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [haptic impactOccurred];
    [UIView animateWithDuration:0.25 animations:^{
        self.card.transform = CGAffineTransformMakeScale(0.96, 0.96);
        self.card.alpha = 0;
    } completion:^(BOOL finished) {
        self.hidden = YES;
    }];
    if (self.onStart) self.onStart();
}

- (void)setCollapsed:(BOOL)collapsed animated:(BOOL)animated {
    _collapsed = collapsed;
    [[[UISelectionFeedbackGenerator alloc] init] selectionChanged];
    CGRect target = collapsed ? self.pillFrame : self.cardFrame;
    void (^change)(void) = ^{
        self.frame = target;
        self.card.frame = self.bounds;
        self.card.radius = collapsed ? kPillHeight / 2 : 24;
        self.full.alpha = collapsed ? 0 : 1;
        self.small.alpha = collapsed ? 1 : 0;
        self.full.transform = collapsed ? CGAffineTransformMakeScale(0.85, 0.85) : CGAffineTransformIdentity;
        self.small.transform = collapsed ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.6, 0.6);
    };
    if (animated)
        [UIView animateWithDuration:0.55 delay:0 usingSpringWithDamping:0.8 initialSpringVelocity:0
                            options:UIViewAnimationOptionBeginFromCurrentState animations:change completion:nil];
    else
        change();
    [self breathe:collapsed];
}

- (void)hideTapped {
    [self setCollapsed:YES animated:YES];
}

- (void)showTapped {
    [self setCollapsed:NO animated:YES];
}

// The card swiped up: it follows the finger and, let go high enough or fast enough, shrinks to the pill, else goes back.
// The pill: dragged up or down the right edge, and left where it is let go.
- (void)dragged:(UIPanGestureRecognizer *)pan {
    CGFloat y = [self convertPoint:[pan locationInView:self] toCoordinateSpace:self.windowScene.coordinateSpace].y;
    if (pan.state == UIGestureRecognizerStateBegan) self.dragFrom = y;
    CGFloat by = y - self.dragFrom;
    if (self.collapsed) {
        if (pan.state == UIGestureRecognizerStateBegan) self.dragFrom = y - self.frame.origin.y;
        else {
            self.pillY = y - self.dragFrom;
            self.frame = self.pillFrame;
        }
        return;
    }
    if (pan.state == UIGestureRecognizerStateChanged) {
        self.card.transform = CGAffineTransformMakeTranslation(0, by < 0 ? by : by * 0.15);
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        BOOL away = pan.state == UIGestureRecognizerStateEnded && (by < -24 || [pan velocityInView:self].y < -300);
        [UIView animateWithDuration:0.4 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0
                            options:UIViewAnimationOptionBeginFromCurrentState animations:^{
            self.card.transform = CGAffineTransformIdentity;
        } completion:nil];
        if (away) [self setCollapsed:YES animated:YES];
    }
}

// The pill's dot breathes while the run waits.
- (void)breathe:(BOOL)on {
    [self.pulse.layer removeAllAnimations];
    if (!on) return;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @1;
    fade.toValue = @0.3;
    fade.duration = 1.1;
    fade.autoreverses = YES;
    fade.repeatCount = HUGE_VALF;
    fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.pulse.layer addAnimation:fade forKey:@"breathe"];
}
@end

static SGTestPromptStrip *sg_prompt;
static BOOL sg_asking;

static UIView *iconTile(CGFloat size) {
    UIView *tile = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size, size)];
    tile.backgroundColor = [runnerAccent() colorWithAlphaComponent:0.18];
    tile.layer.cornerRadius = size / 2;
    UIImageView *icon = [[UIImageView alloc] initWithImage:runnerSymbol(@"testtube.2", size * 0.45, UIFontWeightSemibold)];
    icon.tintColor = runnerAccent();
    icon.contentMode = UIViewContentModeCenter;
    icon.frame = tile.bounds;
    [tile addSubview:icon];
    return tile;
}

void SGTestRunAsk(NSDictionary *run, NSString *key, void (^start)(void), void (^later)(void)) {
    // The runner's own harness (harness/testrunner), which cannot tap Start, says so; nothing else sets it.
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"spotifyglass.testrunner.startWithoutAsking"]) {
        start();
        return;
    }
    UIWindowScene *scene = activeScene();
    if (sg_asking || !scene) {
        if (later) later();
        return;
    }
    NSArray *steps = [run[@"steps"] isKindOfClass:NSArray.class] ? run[@"steps"] : @[];
    NSTimeInterval estimate = 0;
    for (id step in steps)
        if ([step isKindOfClass:NSDictionary.class]) estimate += estimateOf(step);
    sg_asking = YES;

    SGTestPromptStrip *strip = [[SGTestPromptStrip alloc] initWithWindowScene:scene];
    sg_prompt = strip;
    strip.windowLevel = UIWindowLevelAlert + 2;
    strip.backgroundColor = UIColor.clearColor;
    strip.frame = strip.cardFrame;
    CGFloat width = strip.frame.size.width;

    strip.card = [[SGRunnerGlass alloc] initWithFrame:strip.bounds radius:24];
    [strip addSubview:strip.card];
    UIView *content = strip.card.content;

    // The card: icon, name and what it is, Start; a handle under it.
    strip.full = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, kCardHeight)];
    strip.full.autoresizingMask = UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleBottomMargin;
    [content addSubview:strip.full];
    UIView *tile = iconTile(42);
    tile.frame = CGRectMake(16, 15, 42, 42);
    [strip.full addSubview:tile];

    UIButton *go = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *look = [UIButtonConfiguration filledButtonConfiguration];
    look.baseBackgroundColor = runnerAccent();
    look.baseForegroundColor = UIColor.blackColor;
    look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    look.image = runnerSymbol(@"play.fill", 12, UIFontWeightBold);
    look.imagePadding = 6;
    look.contentInsets = NSDirectionalEdgeInsetsMake(0, 14, 0, 16);
    look.attributedTitle = [[NSAttributedString alloc] initWithString:@"Start"
        attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightBold]}];
    go.configuration = look;
    go.accessibilityLabel = @"Start test";
    go.frame = CGRectMake(width - 16 - 90, 17, 90, 38);
    [go addTarget:strip action:@selector(startTapped) forControlEvents:UIControlEventTouchUpInside];
    [strip.full addSubview:go];

    CGFloat textX = CGRectGetMaxX(tile.frame) + 12, textWidth = CGRectGetMinX(go.frame) - 10 - textX;
    UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(textX, 16, textWidth, 21)];
    name.text = [run[@"id"] description] ?: @"A test";
    name.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    name.textColor = SGRPrimary();
    name.lineBreakMode = NSLineBreakByTruncatingMiddle;
    name.accessibilityIdentifier = @"test-name";
    [strip.full addSubview:name];
    UILabel *about = [[UILabel alloc] initWithFrame:CGRectMake(textX, 38, textWidth, 18)];
    NSMutableAttributedString *aboutText = [[NSMutableAttributedString alloc] initWithString:@"Ready"
        attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold], NSForegroundColorAttributeName: runnerAccent()}];
    [aboutText appendAttributedString:[[NSAttributedString alloc]
        initWithString:[NSString stringWithFormat:@" · %lu step%@ · about %.0f s", (unsigned long)steps.count, steps.count == 1 ? @"" : @"s",
                        MAX(1, ceil(estimate))]
            attributes:@{NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:12.5 weight:UIFontWeightRegular],
                         NSForegroundColorAttributeName: SGRSecondary()}]];
    about.attributedText = aboutText;
    about.adjustsFontSizeToFitWidth = YES;
    about.minimumScaleFactor = 0.8;
    about.accessibilityIdentifier = @"test-about";
    [strip.full addSubview:about];

    UIButton *handle = [UIButton buttonWithType:UIButtonTypeCustom];
    handle.frame = CGRectMake((width - 120) / 2, kCardHeight - 18, 120, 18);
    handle.accessibilityLabel = @"Hide test";
    [handle addTarget:strip action:@selector(hideTapped) forControlEvents:UIControlEventTouchUpInside];
    UIView *grip = [[UIView alloc] initWithFrame:CGRectMake((120 - 36) / 2, 7, 36, 4)];
    grip.backgroundColor = [UIColor colorWithWhite:1 alpha:0.3];
    grip.layer.cornerRadius = 2;
    grip.userInteractionEnabled = NO;
    [handle addSubview:grip];
    [strip.full addSubview:handle];

    // The pill: the icon with a breathing dot, tapped to bring the card back.
    strip.small = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kPillWidth, kPillHeight)];
    strip.small.alpha = 0;
    [content addSubview:strip.small];
    UIButton *pill = [UIButton buttonWithType:UIButtonTypeCustom];
    pill.frame = strip.small.bounds;
    pill.accessibilityLabel = @"Show test";
    [pill setImage:runnerSymbol(@"testtube.2", 18, UIFontWeightSemibold) forState:UIControlStateNormal];
    pill.tintColor = runnerAccent();
    [pill addTarget:strip action:@selector(showTapped) forControlEvents:UIControlEventTouchUpInside];
    [strip.small addSubview:pill];
    strip.pulse = [[UIView alloc] initWithFrame:CGRectMake(kPillWidth - 17, 9, 8, 8)];
    strip.pulse.backgroundColor = runnerAccent();
    strip.pulse.layer.cornerRadius = 4;
    strip.pulse.userInteractionEnabled = NO;
    [strip.small addSubview:strip.pulse];

    [strip addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:strip action:@selector(dragged:)]];

    NSString *runName = [run[@"id"] description] ?: @"?";
    __weak SGTestPromptStrip *weakStrip = strip;
    strip.onStart = ^{
        sg_asking = NO;
        SGLog(@"test runner: %@ started from the card", runName);
        // Let go of the card once it has faded.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (sg_prompt == weakStrip) sg_prompt = nil;
        });
        start();
    };

    // In from above, with a light tap.
    strip.hidden = NO;
    strip.card.transform = CGAffineTransformMakeTranslation(0, -kCardHeight - 40);
    [UIView animateWithDuration:0.6 delay:0 usingSpringWithDamping:0.78 initialSpringVelocity:0 options:0 animations:^{
        strip.card.transform = CGAffineTransformIdentity;
    } completion:nil];
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    SGLog(@"test runner: %@ waits on the card", runName);
}

static BOOL sg_running;

BOOL SGTestRunPending(void) {
    if (sg_running || ![NSUserDefaults.standardUserDefaults boolForKey:SGKeyUpdateTestBuilds]) return NO;
    NSString *folder = SGTestRunFolder();
    NSString *request = [folder stringByAppendingPathComponent:@"test-run.json"];
    NSData *data = [NSData dataWithContentsOfFile:request];
    if (!data || sg_asking) return NO;
    id run = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    NSString *results = [folder stringByAppendingPathComponent:@"test-results"];
    [NSFileManager.defaultManager createDirectoryAtPath:results withIntermediateDirectories:YES attributes:nil error:nil];
    if (![run isKindOfClass:NSDictionary.class]) {
        [@"== the run was not JSON\n" writeToFile:[results stringByAppendingPathComponent:@"unreadable.txt"] atomically:YES
                                       encoding:NSUTF8StringEncoding error:nil];
        return NO;
    }
    NSString *name = [[run[@"id"] description] stringByReplacingOccurrencesOfString:@"/" withString:@"-"] ?: @"run";
    NSString *path = [results stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"txt"]];
    SGTestRunAsk(run, [NSString stringWithFormat:@"usb:%lu", (unsigned long)data.hash], ^{
        [NSFileManager.defaultManager removeItemAtPath:request error:nil];
        sg_running = YES;
        SGLog(@"test runner: %@ started", name);
        dispatch_async(SGTestRunQueue(), ^{
            SGTestRun(run, path);
            dispatch_async(dispatch_get_main_queue(), ^{ sg_running = NO; });
        });
    }, nil);
    return YES;
}

__attribute__((constructor)) static void watchForTestRuns(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        // A run-loop timer on main: nothing while the app is in the background, when there is no screen to test.
        [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { SGTestRunPending(); }];
    });
}
