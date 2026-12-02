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
// Steps: wait {s}; tap {text|id|label|class [index] | at "x,y"}; swipe {from "x,y" | a view, by "dx,dy" [duration]};
// open (the player, as the pill's tap opens it); next; previous; pause; resume; record {s [label]}; dump {label}; state; log {filter, n}: the app's log lines since the
// run began that hold filter, the last n.
//
// Touches are made as Diagnostics/Driver.m makes them (a UITouch with the IOHIDEvent UIKit's recognizers read, sent
// through -[UIApplication sendEvent:]); that file is compiled only with SG_DRIVER, so the part needed is here.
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

// Runs `block` on main from the runner's queue and hands back its result; an exception inside comes back out here.
static id onMain(id (^block)(void)) {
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
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC))) != 0) fail(@"the main thread did not answer in 5 s");
    if (raised) @throw raised;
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
    [self.lines addObject:[NSString stringWithFormat:@"  %6.0f ms f%-4lu %@", (CACurrentMediaTime() - self.started) * 1000, (unsigned long)self.frames, line]];
}
@end

static NSArray<NSString *> *record(NSTimeInterval seconds) {
    SGFrameRecorder *recorder = [SGFrameRecorder new];
    recorder.lines = [NSMutableArray array];
    __block CADisplayLink *link = nil;
    onMain(^id {
        recorder.started = CACurrentMediaTime();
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
static NSArray<NSString *> *runStep(NSDictionary *step) {
    NSString *what = step[@"do"];
    if ([what isEqualToString:@"wait"]) {
        usleep((useconds_t)([step[@"s"] doubleValue] * 1e6));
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

// The strip and the banner in the redesign's own look (asked on 2 December: "does it follow the app's design?"): a dark
// glass capsule like the now playing bar's, white text, the accent colour (Spotify's green while none is picked).
static UIColor *runnerAccent(void) {
    return SGRAccentColor() ?: [UIColor colorWithRed:0x1E / 255.0 green:0xD7 / 255.0 blue:0x60 / 255.0 alpha:1];
}

static UIVisualEffectView *glassCapsule(CGRect frame) {
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
    glass.frame = frame;
    glass.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    SGShapeGlass(glass, frame.size.height / 2, YES);
    return glass;
}

#pragma mark - the banner

// A small banner at the top of the screen while a run goes, so the phone's owner knows a test is driving the app and
// when it ends (asked for on 1 December): "Test running · step 3 of 12 · 5 s left", then "Test finished" or where it
// stopped, for two seconds. Its window takes no touches, and the frame log does not look at it.
static UIWindow *sg_bannerWindow;
static UILabel *sg_bannerLabel;
static UIVisualEffectView *sg_bannerGlass;
static UIView *sg_bannerDot;
static NSTimer *sg_bannerTimer;
static CFTimeInterval sg_runStarted, sg_runEstimate;
static NSUInteger sg_runStep, sg_runSteps;

// How long a step should take, for the countdown.
static NSTimeInterval estimateOf(NSDictionary *step) {
    NSString *what = step[@"do"];
    if ([what isEqualToString:@"wait"] || [what isEqualToString:@"record"]) return [step[@"s"] doubleValue];
    if ([what isEqualToString:@"swipe"]) return (step[@"duration"] ? [step[@"duration"] doubleValue] : 0.25) + 0.05;
    if ([what isEqualToString:@"log"]) return 0.35;
    return 0.1;
}

static void showBanner(NSString *text, UIColor *color) {
    if (!sg_bannerWindow) {
        UIWindowScene *scene = nil;
        for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes)
            if ([candidate isKindOfClass:UIWindowScene.class] && candidate.activationState == UISceneActivationStateForegroundActive)
                scene = (UIWindowScene *)candidate;
        if (!scene) return;
        sg_bannerWindow = [[UIWindow alloc] initWithWindowScene:scene];
        sg_bannerWindow.windowLevel = UIWindowLevelAlert + 1;
        sg_bannerWindow.userInteractionEnabled = NO;
        sg_bannerWindow.backgroundColor = UIColor.clearColor;
        sg_bannerLabel = [UILabel new];
        sg_bannerLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];
        sg_bannerLabel.textColor = SGRPrimary();
        sg_bannerDot = [UIView new];
        sg_bannerDot.layer.cornerRadius = 4;
    }
    sg_bannerLabel.text = text;
    sg_bannerDot.backgroundColor = color;
    CGSize size = [sg_bannerLabel sizeThatFits:CGSizeMake(320, 32)];
    CGFloat height = 32, width = MIN(size.width + 44, 360), top = sg_bannerWindow.windowScene.statusBarManager.statusBarFrame.size.height + 4;
    CGRect screen = sg_bannerWindow.windowScene.coordinateSpace.bounds;
    sg_bannerWindow.frame = CGRectMake((screen.size.width - width) / 2, top, width, height);
    if (!sg_bannerGlass || !CGSizeEqualToSize(sg_bannerGlass.bounds.size, sg_bannerWindow.bounds.size)) {
        [sg_bannerGlass removeFromSuperview];
        sg_bannerGlass = glassCapsule(sg_bannerWindow.bounds);
        [sg_bannerGlass.contentView addSubview:sg_bannerDot];
        [sg_bannerGlass.contentView addSubview:sg_bannerLabel];
        [sg_bannerWindow addSubview:sg_bannerGlass];
    }
    sg_bannerDot.frame = CGRectMake(14, (height - 8) / 2, 8, 8);
    sg_bannerLabel.frame = CGRectMake(30, 0, width - 44, height);
    sg_bannerWindow.hidden = NO;
}

static void updateBanner(void) {
    NSTimeInterval left = MAX(0, sg_runEstimate - (CACurrentMediaTime() - sg_runStarted));
    showBanner([NSString stringWithFormat:@"Test running · step %lu of %lu · %.0f s left", (unsigned long)sg_runStep,
                (unsigned long)sg_runSteps, ceil(left)], runnerAccent());
}

static void startBanner(NSArray *steps) {
    NSTimeInterval estimate = 0;
    for (id step in steps)
        if ([step isKindOfClass:NSDictionary.class]) estimate += estimateOf(step);
    dispatch_async(dispatch_get_main_queue(), ^{
        sg_runStarted = CACurrentMediaTime();
        sg_runEstimate = estimate;
        sg_runSteps = steps.count;
        sg_runStep = 1;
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
        showBanner(text, ok ? runnerAccent() : UIColor.systemRedColor);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!sg_bannerTimer) sg_bannerWindow.hidden = YES;
        });
    });
}

void SGTestRun(NSDictionary *run, NSString *resultPath) {
    NSArray *steps = [run[@"steps"] isKindOfClass:NSArray.class] ? run[@"steps"] : @[];
    [NSFileManager.defaultManager createFileAtPath:resultPath contents:nil attributes:nil];
    writeLines(resultPath, @[[NSString stringWithFormat:@"== run %@, %lu step(s), build %s, at %@", run[@"id"] ?: @"?",
                              (unsigned long)steps.count, SG_VERSION, NSDate.date]]);
    sg_logStart = (SGLogContents() ?: @"").length;
    startBanner(steps);
    CFTimeInterval started = CACurrentMediaTime();
    for (NSUInteger i = 0; i < steps.count; i++) {
        NSDictionary *step = [steps[i] isKindOfClass:NSDictionary.class] ? steps[i] : @{};
        stepBanner(i + 1);
        NSString *label = step[@"label"] ? [NSString stringWithFormat:@" (%@)", step[@"label"]] : @"";
        writeLines(resultPath, @[[NSString stringWithFormat:@"%7.0f ms step %lu: %@%@", (CACurrentMediaTime() - started) * 1000,
                                  (unsigned long)i + 1, step[@"do"] ?: @"?", label]]);
        @try {
            NSArray<NSString *> *lines = runStep(step);
            if (lines.count) writeLines(resultPath, lines);
        } @catch (NSException *exception) {
            writeLines(resultPath, @[[NSString stringWithFormat:@"== failed at step %lu: %@", (unsigned long)i + 1, exception.reason ?: exception.name]]);
            SGLog(@"test runner: %@ failed at step %lu: %@", run[@"id"] ?: @"?", (unsigned long)i + 1, exception.reason);
            endBanner([NSString stringWithFormat:@"Test stopped at step %lu of %lu", (unsigned long)i + 1, (unsigned long)steps.count], NO);
            return;
        }
    }
    writeLines(resultPath, @[[NSString stringWithFormat:@"== done in %.1f s", CACurrentMediaTime() - started]]);
    SGLog(@"test runner: %@ done, %lu step(s)", run[@"id"] ?: @"?", (unsigned long)steps.count);
    endBanner([NSString stringWithFormat:@"Test finished in %.0f s", CACurrentMediaTime() - started], YES);
}

#pragma mark - asking first

// A run waits for the phone's owner to start it (asked for on 1 December: the phone may be in their hand doing other
// things): "Test ready" with what it is and how long, Start or Not now. Not now leaves it waiting and asks again when
// the app next comes to the front.
static BOOL sg_asking;
static NSMutableSet<NSString *> *sg_putOff;

BOOL SGTestRunPutOff(NSString *key) {
    return key && [sg_putOff containsObject:key];
}

// The prompt is a strip at the top of the screen, not an alert: an alert covered the screen and held it, so the phone's
// owner could not first open the playlist a test needs (asked for on 2 December). Its window is only the strip's size,
// so the app under it is used as usual until Start or the close button is tapped.
@interface SGTestPromptStrip : UIWindow
@property (nonatomic, copy) void (^onStart)(void);
@property (nonatomic, copy) void (^onClose)(void);
@end

@implementation SGTestPromptStrip
- (void)startTapped {
    self.hidden = YES;
    if (self.onStart) self.onStart();
}
- (void)closeTapped {
    self.hidden = YES;
    if (self.onClose) self.onClose();
}
@end

static SGTestPromptStrip *sg_prompt;

void SGTestRunAsk(NSDictionary *run, NSString *key, void (^start)(void), void (^later)(void)) {
    // The runner's own harness (harness/testrunner), which cannot tap Start, says so; nothing else sets it.
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"spotifyglass.testrunner.startWithoutAsking"]) {
        start();
        return;
    }
    if (sg_asking || SGTestRunPutOff(key)) {
        if (later) later();
        return;
    }
    UIWindowScene *scene = nil;
    for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes)
        if ([candidate isKindOfClass:UIWindowScene.class] && candidate.activationState == UISceneActivationStateForegroundActive)
            scene = (UIWindowScene *)candidate;
    if (!scene) {
        if (later) later();
        return;
    }
    NSArray *steps = [run[@"steps"] isKindOfClass:NSArray.class] ? run[@"steps"] : @[];
    NSTimeInterval estimate = 0;
    for (id step in steps)
        if ([step isKindOfClass:NSDictionary.class]) estimate += estimateOf(step);
    sg_asking = YES;

    CGRect screen = scene.coordinateSpace.bounds;
    CGFloat width = MIN(screen.size.width - 16, 380), height = 48;
    CGFloat top = scene.statusBarManager.statusBarFrame.size.height + 4;
    sg_prompt = [[SGTestPromptStrip alloc] initWithWindowScene:scene];
    sg_prompt.windowLevel = UIWindowLevelAlert + 2;
    sg_prompt.frame = CGRectMake((screen.size.width - width) / 2, top, width, height);
    sg_prompt.backgroundColor = UIColor.clearColor;

    UIVisualEffectView *glass = glassCapsule(sg_prompt.bounds);
    [sg_prompt addSubview:glass];
    UIView *pill = glass.contentView;

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    close.tintColor = SGRSecondary();
    close.frame = CGRectMake(width - 44, 2, 40, height - 4);
    close.accessibilityLabel = @"Not now";
    [close addTarget:sg_prompt action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [pill addSubview:close];

    UIButton *go = [UIButton buttonWithType:UIButtonTypeSystem];
    [go setTitle:@"Start" forState:UIControlStateNormal];
    go.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    [go setTitleColor:UIColor.blackColor forState:UIControlStateNormal];
    go.backgroundColor = runnerAccent();
    go.layer.cornerRadius = 16;
    go.frame = CGRectMake(width - 44 - 72, (height - 32) / 2, 68, 32);
    [go addTarget:sg_prompt action:@selector(startTapped) forControlEvents:UIControlEventTouchUpInside];
    [pill addSubview:go];

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, CGRectGetMinX(go.frame) - 22, height)];
    label.numberOfLines = 2;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.7;
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc]
        initWithString:[NSString stringWithFormat:@"Test ready · %@", run[@"id"] ?: @"a test"]
            attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold], NSForegroundColorAttributeName: SGRPrimary()}];
    [text appendAttributedString:[[NSAttributedString alloc]
        initWithString:[NSString stringWithFormat:@"\n%lu step%@ · about %.0f s", (unsigned long)steps.count, steps.count == 1 ? @"" : @"s",
                        MAX(1, ceil(estimate))]
            attributes:@{NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular],
                         NSForegroundColorAttributeName: SGRSecondary()}]];
    label.attributedText = text;
    [pill addSubview:label];

    NSString *name = [run[@"id"] description] ?: @"?";
    sg_prompt.onStart = ^{
        sg_asking = NO;
        // Let go of the strip after its button is done with the tap.
        dispatch_async(dispatch_get_main_queue(), ^{ sg_prompt = nil; });
        start();
    };
    sg_prompt.onClose = ^{
        sg_asking = NO;
        // Let go of the strip after its button is done with the tap.
        dispatch_async(dispatch_get_main_queue(), ^{ sg_prompt = nil; });
        if (key) {
            if (!sg_putOff) sg_putOff = [NSMutableSet set];
            [sg_putOff addObject:key];
        }
        SGLog(@"test runner: %@ put off", name);
        if (later) later();
    };
    sg_prompt.hidden = NO;
}

static BOOL sg_running;

BOOL SGTestRunPending(void) {
    if (sg_running || ![NSUserDefaults.standardUserDefaults boolForKey:SGKeyUpdateTestBuilds]) return NO;
    NSString *folder = SGTestRunFolder();
    NSString *request = [folder stringByAppendingPathComponent:@"test-run.json"];
    NSData *data = [NSData dataWithContentsOfFile:request];
    if (!data || sg_asking) return NO;
    NSString *key = [NSString stringWithFormat:@"usb:%lu:%lu", (unsigned long)data.length, (unsigned long)data.hash];
    if (SGTestRunPutOff(key)) return NO;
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
    SGTestRunAsk(run, key, ^{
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
        // A run put off is asked about again the next time the app comes to the front.
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            [sg_putOff removeAllObjects];
        }];
    });
}
