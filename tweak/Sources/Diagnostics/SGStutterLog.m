#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "SGStutterLog.h"

NSString *const SGStutterLogDidChangeNotification = @"SGStutterLogDidChangeNotification";
const double SGStutterThreshold = 0.1;
// Each stutter is logged, but no more than one line a second; the ones between are counted into the next line.
static const double kQuietBetweenLines = 1.0;

NSString *SGStutterDescribe(double gapSeconds, NSString *slowest, double slowestMs, NSString *last) {
    NSMutableString *line = [NSMutableString stringWithFormat:@"stutter: %.0f ms", gapSeconds * 1000];
    if (slowestMs >= 0 && slowest.length) {
        [line appendFormat:@"; slowest layout %@ %.0f ms", slowest, slowestMs];
        if (last.length && ![last isEqualToString:slowest]) [line appendFormat:@", last %@", last];
    } else {
        [line appendString:@"; nothing laid out (drawing, decoding or work on the main thread)"];
    }
    return line;
}

#pragma mark - the layouts

static BOOL sg_watching;
static Class sg_lastClass, sg_slowClass;
static double sg_slowSeconds = -1;
// The frame before's slowest: the tick that sees a long gap can come a frame after the layout that made it (the
// display link's timestamp is the frame shown, not the moment it fires), and that layout is reset by then.
static Class sg_earlierClass;
static double sg_earlierSeconds = -1;
static void (*sg_originalLayout)(id, SEL, CALayer *);
static void (*sg_originalLayerLayout)(CALayer *, SEL);

static void noteLayout(Class kind, double took) {
    sg_lastClass = kind;
    if (took > sg_slowSeconds) {
        sg_slowSeconds = took;
        sg_slowClass = kind;
    }
}

static void watchedLayout(UIView *self, SEL _cmd, CALayer *layer) {
    if (!sg_watching) {
        sg_originalLayout(self, _cmd, layer);
        return;
    }
    CFTimeInterval start = CACurrentMediaTime();
    sg_originalLayout(self, _cmd, layer);
    noteLayout(object_getClass(self), CACurrentMediaTime() - start);
}

// Newer UIKit can lay a view out without going through its layoutSublayersOfLayer:, but every layout still goes
// through the layer's own layoutSublayers; the view that owns the layer is the one named.
static void watchedLayerLayout(CALayer *self, SEL _cmd) {
    if (!sg_watching) {
        sg_originalLayerLayout(self, _cmd);
        return;
    }
    CFTimeInterval start = CACurrentMediaTime();
    sg_originalLayerLayout(self, _cmd);
    id owner = self.delegate;
    noteLayout(object_getClass(owner ?: self), CACurrentMediaTime() - start);
}

static void hookLayouts(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method method = class_getInstanceMethod(UIView.class, @selector(layoutSublayersOfLayer:));
        if (method) sg_originalLayout = (void (*)(id, SEL, CALayer *))method_setImplementation(method, (IMP)watchedLayout);
        Method layer = class_getInstanceMethod(CALayer.class, @selector(layoutSublayers));
        if (layer) sg_originalLayerLayout = (void (*)(CALayer *, SEL))method_setImplementation(layer, (IMP)watchedLayerLayout);
        if (!method && !layer) SGLog(@"stutter: no layout methods found, layouts not named");
    });
}

#pragma mark - the frames

@interface SGStutterWatch : NSObject
@property (nonatomic, strong) CADisplayLink *link;
@property (nonatomic) CFTimeInterval last, lastLine;
@property (nonatomic) NSUInteger count, unlogged;
@end

@implementation SGStutterWatch

+ (instancetype)shared {
    static SGStutterWatch *watch;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ watch = [SGStutterWatch new]; });
    return watch;
}

- (void)start {
    if (self.link) return;
    hookLayouts();
    // The link keeps the watch, which lives for the app anyway.
    self.link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    [self.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    self.last = 0;
    sg_watching = YES;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(paused) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(resumed) name:UIApplicationDidBecomeActiveNotification object:nil];
    SGLog(@"stutter: watching for frames %.0f ms apart or more", SGStutterThreshold * 1000);
}

- (void)stop {
    if (!self.link) return;
    [self.link invalidate];
    self.link = nil;
    sg_watching = NO;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    SGLog(@"stutter: stopped watching, %lu noted", (unsigned long)self.count);
}

- (void)paused {
    self.link.paused = YES;
}

- (void)resumed {
    // The gap while away is not a stutter.
    self.last = 0;
    self.link.paused = NO;
}

- (void)tick:(CADisplayLink *)link {
    CFTimeInterval now = link.timestamp;
    double gap = self.last > 0 ? now - self.last : 0;
    self.last = now;
    BOOL active = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (gap >= SGStutterThreshold && active) {
        self.count++;
        if (now - self.lastLine >= kQuietBetweenLines) {
            BOOL earlier = sg_earlierClass && sg_earlierSeconds > sg_slowSeconds;
            Class slow = earlier ? sg_earlierClass : sg_slowClass;
            double seconds = earlier ? sg_earlierSeconds : sg_slowSeconds;
            NSString *line = SGStutterDescribe(gap, slow ? NSStringFromClass(slow) : nil,
                                               slow ? seconds * 1000 : -1, sg_lastClass ? NSStringFromClass(sg_lastClass) : nil);
            if (self.unlogged) line = [line stringByAppendingFormat:@" (+%lu more since the last line)", (unsigned long)self.unlogged];
            SGLog(@"%@", line);
            self.lastLine = now;
            self.unlogged = 0;
        } else {
            self.unlogged++;
        }
    }
    // A gap logged uses up both; otherwise this frame's slowest is kept for one more.
    BOOL logged = gap >= SGStutterThreshold && active;
    sg_earlierClass = logged ? nil : sg_slowClass;
    sg_earlierSeconds = logged ? -1 : sg_slowSeconds;
    sg_slowClass = nil;
    sg_slowSeconds = -1;
}

@end

BOOL SGStutterLogOn(void) {
    return SGFlag(SGKeyStutterLog, NO);
}

void SGStutterLogSetOn(BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:SGKeyStutterLog];
    [NSNotificationCenter.defaultCenter postNotificationName:SGStutterLogDidChangeNotification object:nil];
}

NSUInteger SGStutterCount(void) {
    return SGStutterWatch.shared.count;
}

static void follow(void) {
    if (SGStutterLogOn()) [SGStutterWatch.shared start];
    else [SGStutterWatch.shared stop];
}

void SGStutterLogStart(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:SGStutterLogDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *note) { follow(); }];
        follow();
    });
}
