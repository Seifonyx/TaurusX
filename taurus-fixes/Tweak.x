// TaurusFixes: fixes for Taurus 0.60.x (Redesigned UI) on Spotify 9.1.90, kept apart from Taurus itself.
//
// Spotify 9.1.90 renamed the profile photo's class from AdaptiveFaceContainer; the photo is now the side
// drawer button, id Components.UI.SideDrawerButton. Taurus's Home header was updated for this (it says so
// in its own comments), but two pages still look for the old class and so never find the photo:
//
//  1. Your Library: the large title is drawn on top of the photo at the leading edge.
//     Fix: the title starts after the photo, the layout Taurus's Home page uses.
//  2. Search: every part of the toolbar row that is not "the photo" is hidden, so the photo is hidden too
//     and the title runs the full width. Fix: the photo is shown again (unless "Show profile photo" is off
//     in Mod Settings) and the title stops before it.
//  3. Battery: Taurus's mini player progress timer runs ten times a second forever, background included.
//     Fix: it is paused while Spotify is in the background and resumed when it comes back.
//  4. Lock screen lyrics: Taurus is given the song's real cover to draw its Lyrics Style from, not Spotify's
//     placeholder (the grey icon, or the brown-purple wash as Duotone), and when a line is late the last finished
//     line is shown instead of the album cover flashing in. What it does goes to Documents/TaurusFixes.log.
//
// Nothing of Taurus is copied or changed; this only adjusts views on screen after Taurus has laid them out.

%config(generator=internal)

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <os/log.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <ImageIO/ImageIO.h>
#import <MediaPlayer/MediaPlayer.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static const CGFloat kGap = 8;
static const NSInteger kMaxMisses = 30;
static NSString *const kAvatarID = @"Components.UI.SideDrawerButton";
static NSString *const kProfilePhotoPref = @"spotifyglass.redesign.navbar.profilePhoto";
static char kAvatarKey, kMissesKey, kSearchRowKey, kSearchPartKey;

@interface TFWeakBox : NSObject
@property (nonatomic, weak) UIView *view;
@end
@implementation TFWeakBox
@end

static UIView *weakGet(id owner, const void *key) {
    return ((TFWeakBox *)objc_getAssociatedObject(owner, key)).view;
}

static void weakSet(id owner, const void *key, UIView *view) {
    TFWeakBox *box = objc_getAssociatedObject(owner, key);
    if (!box) {
        box = [TFWeakBox new];
        objc_setAssociatedObject(owner, key, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    box.view = view;
}

#pragma mark - finding views

static UIView *findWhere(UIView *view, BOOL (^match)(UIView *)) {
    if (match(view)) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = findWhere(sub, match);
        if (found) return found;
    }
    return nil;
}

// Skips list views: their cells are hundreds of views and never hold the header.
static UIView *findOutsideLists(UIView *view, NSString *identifier) {
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UICollectionView.class] || [sub isKindOfClass:UITableView.class]) continue;
        if ([sub.accessibilityIdentifier isEqualToString:identifier]) return sub;
        UIView *found = findOutsideLists(sub, identifier);
        if (found) return found;
    }
    return nil;
}

static UIView *avatarIn(UIView *root) {
    UIView *avatar = findWhere(root, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:kAvatarID]; });
    if (avatar) return avatar;
    return findWhere(root, ^BOOL(UIView *v) {
        NSString *name = NSStringFromClass(v.class);
        return [name containsString:@"AdaptiveFaceContainer"] || [name containsString:@"SideDrawerButton"];
    });
}

// Taurus's titles: a plain UILabel it adds straight onto the header, marked as a heading, in a large font.
static UILabel *taurusTitleIn(UIView *host) {
    for (UIView *sub in host.subviews) {
        if (![sub isKindOfClass:UILabel.class]) continue;
        UILabel *label = (UILabel *)sub;
        if ((label.accessibilityTraits & UIAccessibilityTraitHeader) && label.font.pointSize >= 24) return label;
    }
    return nil;
}

static BOOL wantsProfilePhoto(void) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:kProfilePhotoPref];
    return value ? [value boolValue] : YES;
}

#pragma mark - keeping a title clear of the photo

static BOOL showing(UIView *view) {
    return view && view.window && !view.hidden && view.alpha > 0.01;
}

static CGRect clearOfAvatar(UILabel *label, CGRect frame) {
    UIView *avatar = weakGet(label, &kAvatarKey);
    UIView *host = label.superview;
    if (!host || !showing(avatar) || ![avatar isDescendantOfView:host]) return frame;

    CGRect a = [avatar convertRect:avatar.bounds toView:host];
    if (a.size.width < 1) return frame;
    BOOL sameRow = CGRectGetMinY(a) < CGRectGetMaxY(frame) && CGRectGetMaxY(a) > CGRectGetMinY(frame);
    if (!sameRow) return frame;

    if (CGRectGetMidX(a) < host.bounds.size.width / 2) {
        // Photo on the leading side: the title starts after it.
        CGFloat minX = CGRectGetMaxX(a) + kGap;
        if (frame.origin.x < minX - 0.5) {
            CGFloat right = CGRectGetMaxX(frame);
            frame.origin.x = minX;
            frame.size.width = MAX(0, right - minX);
        }
    } else {
        // Photo on the trailing side: the title stops before it.
        CGFloat maxX = CGRectGetMinX(a) - kGap;
        if (CGRectGetMaxX(frame) > maxX + 0.5) frame.size.width = MAX(0, maxX - frame.origin.x);
    }
    return frame;
}

// A UILabel subclass with no ivars of its own, so Taurus's label can be switched to it in place.
static Class fixedLabelClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cls = objc_allocateClassPair(UILabel.class, "TFTitleLabel", 0);
        IMP setFrame = imp_implementationWithBlock(^(UILabel *self, CGRect frame) {
            struct objc_super sup = { self, UILabel.class };
            ((void (*)(struct objc_super *, SEL, CGRect))objc_msgSendSuper)(&sup, @selector(setFrame:), clearOfAvatar(self, frame));
        });
        Method m = class_getInstanceMethod(UILabel.class, @selector(setFrame:));
        class_addMethod(cls, @selector(setFrame:), setFrame, method_getTypeEncoding(m));
        objc_registerClassPair(cls);
    });
    return cls;
}

// Ties a Taurus title to the photo; from then on its own setFrame: keeps it clear on every layout.
static BOOL attachTitle(UILabel *title, UIView *avatar) {
    Class current = object_getClass(title);
    if (current != UILabel.class && current != fixedLabelClass()) return NO;   // KVO or another tweak: leave it
    weakSet(title, &kAvatarKey, avatar);
    if (current == UILabel.class) object_setClass(title, fixedLabelClass());
    title.frame = title.frame;   // run the current frame through the fix once
    return YES;
}

static BOOL titleAttached(UILabel *title, UIView *host) {
    if (object_getClass(title) != fixedLabelClass()) return NO;
    UIView *avatar = weakGet(title, &kAvatarKey);
    return avatar && [avatar isDescendantOfView:host];
}

#pragma mark - 1. Your Library

static UIView *libraryHeaderIn(UIView *page) {
    for (UIView *sub in page.subviews) {
        if ([NSStringFromClass(sub.class) containsString:@"YourLibraryHeaderView"]) return sub;
    }
    return nil;
}

// Answers whether the page is settled (fixed, or nothing to fix), so the caller knows if another look is due.
static BOOL fixLibrary(UIView *page) {
    UIView *header = libraryHeaderIn(page);
    if (!header) return NO;
    UILabel *title = taurusTitleIn(header);
    if (!title) return NO;
    if (titleAttached(title, header)) return YES;   // the fast path: no tree walk once set up
    UIView *avatar = avatarIn(header);
    if (!avatar) return NO;
    attachTitle(title, avatar);
    return YES;
}

%group LibraryPage

%hook _TtC28YourLibrary_YourLibraryXImpl15YourLibraryView
- (void)layoutSubviews {
    %orig;
    UIView *page = (UIView *)self;
    // A page whose header never shows the photo (a future Spotify, say) stops being searched after a while.
    NSInteger misses = [objc_getAssociatedObject(page, &kMissesKey) integerValue];
    if (misses >= kMaxMisses) return;
    if (fixLibrary(page)) return;
    objc_setAssociatedObject(page, &kMissesKey, @(misses + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Taurus may add its title after this hook on the first pass; look once more when the pass is over.
    __weak UIView *weakPage = page;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *p = weakPage;
        if (p) fixLibrary(p);
    });
}
%end

%end   // LibraryPage

#pragma mark - 2. Search

static UIView *partHolding(UIStackView *row, UIView *view) {
    for (UIView *part in row.arrangedSubviews) {
        if ([view isDescendantOfView:part]) return part;
    }
    return nil;
}

static BOOL fixSearch(UIViewController *controller) {
    UIView *view = controller.viewIfLoaded;
    if (!view) return NO;

    UIStackView *row = (UIStackView *)weakGet(controller, &kSearchRowKey);
    UIView *part = weakGet(controller, &kSearchPartKey);
    if (!row || ![row isDescendantOfView:view] || !part || ![part isDescendantOfView:row]) {
        UIView *found = findOutsideLists(view, @"SearchToolBar.Header");
        if (![found isKindOfClass:UIStackView.class]) return NO;
        row = (UIStackView *)found;
        UIView *avatar = avatarIn(row);
        if (!avatar) return NO;
        // Taurus still recognises the old class; then it handles the photo itself.
        if ([NSStringFromClass(avatar.class) containsString:@"AdaptiveFaceContainer"]) return YES;
        part = partHolding(row, avatar);
        if (!part) return NO;
        weakSet(controller, &kSearchRowKey, row);
        weakSet(controller, &kSearchPartKey, part);
    }

    if (!wantsProfilePhoto()) return YES;   // the photo is meant to be hidden: leave Taurus's choice
    if (part.alpha < 1) part.alpha = 1;
    if (!part.userInteractionEnabled) part.userInteractionEnabled = YES;
    if (part.accessibilityElementsHidden) part.accessibilityElementsHidden = NO;

    UILabel *title = taurusTitleIn(row);
    if (title && !titleAttached(title, row)) attachTitle(title, part);
    return YES;
}

%group SearchPage

%hook _TtC21Browse_BrowsePageImpl24BrowsePageViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *controller = (UIViewController *)self;
    NSInteger misses = [objc_getAssociatedObject(controller, &kMissesKey) integerValue];
    if (misses >= kMaxMisses) return;
    if (!fixSearch(controller)) {
        objc_setAssociatedObject(controller, &kMissesKey, @(misses + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // Taurus hides the row's parts on each of its passes; if its pass runs after this hook, show the photo
    // again once the pass is over.
    __weak UIViewController *weakController = controller;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *c = weakController;
        if (c) fixSearch(c);
    });
}
%end

%end   // SearchPage

#pragma mark - 3. The mini player's progress timer in the background

// Taurus draws its own progress line on the mini player and refreshes it with a 0.1 s repeating timer
// (NowPlayingBar.x) that is never stopped: while Spotify plays in the background, or sits paused, it
// still wakes the app ten times a second to update a line nobody can see. This pauses that one timer
// while the app is in the background and starts it again, at once, when the app comes back.

static NSTimer *tf_progressTimer;

static BOOL calledFromTaurus(void *returnAddress) {
    Dl_info info;
    if (!returnAddress || !dladdr(returnAddress, &info) || !info.dli_fname) return NO;
    // TaurusX runs as spotifyglass.dylib inside the app, or as TaurusX.dylib from the Tweaks folder.
    return strstr(info.dli_fname, "spotifyglass") != NULL || strstr(info.dli_fname, "TaurusX") != NULL;
}

%group Battery

%hook NSTimer
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *))block {
    NSTimer *timer = %orig;
    if (!tf_progressTimer && repeats && fabs(interval - 0.1) < 0.0001 && calledFromTaurus(__builtin_return_address(0))) {
        tf_progressTimer = timer;
    }
    return timer;
}
%end

%end   // Battery

#pragma mark - 4. Lock screen lyrics: hold the last line instead of flashing the cover

// Taurus hands the lock screen a new animated artwork for every lyric line, and makes its picture and its short video
// only when asked. With the phone locked iOS slows that down to 8-45 s a line, so the lock screen often has nothing
// for the new line yet and drops back to the album cover until it does. This answers such a wait with the last line
// Taurus did finish for the same track: the lyrics then lag a line at worst, instead of flashing to the cover.
// Only Taurus's lyric artworks are touched (IDs "<22-character track id>-<line>..."); Canvas and covers pass through.

// Declared here only for SDKs older than iOS 26, which have no such class.
#if __IPHONE_OS_VERSION_MAX_ALLOWED < 260000
@interface MPMediaItemAnimatedArtwork : NSObject
@end
#endif

// Debug log: what the lock screen lyrics did and why, appended to Documents/TaurusFixes.log (in Files, under
// LiveContainer). Kept under 2 MB; the older half moves to TaurusFixes.old.log.
static void tfLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void tfLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *text = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    static dispatch_queue_t queue;
    static NSDateFormatter *clock;
    static NSURL *file, *old;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("taurusfixes.log", DISPATCH_QUEUE_SERIAL);
        clock = [NSDateFormatter new];
        clock.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        clock.dateFormat = @"MM-dd HH:mm:ss.SSS";
        NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory
                                                                inDomains:NSUserDomainMask].firstObject;
        file = [documents URLByAppendingPathComponent:@"TaurusFixes.log"];
        old = [documents URLByAppendingPathComponent:@"TaurusFixes.old.log"];
    });
    os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_DEFAULT, "[TaurusFixes] %{public}s", text.UTF8String);   // streams over USB
    NSDate *now = [NSDate date];
    dispatch_async(queue, ^{
        NSFileManager *files = NSFileManager.defaultManager;
        NSData *entry = [[NSString stringWithFormat:@"%@ %@\n", [clock stringFromDate:now], text]
                            dataUsingEncoding:NSUTF8StringEncoding];
        if ([[files attributesOfItemAtPath:file.path error:nil] fileSize] > 2 * 1024 * 1024) {
            [files removeItemAtURL:old error:nil];
            [files moveItemAtURL:file toURL:old error:nil];
        }
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:file.path];
        if (!handle) { [entry writeToURL:file atomically:NO]; return; }
        @try {
            [handle seekToEndOfFile];
            [handle writeData:entry];
        } @catch (__unused id e) {}
        [handle closeFile];
    });
}

static NSString *appStateName(void) {
    if (!NSThread.isMainThread) return @"?";
    UIApplication *app = UIApplication.sharedApplication;
    NSString *state = @[@"open", @"inactive", @"background"][MIN((NSUInteger)app.applicationState, 2u)];
    return app.protectedDataAvailable ? state : [state stringByAppendingString:@", locked"];
}

static const NSTimeInterval kPreviewWait = 0.25, kClipWait = 1.5;
static NSObject *tf_lyricsLock;
static NSString *tf_lastTrack;
static UIImage *tf_lastPreview;
static NSURL *tf_lastClip;

static NSString *lyricsTrackOf(NSString *artworkID) {
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pattern = [NSRegularExpression regularExpressionWithPattern:@"^([A-Za-z0-9]{22})-(-?[0-9]+)" options:0 error:nil];
    });
    if (![artworkID isKindOfClass:NSString.class]) return nil;
    NSTextCheckingResult *match = [pattern firstMatchInString:artworkID options:0 range:NSMakeRange(0, artworkID.length)];
    return match ? [artworkID substringWithRange:[match rangeAtIndex:1]] : nil;
}

static void rememberPreview(NSString *track, UIImage *image) {
    if (!image) return;
    @synchronized (tf_lyricsLock) {
        if (![tf_lastTrack isEqualToString:track]) { tf_lastTrack = track; tf_lastClip = nil; }
        tf_lastPreview = image;
    }
}

static void rememberClip(NSString *track, NSURL *file) {
    if (!file) return;
    @synchronized (tf_lyricsLock) {
        if (![tf_lastTrack isEqualToString:track]) { tf_lastTrack = track; tf_lastPreview = nil; }
        tf_lastClip = file;
    }
}

static UIImage *lastPreviewFor(NSString *track) {
    @synchronized (tf_lyricsLock) {
        return [tf_lastTrack isEqualToString:track] ? tf_lastPreview : nil;
    }
}

static NSURL *lastClipFor(NSString *track) {
    NSURL *file;
    @synchronized (tf_lyricsLock) {
        file = [tf_lastTrack isEqualToString:track] ? tf_lastClip : nil;
    }
    // Taurus empties its clip folder when the track changes; a file gone is no answer.
    return file && [NSFileManager.defaultManager fileExistsAtPath:file.path] ? file : nil;
}

// "<line>[r]-<look>" of a lyrics artwork ID, the part after the track.
static NSString *lineLabel(NSString *artworkID) {
    return artworkID.length > 23 ? [artworkID substringFromIndex:23] : artworkID;
}

typedef void (^TFPreviewHandler)(CGSize, void (^)(UIImage *));
typedef void (^TFClipHandler)(CGSize, void (^)(NSURL *));

// Calls `completion` once: with Taurus's own answer if it comes within `wait`, else with the stand-in if there is one
// (and Taurus's own answer, when it comes, is still remembered for the next line).
static TFPreviewHandler holdingPreview(NSString *artworkID, NSString *track, TFPreviewHandler original) {
    return ^(CGSize wanted, void (^completion)(UIImage *)) {
        CFAbsoluteTime asked = CFAbsoluteTimeGetCurrent();
        __block BOOL answered = NO;
        NSObject *once = [NSObject new];
        void (^answer)(UIImage *) = ^(UIImage *image) {
            @synchronized (once) {
                if (answered) return;
                answered = YES;
            }
            completion(image);
        };
        original(wanted, ^(UIImage *image) {
            rememberPreview(track, image);
            UIImage *given = image ?: lastPreviewFor(track);
            if (!image) tfLog(@"line %@ picture: none made after %.1fs, %@", lineLabel(artworkID),
                              CFAbsoluteTimeGetCurrent() - asked, given ? @"showing the last line's" : @"NOTHING to show");
            answer(given);
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPreviewWait * NSEC_PER_SEC)),
                       dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            UIImage *standIn = lastPreviewFor(track);
            if (standIn) answer(standIn);
        });
    };
}

// Taurus turns each line into a short H.264 video. iOS lets no app use the video encoder in the background, which
// a locked phone is: there every clip fails (AVFoundation error -11847, "interrupted"), at times only after a
// minute and more, and the lock screen is left with an old line, the backdrop or nothing. Drawing the line's
// picture still works there, so in the background the clip is made here from Taurus's own picture of the line:
// JPEG frames stored as they are in a QuickTime movie, which needs no encoder.
static volatile BOOL tf_inBackground;
static const int kStillSeconds = 4;

static NSURL *stillClipFolder(void) {
    static NSURL *folder;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        folder = [caches URLByAppendingPathComponent:@"TaurusFixes/Clips" isDirectory:YES];
        [NSFileManager.defaultManager removeItemAtURL:folder error:nil];
        [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    });
    return folder;
}

// Writes `image` held for kStillSeconds to `file`; nil when written, else what went wrong.
static NSString *writeStillClip(UIImage *image, NSURL *file) {
    CGImageRef picture = image.CGImage;
    if (!picture) return @"no picture";
    NSMutableData *jpeg = [NSMutableData data];
    CGImageDestinationRef destination = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)jpeg,
                                                                         CFSTR("public.jpeg"), 1, NULL);
    if (!destination) return @"no JPEG writer";
    CGImageDestinationAddImage(destination, picture,
                               (__bridge CFDictionaryRef)@{(__bridge id)kCGImageDestinationLossyCompressionQuality: @0.85});
    BOOL encoded = CGImageDestinationFinalize(destination);
    CFRelease(destination);
    if (!encoded) return @"JPEG failed";

    CMVideoFormatDescriptionRef format = NULL;
    if (CMVideoFormatDescriptionCreate(NULL, kCMVideoCodecType_JPEG, (int32_t)CGImageGetWidth(picture),
                                       (int32_t)CGImageGetHeight(picture), NULL, &format) != noErr) return @"no format";
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    NSError *error = nil;
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:file fileType:AVFileTypeQuickTimeMovie error:&error];
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:nil
                                                                 sourceFormatHint:format];
    input.expectsMediaDataInRealTime = NO;
    if (!writer || ![writer canAddInput:input]) { CFRelease(format); return error.localizedDescription ?: @"no writer"; }
    [writer addInput:input];
    if (![writer startWriting]) { CFRelease(format); return writer.error.localizedDescription ?: @"did not start"; }
    [writer startSessionAtSourceTime:kCMTimeZero];
    NSString *problem = nil;
    for (int i = 0; i < kStillSeconds && !problem; i++) {
        CMBlockBufferRef block = NULL;
        if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, jpeg.length, NULL, NULL, 0, jpeg.length,
                                               kCMBlockBufferAssureMemoryNowFlag, &block) != noErr) {
            problem = @"no block";
            break;
        }
        CMBlockBufferReplaceDataBytes(jpeg.bytes, block, 0, jpeg.length);
        CMSampleTimingInfo timing = {CMTimeMake(1, 1), CMTimeMake(i, 1), kCMTimeInvalid};
        size_t size = jpeg.length;
        CMSampleBufferRef sample = NULL;
        OSStatus made = CMSampleBufferCreateReady(NULL, block, format, 1, 1, &timing, 1, &size, &sample);
        CFRelease(block);
        if (made != noErr) { problem = @"no sample"; break; }
        for (int tries = 0; !input.readyForMoreMediaData && tries < 500; tries++) usleep(2000);
        if (![input appendSampleBuffer:sample]) problem = writer.error.localizedDescription ?: @"append failed";
        CFRelease(sample);
    }
    [input markAsFinished];
    [writer endSessionAtSourceTime:CMTimeMake(kStillSeconds, 1)];
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(finished); }];
    dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC));
    CFRelease(format);
    if (problem) return problem;
    return writer.status == AVAssetWriterStatusCompleted ? nil : (writer.error.localizedDescription ?: @"not completed");
}

static TFClipHandler holdingClip(NSString *artworkID, NSString *track, TFClipHandler original, TFPreviewHandler picture) {
    return ^(CGSize wanted, void (^completion)(NSURL *)) {
        CFAbsoluteTime asked = CFAbsoluteTimeGetCurrent();
        __block BOOL answered = NO;
        NSObject *once = [NSObject new];
        void (^answer)(NSURL *) = ^(NSURL *file) {
            @synchronized (once) {
                if (answered) return;
                answered = YES;
            }
            completion(file);
        };
        if (tf_inBackground && picture) {
            picture(wanted, ^(UIImage *image) {
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                    NSString *name = [[artworkID stringByReplacingOccurrencesOfString:@"/" withString:@"_"]
                                         stringByAppendingPathExtension:@"mov"];
                    NSURL *file = [stillClipFolder() URLByAppendingPathComponent:name];
                    CFAbsoluteTime started = CFAbsoluteTimeGetCurrent();
                    NSString *problem = image ? writeStillClip(image, file) : @"Taurus drew no picture";
                    static int told;
                    if (problem) tfLog(@"line %@ clip: still clip FAILED: %@", lineLabel(artworkID), problem);
                    else if (told++ < 6) tfLog(@"line %@ clip: still clip made in %.0f ms (locked, no encoder)",
                                               lineLabel(artworkID), (CFAbsoluteTimeGetCurrent() - started) * 1000);
                    if (!problem) rememberClip(track, file);
                    answer(problem ? lastClipFor(track) : file);
                });
            });
        } else {
            original(wanted, ^(NSURL *file) {
                rememberClip(track, file);
                NSURL *given = file ?: lastClipFor(track);
                if (!file) tfLog(@"line %@ clip: none made after %.1fs, %@", lineLabel(artworkID),
                                 CFAbsoluteTimeGetCurrent() - asked, given ? @"showing the last line's" : @"NOTHING to show");
                answer(given);
            });
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kClipWait * NSEC_PER_SEC)),
                       dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSURL *standIn = lastClipFor(track);
            if (standIn) answer(standIn);
        });
    };
}

// Taurus 0.60.6 draws each line in the chosen Lyrics Style (Full screen, Poster, Vinyl, Messages, Polaroid,
// Stickers or Duotone) from the song's cover. It reads the cover from the now playing artwork once per song, the
// first time the titles match. Right after a song change, and for long with the phone locked, that artwork is
// still Spotify's placeholder (a grey picture icon), so the whole song was drawn from it: the icon behind the
// words, or as Duotone a brown-purple wash. Here Taurus is not handed the placeholder: it gets the real cover,
// fetched straight away below, or nothing until the cover comes (it then asks again with the next line), 20 s at
// most.

typedef BOOL (*TFTitlesMatchFn)(id, id);
typedef id (*TFStateFn)(void);
static TFTitlesMatchFn tf_titlesMatch;
static TFStateFn tf_state;

static BOOL stateFunctionsFound(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tf_titlesMatch = (TFTitlesMatchFn)dlsym(RTLD_DEFAULT, "SGNowPlayingTitlesMatch");
        tf_state = (TFStateFn)dlsym(RTLD_DEFAULT, "SGPlayerState");
    });
    return tf_titlesMatch && tf_state;
}

static id playingTrack(void) {
    id track = nil;
    @try { track = [tf_state() valueForKey:@"track"]; } @catch (__unused id e) {}
    return track;
}

static NSString *uriOf(id track) {
    NSString *uri = nil;
    @try { uri = [[track valueForKey:@"URI"] description]; } @catch (__unused id e) {}
    return [uri isKindOfClass:NSString.class] ? uri : nil;
}

// The playing song's 22-character ID, as Taurus puts it in its lyric artwork IDs; nil for a local file.
static NSString *playingTrackID(void) {
    NSString *uri = uriOf(playingTrack());
    return [uri hasPrefix:@"spotify:track:"] && uri.length == 36 ? [uri substringFromIndex:14] : nil;
}

static const NSTimeInterval kCoverWait = 20;
static NSString *tf_coverTrack;          // main thread, like everything below
static CFAbsoluteTime tf_coverTrackSince;
static UIImage *tf_cover;                // the real cover found for tf_coverTrack
static NSString *tf_coverSource;
static NSString *tf_fetchedTrack;
static NSData *tf_lastSongPrint, *tf_songPrint;   // small grey thumbnails of the cover given, last song's and this one's

static double sinceChange(void) { return CFAbsoluteTimeGetCurrent() - tf_coverTrackSince; }

// Spotify's placeholder is a picture icon in two flat colours. Seen small, nearly all of it is two colours, where
// a real cover is not (a flat one is still taken once the wait is up).
static BOOL looksLikePlaceholder(UIImage *image) {
    CGImageRef source = image.CGImage;
    if (!source) return YES;
    enum { kSide = 24 };
    uint8_t pixels[kSide * kSide * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, kSide, kSide, 8, kSide * 4, space,
                                                 (CGBitmapInfo)kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!context) return NO;
    CGContextSetInterpolationQuality(context, kCGInterpolationNone);
    CGContextDrawImage(context, CGRectMake(0, 0, kSide, kSide), source);
    CGContextRelease(context);
    // The placeholder is a light grey icon (#B2B2B2) on a dark grey field (#1F1F1F): nearly every pixel grey,
    // most of them that dark grey (not black: a mostly black cover is a real one), and some light grey.
    int grey = 0, field = 0, light = 0;
    for (int i = 0; i < kSide * kSide; i++) {
        uint8_t *p = pixels + i * 4;
        int r = p[0] >> 4, g = p[1] >> 4, b = p[2] >> 4;
        if (MAX(r, MAX(g, b)) - MIN(r, MIN(g, b)) > 1) continue;
        grey++;
        int level = (r + g + b) / 3;
        if (level == 1 || level == 2) field++;
        else if (level >= 9) light++;
    }
    int all = kSide * kSide;
    return grey >= all * 0.97 && field >= all * 0.7 && light >= all * 0.03;
}

static UIImage *imageAt(id value) {
    if ([value isKindOfClass:UIImage.class]) return value;
    NSString *path = [value isKindOfClass:NSURL.class] && [value isFileURL] ? [value path]
                   : [value isKindOfClass:NSString.class] && [value hasPrefix:@"/"] ? value : nil;
    if (!path && [value isKindOfClass:NSString.class] && [value hasPrefix:@"file://"]) path = [NSURL URLWithString:value].path;
    return path && [NSFileManager.defaultManager isReadableFileAtPath:path] ? [UIImage imageWithContentsOfFile:path] : nil;
}

// The cover fetched once per song straight from the track's metadata: a cover set in Edit info first, then the
// song's own from Spotify's image server (the address Spotify itself loads), or a local file's from the phone.
static void fetchCover(NSString *track) {
    if ([tf_fetchedTrack isEqualToString:track]) return;
    id playing = playingTrack();
    NSString *uri = uriOf(playing);
    if (![uri hasSuffix:track]) return;   // not on this song (yet); asked again with the next look
    NSDictionary *metadata = nil;
    @try { metadata = [playing valueForKey:@"metadata"]; } @catch (__unused id e) {}
    if (![metadata isKindOfClass:NSDictionary.class]) {
        static NSString *said;
        if (![said isEqualToString:track]) { said = track; tfLog(@"cover fetch: the song has no metadata yet"); }
        return;
    }
    tf_fetchedTrack = track;

    void (^use)(UIImage *, NSString *) = ^(UIImage *image, NSString *source) {
        if (!image) return;
        if (![track isEqualToString:tf_coverTrack]) { tfLog(@"cover from %@ came after the song changed, unused", source); return; }
        if (tf_cover) return;
        tfLog(@"cover from %@ at +%.1fs, %.0fx%.0f", source, sinceChange(), image.size.width, image.size.height);
        tf_cover = image;
        tf_coverSource = source;
    };
    typedef NSDictionary *(*EditFn)(NSString *, NSString *);
    typedef NSString *(*CoverPathFn)(NSDictionary *);
    EditFn edit = (EditFn)dlsym(RTLD_DEFAULT, "SGTrackEditFor");
    CoverPathFn coverPath = (CoverPathFn)dlsym(RTLD_DEFAULT, "SGTrackArtworkCoverPath");
    NSString *custom = edit && coverPath ? coverPath(edit(uri, metadata[@"album_uri"])) : nil;
    UIImage *own = imageAt(custom);
    if (own) { use(own, @"Edit info"); return; }

    NSURL *url = nil;
    NSMutableArray *seen = [NSMutableArray new];
    for (NSString *field in @[@"image_xlarge_url", @"image_large_url", @"image_url", @"image_small_url"]) {
        id value = metadata[field];
        if (value) [seen addObject:[NSString stringWithFormat:@"%@=%@", field, value]];
        if ((own = imageAt(value))) { use(own, [@"local file " stringByAppendingString:field]); return; }
        if (![value isKindOfClass:NSString.class]) continue;
        if ([value hasPrefix:@"https://"]) url = [NSURL URLWithString:value];
        else if ([value hasPrefix:@"spotify:image:"])
            url = [NSURL URLWithString:[@"https://i.scdn.co/image/" stringByAppendingString:[value substringFromIndex:14]]];
        if (url) break;
    }
    if (!url) {
        NSArray *keys = [metadata.allKeys sortedArrayUsingSelector:@selector(compare:)];
        tfLog(@"cover fetch: no cover address. image fields: %@; metadata keys: %@",
              seen.count ? [seen componentsJoinedByString:@", "] : @"none", [keys componentsJoinedByString:@" "]);
        return;
    }
    CFAbsoluteTime started = CFAbsoluteTimeGetCurrent();
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        double took = CFAbsoluteTimeGetCurrent() - started;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!image) {
                tfLog(@"cover download FAILED after %.1fs: HTTP %ld, %lu bytes, %@", took, (long)status,
                      (unsigned long)data.length, error.localizedDescription ?: @"not an image");
                // Tried again 2 s on, if the song is still waiting for a cover.
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                    if ([tf_fetchedTrack isEqualToString:track] && !tf_cover) tf_fetchedTrack = nil;
                });
                return;
            }
            use(image, [NSString stringWithFormat:@"download (%.1fs)", took]);
        });
    }] resume];
}

// Debug: a copy of each cover in Documents/TaurusFixes-covers, to see what Taurus was given.
static void saveCopy(UIImage *image, NSString *name) {
    if (!image) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory
                                                                inDomains:NSUserDomainMask].firstObject;
        NSURL *folder = [documents URLByAppendingPathComponent:@"TaurusFixes-covers" isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
        [UIImageJPEGRepresentation(image, 0.8) writeToURL:[folder URLByAppendingPathComponent:
                                                              [name stringByAppendingPathExtension:@"jpg"]] atomically:YES];
    });
}

static void noteTrack(NSString *track) {
    if ([track isEqualToString:tf_coverTrack]) return;
    tf_coverTrack = track;
    tf_coverTrackSince = CFAbsoluteTimeGetCurrent();
    if (tf_songPrint) tf_lastSongPrint = tf_songPrint;
    tf_songPrint = nil;
    tf_cover = nil;
    tf_coverSource = nil;
    id playing = playingTrack();
    NSString *title = [playing respondsToSelector:@selector(trackTitle)]
        ? ((NSString *(*)(id, SEL))objc_msgSend)(playing, @selector(trackTitle)) : nil;
    tfLog(@"=== song %@ \"%@\", app %@", track, title, appStateName());
    fetchCover(track);
}

// Spotify's now playing picture is not trusted for the first seconds after a change: it can still be the last
// song's (the title is updated first) or the placeholder. The cover fetched for the playing song is used; only
// if that has not come in 4 s is Spotify's taken, and its placeholder only after 20 s.
static const NSTimeInterval kOwnCoverWait = 4;

static NSData *printOf(UIImage *image) {
    CGImageRef source = image.CGImage;
    if (!source) return nil;
    uint8_t pixels[64];
    CGColorSpaceRef grey = CGColorSpaceCreateDeviceGray();
    CGContextRef context = CGBitmapContextCreate(pixels, 8, 8, 8, 8, grey, (CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(grey);
    if (!context) return nil;
    CGContextDrawImage(context, CGRectMake(0, 0, 8, 8), source);
    CGContextRelease(context);
    return [NSData dataWithBytes:pixels length:64];
}

static BOOL samePicture(NSData *a, NSData *b) {
    if (a.length != 64 || b.length != 64) return NO;
    const uint8_t *x = a.bytes, *y = b.bytes;
    int off = 0;
    for (int i = 0; i < 64; i++) off += abs((int)x[i] - (int)y[i]);
    return off < 64 * 6;
}

%group LockLyrics

%hook MPMediaItemArtwork
- (UIImage *)imageWithSize:(CGSize)size {
    UIImage *image = %orig;
    void *caller = __builtin_return_address(0);
    if (!NSThread.isMainThread || !calledFromTaurus(caller) || !stateFunctionsFound()) return image;
    if (self != MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo[MPMediaItemPropertyArtwork]) return image;
    NSString *track = playingTrackID();
    if (!track) return image;
    noteTrack(track);
    fetchCover(track);
    UIImage *given = tf_cover;
    NSString *how = tf_coverSource;
    double since = sinceChange();
    BOOL real = image && !looksLikePlaceholder(image);
    NSData *print = real ? printOf(image) : nil;
    if (!given && real && !samePicture(print, tf_lastSongPrint)) { given = image; how = @"Spotify's picture (new, not the last song's)"; }
    if (!given && since >= kOwnCoverWait && image && !looksLikePlaceholder(image)) { given = image; how = @"Spotify (no fetched cover by 4 s)"; }
    if (!given && since >= kCoverWait) { given = image; how = image ? @"Spotify's placeholder (wait up)" : nil; }
    static NSString *saidTrack, *saidHow;
    if (![saidTrack isEqualToString:track] || ![saidHow isEqualToString:how ?: @"-"]) {
        saidTrack = track;
        saidHow = how ?: @"-";
        tfLog(@"Taurus asked for the cover at +%.1fs: %@%@", since,
              how ? [@"gave " stringByAppendingString:how] : @"held back (no cover yet)",
              image ? (looksLikePlaceholder(image) ? @"; Spotify's is a placeholder" : @"; Spotify has a picture") : @"; Spotify has none");
        saveCopy(image, [track stringByAppendingFormat:@"-spotify-%.0fs", since]);
        if (given && given != image) saveCopy(given, [track stringByAppendingString:@"-given"]);
    }
    if (given) tf_songPrint = given == image ? print : printOf(given);
    return given;
}
%end

// While the phone is locked iOS refuses Taurus's video encoder, and Taurus then waits on its writer, at times for a
// minute and more, with its lock screen lyrics stalled behind it. Told at once that the writer cannot start, Taurus
// drops that clip straight away (it checks), and the still clip above stands in.
%hook AVAssetWriter
- (BOOL)startWriting {
    if (tf_inBackground && calledFromTaurus(__builtin_return_address(0))) {
        static int told;
        if (told++ < 3) tfLog(@"Taurus's video writer not started: the phone is locked, iOS refuses the encoder");
        return NO;
    }
    return %orig;
}
%end

%hook MPMediaItemAnimatedArtwork
- (id)initWithArtworkID:(NSString *)artworkID
    previewImageRequestHandler:(TFPreviewHandler)preview
    videoAssetFileURLRequestHandler:(TFClipHandler)video {
    NSString *track = lyricsTrackOf(artworkID);
    if (!track || !preview || !video) return %orig;
    static NSString *said;
    if (![said isEqualToString:track]) {
        said = track;
        tfLog(@"lines for %@ start with %@", track, lineLabel(artworkID));
    }
    return %orig(artworkID, holdingPreview(artworkID, track, preview), holdingClip(artworkID, track, video, preview));
}
%end

%end   // LockLyrics

#pragma mark - 5. The lock screen star: a plain lyrics <-> art switch

// Taurus turns the lock screen's star (the like command) into "cycle the artwork views": every view in its list, in
// turn. This replaces the handler Taurus adds with a two-way switch: on the lyrics, a tap goes to the first other
// enabled view (the art); anywhere else, it goes to the lyrics. A second tap within half a second is dropped, as the
// lock screen sometimes delivers one twice. Taurus's own exported functions do the switching itself.

typedef NSArray<NSString *> *(*TFViewsFn)(void);
typedef NSString *(*TFCurrentFn)(void);
typedef void (*TFSelectFn)(NSString *);
static TFViewsFn tf_availableViews;
static TFCurrentFn tf_currentView;
static TFSelectFn tf_selectView;

static BOOL starFunctionsFound(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tf_availableViews = (TFViewsFn)dlsym(RTLD_DEFAULT, "SGLockScreenAvailableStarViews");
        tf_currentView = (TFCurrentFn)dlsym(RTLD_DEFAULT, "SGLockScreenCurrentStarView");
        tf_selectView = (TFSelectFn)dlsym(RTLD_DEFAULT, "SGLockScreenStarSelectView");
    });
    return tf_availableViews && tf_currentView && tf_selectView;
}

static void toggleStar(void) {
    static CFAbsoluteTime lastTap;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - lastTap < 0.5) return;
    lastTap = now;
    NSArray<NSString *> *views = tf_availableViews();
    if (!views.count) return;
    NSString *art = nil;
    for (NSString *view in views) {
        if (![view isEqualToString:@"lyrics"]) { art = view; break; }
    }
    BOOL onLyrics = [tf_currentView() isEqualToString:@"lyrics"];
    NSString *next = onLyrics || ![views containsObject:@"lyrics"] ? (art ?: @"default") : @"lyrics";
    tf_selectView(next);
    // Fill the star at once for the view just chosen, without waiting for Taurus's next pass.
    MPRemoteCommandCenter.sharedCommandCenter.likeCommand.active = [next isEqualToString:@"lyrics"];
}

// Whether Taurus's star handler is installed: then the star means "lyrics on", not "song liked".
static BOOL tf_starInUse;

%group StarToggle

// Spotify sets the like command's filled state on every track change (whether that song is liked), and Taurus only
// sets it again when its own state changes, so after a song change the star could show empty with the lyrics up.
// While Taurus's star is in use, filled always means the lyrics view is the one chosen.
%hook MPFeedbackCommand
- (void)setActive:(BOOL)active {
    if (tf_starInUse && self == MPRemoteCommandCenter.sharedCommandCenter.likeCommand && starFunctionsFound()) {
        active = [tf_currentView() isEqualToString:@"lyrics"];
    }
    %orig(active);
}
%end

%hook MPRemoteCommand
- (id)addTargetWithHandler:(MPRemoteCommandHandlerStatus (^)(MPRemoteCommandEvent *))handler {
    BOOL taurusStar = calledFromTaurus(__builtin_return_address(0))
        && self == MPRemoteCommandCenter.sharedCommandCenter.likeCommand && starFunctionsFound();
    if (!taurusStar) return %orig;
    tf_starInUse = YES;
    return %orig(^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        dispatch_async(dispatch_get_main_queue(), ^{ toggleStar(); });
        return MPRemoteCommandHandlerStatusSuccess;
    });
}

// Taurus taking its handler off (star switching turned off) gives the star back to Spotify's own liked state.
- (void)removeTarget:(id)target {
    if (target && calledFromTaurus(__builtin_return_address(0))
        && self == MPRemoteCommandCenter.sharedCommandCenter.likeCommand) {
        tf_starInUse = NO;
    }
    %orig;
}
%end

%end   // StarToggle

#pragma mark - 6. Cover and full-screen animation for a song, from Edit info

// Taurus 0.60.6 stores and shows a custom cover and a custom full-screen animation (video or GIF) per song, through its
// own SGTrackSaveEdit, SGTrackPrepareMotion and SGLocalFileSaveEdit, but its Edit info sheet has no control for
// either. This adds a "Cover & animation" button under the sheet's fields with both: from Photos, from Files, or
// remove. It saves at once through Taurus's own functions, for the song playing (the one the sheet is for), keeping
// the names already stored. Spotify songs and your own files both work; a local file's own cover goes through the
// local-file store, as Taurus's newer editor does.

typedef BOOL (*TFLocalSaveFn)(NSString *, NSDictionary *, UIImage *, BOOL, NSError **);
typedef NSDictionary *(*TFLocalEditFn)(NSString *);
typedef BOOL (*TFIsLocalFn)(NSString *);
typedef id (*TFPlayerStateFn)(void);
typedef NSDictionary *(*TFTrackEditFn)(NSString *, NSString *);
typedef NSURL *(*TFPrepareMotionFn)(NSURL *, BOOL *, NSError **);
typedef BOOL (*TFTrackSaveFn)(NSString *, NSString *, NSDictionary *, UIImage *, BOOL, BOOL, NSURL *, BOOL, BOOL, NSError **);
static TFLocalSaveFn tf_localSave;
static TFLocalEditFn tf_localEdit;
static TFIsLocalFn tf_isLocal;
static TFPlayerStateFn tf_playerState;
static TFTrackEditFn tf_trackEdit;
static TFPrepareMotionFn tf_prepareMotion;
static TFTrackSaveFn tf_trackSave;
static char kCoverAddedKey, kCoverPickerKey;

static BOOL artworkFunctionsFound(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tf_localSave = (TFLocalSaveFn)dlsym(RTLD_DEFAULT, "SGLocalFileSaveEdit");
        tf_localEdit = (TFLocalEditFn)dlsym(RTLD_DEFAULT, "SGLocalFileEditFor");
        tf_isLocal = (TFIsLocalFn)dlsym(RTLD_DEFAULT, "SGLocalFileIs");
        tf_playerState = (TFPlayerStateFn)dlsym(RTLD_DEFAULT, "SGPlayerState");
        tf_trackEdit = (TFTrackEditFn)dlsym(RTLD_DEFAULT, "SGTrackEditFor");
        tf_prepareMotion = (TFPrepareMotionFn)dlsym(RTLD_DEFAULT, "SGTrackPrepareMotion");
        tf_trackSave = (TFTrackSaveFn)dlsym(RTLD_DEFAULT, "SGTrackSaveEdit");
    });
    return tf_localSave && tf_localEdit && tf_isLocal && tf_playerState && tf_trackEdit && tf_prepareMotion && tf_trackSave;
}

static NSString *stringAt(id object, NSString *path) {
    id value = nil;
    @try { value = [object valueForKeyPath:path]; } @catch (NSException *e) { return nil; }
    if ([value isKindOfClass:NSURL.class]) return ((NSURL *)value).absoluteString;
    return [value isKindOfClass:NSString.class] ? value : nil;
}

@interface TFArtworkPicker : NSObject <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *editor;
@property (nonatomic, copy) NSString *uri, *albumURI;
@property (nonatomic) BOOL pickingMotion;
@end

@implementation TFArtworkPicker

- (void)tell:(NSString *)title message:(NSString *)message thenClose:(BOOL)close {
    UIViewController *editor = self.editor;
    if (!editor) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        if (close) [editor.presentingViewController dismissViewControllerAnimated:YES completion:nil];
    }]];
    [editor presentViewController:alert animated:YES completion:nil];
}

// The names already stored for the song, handed back so a save of artwork leaves them as they are.
- (NSDictionary *)storedNames {
    NSDictionary *edit = tf_trackEdit(self.uri, self.albumURI) ?: @{};
    NSMutableDictionary *names = [NSMutableDictionary dictionary];
    for (NSString *field in @[@"title", @"artist", @"album"]) {
        if ([edit[field] isKindOfClass:NSString.class]) names[field] = edit[field];
    }
    return names;
}

- (BOOL)isLocal {
    return tf_isLocal(self.uri);
}

- (void)saveCover:(UIImage *)cover {
    NSError *error = nil;
    BOOL ok;
    if (self.isLocal) {
        NSDictionary *edit = tf_localEdit(self.uri) ?: @{};
        NSMutableDictionary *names = [NSMutableDictionary dictionary];
        for (NSString *field in @[@"title", @"artist", @"album"]) {
            if ([edit[field] isKindOfClass:NSString.class]) names[field] = edit[field];
        }
        ok = tf_localSave(self.uri, names, cover, cover != nil, &error);
    } else {
        ok = tf_trackSave(self.uri, self.albumURI, self.storedNames, cover, YES, NO, nil, NO, NO, &error);
    }
    if (ok) [self tell:cover ? @"Cover saved" : @"Cover removed"
               message:@"Close and reopen the player if the old picture still shows."
             thenClose:YES];
    else [self tell:@"Couldn't save the cover" message:error.localizedDescription ?: @"Unknown error" thenClose:NO];
}

// `file` nil removes the animation. A picked file goes through Taurus's own preparation first (a GIF becomes a video).
- (void)saveMotion:(NSURL *)file {
    NSError *error = nil;
    BOOL temporary = NO;
    NSURL *prepared = nil;
    if (file) {
        prepared = tf_prepareMotion(file, &temporary, &error);
        if (!prepared) {
            [self tell:@"Couldn't use that video" message:error.localizedDescription ?: @"Unknown error" thenClose:NO];
            return;
        }
    }
    BOOL ok = tf_trackSave(self.uri, self.albumURI, self.storedNames, nil, NO, NO, prepared, YES, NO, &error);
    if (temporary && prepared) [NSFileManager.defaultManager removeItemAtURL:prepared error:nil];
    if (ok) [self tell:file ? @"Animation saved" : @"Animation removed"
               message:@"It shows as the song's full-screen artwork in the player and the lock screen's Canvas view. Close and reopen the player if it is not there yet."
             thenClose:YES];
    else [self tell:@"Couldn't save the animation" message:error.localizedDescription ?: @"Unknown error" thenClose:NO];
}

- (void)fromPhotosMotion:(BOOL)motion {
    self.pickingMotion = motion;
    PHPickerConfiguration *config = [PHPickerConfiguration new];
    config.filter = motion ? PHPickerFilter.videosFilter : PHPickerFilter.imagesFilter;
    config.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = self;
    [self.editor presentViewController:picker animated:YES completion:nil];
}

- (void)fromFilesMotion:(BOOL)motion {
    self.pickingMotion = motion;
    NSArray<UTType *> *types = motion ? @[UTTypeMovie, UTTypeGIF] : @[UTTypeImage];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:YES];
    picker.delegate = self;
    [self.editor presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (!provider) return;
    if (!self.pickingMotion) {
        if (![provider canLoadObjectOfClass:UIImage.class]) return;
        [provider loadObjectOfClass:UIImage.class completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([(NSObject *)object isKindOfClass:UIImage.class]) [self saveCover:(UIImage *)object];
                else [self tell:@"Couldn't read that photo" message:error.localizedDescription ?: @"" thenClose:NO];
            });
        }];
        return;
    }
    if (![provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) {
        [self tell:@"Pick a video" message:@"That item has no video in it." thenClose:NO];
        return;
    }
    // The file handed over is gone once the handler returns, so it is copied out first.
    [provider loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *error) {
        NSURL *copy = nil;
        NSError *copyError = error;
        if (url) {
            NSString *extension = url.pathExtension.length ? url.pathExtension : @"mov";
            NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:extension];
            copy = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
            if (![NSFileManager.defaultManager copyItemAtURL:url toURL:copy error:&copyError]) copy = nil;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (copy) {
                [self saveMotion:copy];
                [NSFileManager.defaultManager removeItemAtURL:copy error:nil];
            } else {
                [self tell:@"Couldn't read that video" message:copyError.localizedDescription ?: @"" thenClose:NO];
            }
        });
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    if (self.pickingMotion) {
        [self saveMotion:url];
        return;
    }
    UIImage *image = [UIImage imageWithContentsOfFile:url.path];
    if (image) [self saveCover:image];
    else [self tell:@"Couldn't read that file" message:@"Pick a JPG, PNG or HEIC picture." thenClose:NO];
}

@end

static UIAction *menuAction(NSString *title, NSString *symbol, BOOL destructive, void (^run)(void)) {
    UIAction *action = [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:nil
                                         handler:^(UIAction *a) { run(); }];
    if (destructive) action.attributes = UIMenuElementAttributesDestructive;
    return action;
}

static void addCoverButton(UIViewController *editor) {
    if (objc_getAssociatedObject(editor, &kCoverAddedKey) || !artworkFunctionsFound()) return;
    id state = tf_playerState();
    NSString *uri = stringAt(state, @"track.URI");
    if (!uri.length) return;
    objc_setAssociatedObject(editor, &kCoverAddedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    TFArtworkPicker *picker = [TFArtworkPicker new];
    picker.editor = editor;
    picker.uri = uri;
    picker.albumURI = stringAt(state, @"track.metadata.album_uri");
    objc_setAssociatedObject(editor, &kCoverPickerKey, picker, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak TFArtworkPicker *weak = picker;

    NSDictionary *edit = tf_trackEdit(uri, picker.albumURI) ?: @{};
    NSMutableArray<UIMenuElement *> *cover = [NSMutableArray arrayWithArray:@[
        menuAction(@"Cover from Photos", @"photo.on.rectangle", NO, ^{ [weak fromPhotosMotion:NO]; }),
        menuAction(@"Cover from Files", @"folder", NO, ^{ [weak fromFilesMotion:NO]; }),
    ]];
    if (edit[@"cover"]) [cover addObject:menuAction(@"Remove cover", @"trash", YES, ^{ [weak saveCover:nil]; })];
    NSMutableArray<UIMenuElement *> *motion = [NSMutableArray arrayWithArray:@[
        menuAction(@"Animation from Photos", @"video", NO, ^{ [weak fromPhotosMotion:YES]; }),
        menuAction(@"Animation from Files (video or GIF)", @"film", NO, ^{ [weak fromFilesMotion:YES]; }),
    ]];
    if (edit[@"motion"]) [motion addObject:menuAction(@"Remove animation", @"trash", YES, ^{ [weak saveMotion:nil]; })];

    UIButtonConfiguration *look = [UIButtonConfiguration tintedButtonConfiguration];
    look.title = @"Cover & animation";
    look.image = [UIImage systemImageNamed:@"photo.stack"];
    look.imagePadding = 8;
    look.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    UIButton *button = [UIButton buttonWithConfiguration:look primaryAction:nil];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.menu = [UIMenu menuWithChildren:@[
        [UIMenu menuWithTitle:@"Full-screen animation" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:motion],
        [UIMenu menuWithTitle:@"Cover" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:cover],
    ]];
    button.showsMenuAsPrimaryAction = YES;

    UIView *host = editor.view;
    [host addSubview:button];
    [NSLayoutConstraint activateConstraints:@[
        [button.leadingAnchor constraintEqualToAnchor:host.safeAreaLayoutGuide.leadingAnchor constant:20],
        [button.trailingAnchor constraintEqualToAnchor:host.safeAreaLayoutGuide.trailingAnchor constant:-20],
        [button.bottomAnchor constraintEqualToAnchor:host.keyboardLayoutGuide.topAnchor constant:-16],
        [button.heightAnchor constraintEqualToConstant:50],
    ]];
}

static BOOL isEditInfoSheet(UIViewController *controller) {
    if ([controller isKindOfClass:UINavigationController.class]) return NO;
    return [controller.title isEqualToString:@"Edit info"] || [controller.navigationItem.title isEqualToString:@"Edit info"];
}

%group CoverButton

%hook UIViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (isEditInfoSheet((UIViewController *)self)) addCoverButton((UIViewController *)self);
}
%end

%end   // CoverButton

static void watchAppState(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        tf_inBackground = YES;
        if (tf_progressTimer.isValid) tf_progressTimer.fireDate = NSDate.distantFuture;
    }];
    [center addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        tf_inBackground = NO;
        if (tf_progressTimer.isValid) tf_progressTimer.fireDate = [NSDate date];
    }];
}

#pragma mark - start-up

static void installHooks(void) {
    %init(LibraryPage);
    %init(SearchPage);
}

static BOOL pagesLoaded(void) {
    return objc_getClass("_TtC28YourLibrary_YourLibraryXImpl15YourLibraryView")
        || objc_getClass("_TtC21Browse_BrowsePageImpl24BrowsePageViewController");
}

%ctor {
    %init(Battery);
    tf_lyricsLock = [NSObject new];
    tfLog(@"--- TaurusFixes 1.22 started, iOS %@", UIDevice.currentDevice.systemVersion);
    // What Taurus offers is only known once every tweak is in, and LiveContainer loads them in no set order (TaurusX
    // itself may be one of them): the hooks that depend on it go in on the main queue, before the app runs.
    dispatch_async(dispatch_get_main_queue(), ^{
        // A Taurus that makes its lock screen clips without the encoder itself (TaurusX) needs none of section 4, and
        // its writer refusal would stop those clips too.
        if (dlsym(RTLD_DEFAULT, "SGLyricsClipWriteStill")) tfLog(@"lock lyrics: Taurus handles them itself, section 4 off");
        else if (objc_getClass("MPMediaItemAnimatedArtwork")) { %init(LockLyrics); }   // iOS 26 and later
        // Taurus 0.60.6 cycles the star through the enabled views itself (SGLockScreenStarAdvanceView); with two views
        // that already is the lyrics <-> art switch, and replacing its handler skipped what its own does. Older Taurus only.
        if (dlsym(RTLD_DEFAULT, "SGLockScreenStarAdvanceView")) tfLog(@"star: Taurus's own switching kept");
        else { %init(StarToggle); }
    });
    %init(CoverButton);
    watchAppState();
    if (pagesLoaded()) {
        installHooks();
        return;
    }
    // The classes may not be loaded yet when this tweak is; hook them once the app has launched.
    __block id observer = [[NSNotificationCenter defaultCenter]
        addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil
                usingBlock:^(NSNotification *note) {
        [[NSNotificationCenter defaultCenter] removeObserver:observer];
        if (pagesLoaded()) installHooks();
    }];
}
