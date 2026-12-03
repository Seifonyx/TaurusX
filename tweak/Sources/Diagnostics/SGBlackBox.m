#import <UIKit/UIKit.h>
#import <mach/mach.h>
#import "Core/SGCore.h"
#import "SGBlackBox.h"

#ifndef SG_VERSION
#define SG_VERSION "harness"
#endif

static const NSUInteger kKeptLines = 300;
static NSString *const kStateLaunching = @"launching", *const kStateFront = @"front", *const kStateBack = @"back",
                *const kStateEnded = @"ended";

static NSURL *folder(void) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"spoti.pw" isDirectory:YES];
}

static NSURL *markerFile(void) {
    return [folder() URLByAppendingPathComponent:@"session.plist"];
}

static NSURL *reportFile(void) {
    return [folder() URLByAppendingPathComponent:@"last-close.log"];
}

static NSURL *offeredFile(void) {
    return [folder() URLByAppendingPathComponent:@"last-close.offered"];
}

NSString *SGBlackBoxStamp(NSDate *date) {
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    });
    @synchronized (formatter) {
        return [formatter stringFromDate:date];
    }
}

NSString *SGBlackBoxJudge(NSDictionary *marker) {
    if (![marker isKindOfClass:NSDictionary.class]) return nil;
    NSString *state = [marker[@"state"] isKindOfClass:NSString.class] ? marker[@"state"] : nil;
    NSString *exception = [marker[@"exception"] isKindOfClass:NSString.class] ? marker[@"exception"] : nil;
    NSInteger warnings = [marker[@"memoryWarnings"] respondsToSelector:@selector(integerValue)] ? [marker[@"memoryWarnings"] integerValue] : 0;
    NSString *version = [marker[@"version"] isKindOfClass:NSString.class] ? marker[@"version"] : @"?";
    if (exception.length) return [NSString stringWithFormat:@"Vesper %@ stopped on an exception: %@", version, exception];
    if ([state isEqualToString:kStateFront] || [state isEqualToString:kStateLaunching]) {
        NSString *where = [state isEqualToString:kStateLaunching] ? @"while starting" : @"while on screen";
        if (warnings > 0) {
            return [NSString stringWithFormat:@"Vesper %@ closed %@ after %ld memory warning%@, most likely out of memory", version, where,
                    (long)warnings, warnings == 1 ? @"" : @"s"];
        }
        return [NSString stringWithFormat:@"Vesper %@ closed %@: a crash, or a freeze the system ended", version, where];
    }
    return nil;
}

NSString *SGBlackBoxTail(NSString *log, NSString *since, NSUInteger limit) {
    NSMutableArray<NSString *> *kept = [NSMutableArray array];
    BOOL keeping = since.length == 0;
    for (NSString *line in [log componentsSeparatedByString:@"\n"]) {
        BOOL stamped = line.length >= 23 && [line characterAtIndex:4] == '-' && [line characterAtIndex:13] == ':';
        if (stamped) keeping = since.length == 0 || [[line substringToIndex:23] compare:since] != NSOrderedAscending;
        if (keeping && line.length) [kept addObject:line];
    }
    if (kept.count > limit) [kept removeObjectsInRange:NSMakeRange(0, kept.count - limit)];
    return [kept componentsJoinedByString:@"\n"];
}

#pragma mark - the running session

static NSMutableDictionary *sg_marker;
static dispatch_queue_t sg_queue;

static void save(void) {
    NSDictionary *copy = [sg_marker copy];
    dispatch_async(sg_queue, ^{
        [NSFileManager.defaultManager createDirectoryAtURL:folder() withIntermediateDirectories:YES attributes:nil error:nil];
        [copy writeToURL:markerFile() error:nil];
    });
}

static void setState(NSString *state) {
    if ([sg_marker[@"state"] isEqualToString:state]) return;
    sg_marker[@"state"] = state;
    save();
}

static double residentMB(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return info.phys_footprint / 1048576.0;
}

static NSUncaughtExceptionHandler *sg_previousHandler;

static void onException(NSException *exception) {
    // The process ends right after: written now, on this thread, not queued.
    NSMutableDictionary *marker = [sg_marker mutableCopy] ?: [NSMutableDictionary dictionary];
    NSArray *symbols = [exception.callStackSymbols subarrayWithRange:NSMakeRange(0, MIN(exception.callStackSymbols.count, (NSUInteger)30))];
    marker[@"exception"] = [NSString stringWithFormat:@"%@: %@\n%@", exception.name, exception.reason ?: @"",
                            [symbols componentsJoinedByString:@"\n"]];
    [marker writeToURL:markerFile() error:nil];
    if (sg_previousHandler && sg_previousHandler != onException) sg_previousHandler(exception);
}

static void installExceptionHandler(void) {
    NSUncaughtExceptionHandler *current = NSGetUncaughtExceptionHandler();
    if (current == onException) return;
    sg_previousHandler = current;
    NSSetUncaughtExceptionHandler(onException);
}

static void keepLastSession(NSDictionary *previous) {
    NSString *reason = SGBlackBoxJudge(previous);
    if (!reason) {
        if (previous) SGLog(@"blackbox: the last session ended normally (%@)", previous[@"state"] ?: @"?");
        return;
    }
    NSString *since = [previous[@"started"] isKindOfClass:NSString.class] ? previous[@"started"] : nil;
    NSString *tail = SGBlackBoxTail(SGLogContents(), since, kKeptLines);
    NSString *report = [NSString stringWithFormat:@"%@\nSession started %@.\n\n%@\n", reason, since ?: @"?", tail];
    [report writeToURL:reportFile() atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [NSFileManager.defaultManager removeItemAtURL:offeredFile() error:nil];
    SGLog(@"blackbox: %@; kept %lu lines of its log", [reason componentsSeparatedByString:@"\n"].firstObject,
          (unsigned long)[tail componentsSeparatedByString:@"\n"].count);
}

void SGBlackBoxStart(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_queue = dispatch_queue_create("spotifyglass.diagnostics.blackbox", DISPATCH_QUEUE_SERIAL);
        NSDictionary *previous = [NSDictionary dictionaryWithContentsOfURL:markerFile()];
        // The log is written on its own queue; what the last session wrote is all there by now.
        keepLastSession(previous);
        sg_marker = [@{@"state": kStateLaunching, @"started": SGBlackBoxStamp(NSDate.date), @"version": @(SG_VERSION),
                       @"memoryWarnings": @0} mutableCopy];
        save();
        installExceptionHandler();

        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
                        usingBlock:^(NSNotification *note) { setState(kStateFront); }];
        [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue
                        usingBlock:^(NSNotification *note) {
            sg_marker[@"touched"] = SGBlackBoxStamp(NSDate.date);
            setState(kStateBack);
        }];
        [center addObserverForName:UIApplicationWillTerminateNotification object:nil queue:NSOperationQueue.mainQueue
                        usingBlock:^(NSNotification *note) {
            sg_marker[@"state"] = kStateEnded;
            [sg_marker writeToURL:markerFile() error:nil];
        }];
        [center addObserverForName:UIApplicationDidReceiveMemoryWarningNotification object:nil queue:NSOperationQueue.mainQueue
                        usingBlock:^(NSNotification *note) {
            NSInteger warnings = [sg_marker[@"memoryWarnings"] integerValue] + 1;
            sg_marker[@"memoryWarnings"] = @(warnings);
            sg_marker[@"touched"] = SGBlackBoxStamp(NSDate.date);
            save();
            SGLog(@"blackbox: memory warning %ld, %.0f MB in use", (long)warnings, residentMB());
        }];
        // Spotify sets its own crash reporter while launching; set again after it, passing exceptions on to it.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            installExceptionHandler();
        });
    });
}

NSString *SGBlackBoxLastReport(void) {
    return [NSString stringWithContentsOfURL:reportFile() encoding:NSUTF8StringEncoding error:nil];
}

NSDate *SGBlackBoxLastDate(void) {
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:reportFile().path error:nil];
    return attributes.fileModificationDate;
}

BOOL SGBlackBoxShouldOffer(void) {
    return SGFlag(SGKeyBlackBoxOffer, YES) && [NSFileManager.defaultManager fileExistsAtPath:reportFile().path] &&
           ![NSFileManager.defaultManager fileExistsAtPath:offeredFile().path];
}

void SGBlackBoxMarkOffered(void) {
    [NSData.data writeToURL:offeredFile() atomically:YES];
}

void SGBlackBoxForget(void) {
    [NSFileManager.defaultManager removeItemAtURL:reportFile() error:nil];
    [NSFileManager.defaultManager removeItemAtURL:offeredFile() error:nil];
}
