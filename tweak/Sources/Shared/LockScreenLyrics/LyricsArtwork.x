// The lock screen's full-screen artwork as the lyrics, a clip per line (SGLyricsClip.h draws it). A timer
// works out the line being sung and hands the lock screen a new artwork under a new ID each time it
// changes. Nothing is drawn until the lock screen asks for that artwork's video, so lines sung with the
// screen off cost nothing. It rides on Spotify's now playing info as an extra (NowPlayingExtras.h), like
// the moving artwork it takes the place of.
#import <MediaPlayer/MediaPlayer.h>
#import <notify.h>
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "LockScreenLyrics.h"
#import "SGLyricsClip.h"
#import "SGLyricsPassage.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/NowPlayingExtras.h"
#import "Shared/Player/PlayerState.h"

static const NSTimeInterval kTick = 0.25;
// Past a line's sung end by this much, with the next line at least this far off, the line is let go and
// only the next one shows, dimmed (as the artist row does in LockScreenLyrics.x).
static const NSInteger kBreakMs = 4000;
static const double kShortest = 2, kLongest = 8;
// A line is handed over this long before it is sung, so the lock screen has its clip playing as the line starts: it
// takes a moment to ask for the clip and start it. Measured from each offer to the lock screen's ask for its video
// (sg_leadMs), starting from this guess.
static const NSInteger kLeadMs = 350, kLeadLeastMs = 150, kLeadMostMs = 1200;
// A line whose clip is not ready until this far into it is not shown from its start, which would run behind the song
// for the rest of the line: a clip is drawn that starts where the song will be once it is written.
static const NSInteger kJoinLateMs = 300;
static NSInteger sg_leadMs = kLeadMs;
static double sg_writeSeconds = 1.0;   // how long a clip takes to write, on average; sg_queue writes it
static NSString *sg_joinTrack;
static NSInteger sg_joinIndex = NSNotFound, sg_joinAt;
static BOOL sg_leadMeasured;
// An ask this long after its offer is a stall, not the lock screen's usual pace: it is not taken into the lead (one
// such sample handed every later line over half a second early), and the clip it started late is put right instead.
static const NSInteger kStallMs = 900;
// A clip the lock screen starts further than this from where the song is runs off by that much for the whole line:
// it is replaced by one drawn from where the song will be (a join), once per line.
static const NSInteger kDriftMs = 400;
// The lock screen's time from the answer to an ask to the clip's first frame on screen.
static const NSInteger kShowMs = 120;
static NSString *sg_resyncID;      // the clip found running off, still shown
static NSString *sg_resyncedLine;  // track-index of the last line put right, so a line is put right only once
// Counts the drawings of a track: it goes into every ID, so lines drawn again (over the cover that came late, or
// offered again after the lock screen did not ask) reach the lock screen as new artwork. Under the old IDs the lock
// screen took them for what it already had, and after a launch kept the plain cover until the star was switched off
// and on again.
static NSUInteger sg_generation;
// The song time of each clip's first frame, in ms, by artwork ID; main thread.
static NSMutableDictionary<NSString *, NSNumber *> *sg_clipStarts;

@interface SGLockLine : NSObject
@property (nonatomic, copy) NSString *previous, *line, *next;
@property (nonatomic, copy) NSData *wordSpans;
@property (nonatomic) UIImage *cover;
@property (nonatomic) SGLyricsClipStyle style;
@property (nonatomic) SGLyricsClipComposition composition;
@property (nonatomic) NSURL *motion;
@property (nonatomic) double from, seconds, elapsedInLine, sungDuration;
@property (nonatomic) BOOL scrollIn;
@end

@implementation SGLockLine
@end

static dispatch_source_t sg_timer;
static NSString *sg_motionURI;
static NSURL *sg_motion;
static NSMutableSet<NSString *> *sg_failedMotion;
static NSString *sg_track;     // the track the clips are for
static UIImage *sg_cover;      // its cover, once Spotify's now playing info has one for it
static NSString *sg_shownID;   // the artwork handed over last, nil for none; read on sg_queue too
static NSString *sg_resumeTrack;
static NSInteger sg_resumeIndex = NSNotFound;
static NSInteger sg_resumeBucket = 0;
static NSObject *sg_lock;
static dispatch_queue_t sg_queue;   // writes the clips, one at a time
// Draws the previews, apart from the clips: one waiting behind a clip that takes seconds left the lock screen blank.
static dispatch_queue_t sg_previewQueue;
// Draws the second passage after a wake, a seek or a launch alongside the first (see kRampMost).
static dispatch_queue_t sg_aheadQueue;

// The lyrics clips' size. The lock screen enlarges a 3:4 clip to fill the screen's height, so at the moving
// artwork's size (0.75 of the width) the words came out soft; the width of the screen and a little more keeps them
// sharp without making a clip much slower to draw. Read once, on main.
static CGSize sg_lyricsSize;
static CGSize lyricsClipSize(void) {
    if (sg_lyricsSize.width <= 0 && NSThread.isMainThread)
        sg_lyricsSize = SGLyricsClipSize(round(UIScreen.mainScreen.nativeBounds.size.width * 1.05));
    return sg_lyricsSize.width > 0 ? sg_lyricsSize : SGLyricsClipSize(SGMotionPixels());
}

static BOOL motionFailed(NSURL *file) {
    @synchronized (sg_failedMotion) {
        return [sg_failedMotion containsObject:file.path];
    }
}

static void markMotionFailed(NSURL *file, NSString *artworkID) {
    @synchronized (sg_failedMotion) {
        if ([sg_failedMotion containsObject:file.path]) return;
        [sg_failedMotion addObject:file.path];
    }
    SGLog(@"lock lyrics: %@ could not be composited for %@; using the cover", file.lastPathComponent, artworkID);
}

static NSURL *folder(void) {
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    return [caches URLByAppendingPathComponent:@"spoti.pw/Lyrics" isDirectory:YES];
}

// The blurred cover, made once per cover and shared by both queues; the caller releases it.
static CGImageRef copyBackdropFor(UIImage *cover, CGSize size) {
    static id made;
    static CGImageRef backdrop;
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    @synchronized (lock) {
        id key = cover ?: NSNull.null;
        if (!backdrop || made != key) {
            CGImageRelease(backdrop);
            backdrop = SGLyricsClipBackdrop(cover.CGImage, size);
            made = key;
        }
        return CGImageRetain(backdrop);
    }
}

static BOOL stillShown(NSString *artworkID) {
    @synchronized (sg_lock) {
        return [artworkID isEqualToString:sg_shownID];
    }
}

static void setShown(NSString *artworkID) {
    @synchronized (sg_lock) {
        sg_shownID = artworkID;
    }
}

// The lock screen's last asks, as absolute times: lines are drawn ahead only while it is showing them, previews and
// clips each by their own asks, as it asks for clips far less often.
static CFAbsoluteTime sg_askedAt, sg_previewAskedAt;
// Previews drawn ahead, by artwork ID.
static NSCache<NSString *, UIImage *> *sg_previews;
static NSCache<NSString *, NSURL *> *sg_clips;
static NSMutableSet<NSString *> *sg_preparing;
static NSSet<NSString *> *sg_wanted;
static void tick(void);

static NSURL *clipFile(NSString *artworkID) {
    return [folder() URLByAppendingPathComponent:[artworkID stringByAppendingPathExtension:@"mp4"]];
}

// A line's still, made without the encoder where iOS refuses it (the background, which a locked phone is).
static NSURL *stillFile(NSString *artworkID) {
    return [folder() URLByAppendingPathComponent:[artworkID stringByAppendingPathExtension:@"mov"]];
}

static SGLyricsClipKaraokeSpec karaokeSpecFor(SGLockLine *line) {
    NSUInteger count = line.wordSpans.length / sizeof(SGLyricsClipWord);
    const SGLyricsClipWord *words = count > 0 ? (const SGLyricsClipWord *)line.wordSpans.bytes : NULL;
    return (SGLyricsClipKaraokeSpec){
        .previous = line.previous,
        .line = line.line,
        .next = line.next,
        .words = words,
        .wordCount = count,
        .elapsedInLine = line.elapsedInLine,
        .sungDuration = line.sungDuration,
        .clipDuration = line.seconds,
        .songTime = line.from,
        .scrollIn = line.scrollIn,
    };
}

// On sg_previewQueue.
static UIImage *previewFor(NSString *artworkID, SGLockLine *line, CGSize size) {
    UIImage *preview = [sg_previews objectForKey:artworkID];
    if (preview) return preview;
    BOOL tryMotion = line.motion && line.composition == SGLyricsClipWords && !motionFailed(line.motion);
    CGImageRef frame = tryMotion ? SGLyricsClipMotionFrame(line.motion, line.previous, line.line, line.next, line.from) : NULL;
    if (tryMotion && !frame) markMotionFailed(line.motion, artworkID);
    if (!frame) {
        CGImageRef backdrop = copyBackdropFor(line.cover, size);
        frame = SGLyricsClipKaraokeFrame(backdrop, line.cover.CGImage, size, line.style, line.composition, karaokeSpecFor(line));
        CGImageRelease(backdrop);
    }
    if (frame) [sg_previews setObject:(preview = [UIImage imageWithCGImage:frame]) forKey:artworkID];
    CGImageRelease(frame);
    return preview;
}

// The line's clip, nil when none could be made. With the encoder (the app in front) it is the moving clip; where iOS
// refuses the encoder, or the encoder fails, the line's own picture held as a still. Lines only reach the lock
// screen once their clip is in (tick), so a clip that could not be made used to stop the lyrics there.
static NSURL *writeClip(NSString *artworkID, SGLockLine *line, CGSize size) {
    for (NSURL *made in @[clipFile(artworkID), stillFile(artworkID)]) {
        if ([NSFileManager.defaultManager fileExistsAtPath:made.path]) {
            [sg_clips setObject:made forKey:artworkID];
            return made;
        }
    }
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    NSURL *file = clipFile(artworkID);
    BOOL encoder = SGLyricsClipEncoderAvailable();
    BOOL ok = NO;
    if (encoder) {
        BOOL tryMotion = line.motion && line.composition == SGLyricsClipWords && !motionFailed(line.motion);
        BOOL over = tryMotion && SGLyricsClipWriteOverMotion(file, line.motion, line.previous, line.line, line.next, line.from, line.seconds);
        // A refusal for being in the background is not the moving artwork's fault, so only a real failure marks it.
        if (tryMotion && !over && SGLyricsClipEncoderAvailable()) markMotionFailed(line.motion, artworkID);
        ok = over;
        if (!ok) {
            CGImageRef backdrop = copyBackdropFor(line.cover, size);
            ok = SGLyricsClipWriteKaraoke(file, backdrop, line.cover.CGImage, size, line.style, line.composition, karaokeSpecFor(line));
            CGImageRelease(backdrop);
        }
    }
    BOOL still = NO;
    if (!ok) {
        // Without the encoder: the words lit one by one as they are sung where the look sweeps, else the picture.
        file = stillFile(artworkID);
        CGImageRef backdrop = copyBackdropFor(line.cover, size);
        ok = backdrop && SGLyricsClipWriteSweep(file, backdrop, size, line.style, line.composition, karaokeSpecFor(line));
        CGImageRelease(backdrop);
        if (!ok) {
            UIImage *picture = previewFor(artworkID, line, size);
            ok = picture && SGLyricsClipWriteStill(file, picture.CGImage, line.seconds);
        }
        still = ok;
    }
    // The first few of a launch, and any that fails: one a line would fill the log.
    static NSUInteger told, toldStill;
    if (!ok || (still ? toldStill++ < 3 : told++ < 5))
        SGLog(@"lock lyrics: %@ %@%@ in %.0f ms", artworkID, ok ? @"written" : @"not written",
              still ? (encoder ? @" without the encoder, which failed" : @" without the encoder, in the background") : @"",
              (CFAbsoluteTimeGetCurrent() - start) * 1000);
    if (!ok) return nil;
    sg_writeSeconds = sg_writeSeconds * 0.6 + (CFAbsoluteTimeGetCurrent() - start) * 0.4;
    if (still && SGLyricsClipLastSweep.drawn) {
        static NSUInteger toldSweep;
        if (toldSweep++ < 8)
            SGLog(@"lock lyrics: %@ swept in %.2f s, %lu frames drawn, %lu stored, font %.0f px", artworkID,
                  SGLyricsClipLastSweep.seconds, (unsigned long)SGLyricsClipLastSweep.drawn,
                  (unsigned long)SGLyricsClipLastSweep.stored, SGLyricsClipLastSweep.fontSize);
    }
    [sg_clips setObject:file forKey:artworkID];
    return file;
}

// The line being sung goes before the lines drawn ahead: queued behind two or three of them (a cover coming late has
// every line drawn again), it came seconds late. A line ahead finding one waiting goes to the back of the queue.
static NSInteger sg_urgentWaiting;   // under sg_lock

static void writeOnQueue(NSString *artworkID, SGLockLine *line, CGSize size, NSString *key, BOOL urgent) {
    dispatch_async(sg_queue, ^{
        BOOL wanted, yield = NO;
        @synchronized (sg_lock) {
            if (urgent) sg_urgentWaiting--;
            else yield = sg_urgentWaiting > 0;
            wanted = [sg_wanted containsObject:artworkID];
        }
        if (yield && wanted) {
            writeOnQueue(artworkID, line, size, key, NO);
            return;
        }
        BOOL ready = wanted && writeClip(artworkID, line, size) != nil;
        @synchronized (sg_lock) { [sg_preparing removeObject:key]; }
        if (ready && urgent) dispatch_async(dispatch_get_main_queue(), ^{ tick(); });
    });
}

// Pre-renders both preview and clip before handing an artworkID to SpringBoard, and draws upcoming lines ahead
// so a line change hands both over from cache in 0 ms without flashing the plain album cover.
static void drawAhead(NSString *artworkID, SGLockLine *line, BOOL urgent) {
    CFAbsoluteTime time = CFAbsoluteTimeGetCurrent();
    CGSize size = lyricsClipSize();
    for (NSUInteger kind = 0; kind < 2; kind++) {
        BOOL video = kind == 1;
        if (!urgent && time - (video ? sg_askedAt : sg_previewAskedAt) > 60) continue;
        if (video ? [sg_clips objectForKey:artworkID] != nil : [sg_previews objectForKey:artworkID] != nil) continue;
        NSString *key = [artworkID stringByAppendingString:video ? @"-video" : @"-preview"];
        @synchronized (sg_lock) {
            if ([sg_preparing containsObject:key]) continue;
            [sg_preparing addObject:key];
            if (video && urgent) sg_urgentWaiting++;
        }
        if (video) {
            writeOnQueue(artworkID, line, size, key, urgent);
            continue;
        }
        dispatch_async(sg_previewQueue, ^{
            BOOL wanted;
            @synchronized (sg_lock) { wanted = [sg_wanted containsObject:artworkID]; }
            BOOL ready = wanted && previewFor(artworkID, line, size) != nil;
            @synchronized (sg_lock) { [sg_preparing removeObject:key]; }
            if (ready && urgent) {
                dispatch_async(dispatch_get_main_queue(), ^{ tick(); });
            }
        });
    }
}

// The lock screen not asking for lines it was offered: after a launch the first offer could go unheard, and the
// lock screen kept the plain cover until the star was switched off and on again. Taken off and offered again,
// as that did, while the phone is away from Spotify and nothing has been asked since the offer, 2 s on and then
// less and less often.
static CFAbsoluteTime sg_heardAt, sg_offeredAt, sg_awayAt;
static NSUInteger sg_reoffers;

static BOOL lockScreenMissedOffer(CFAbsoluteTime now) {
    if (!sg_shownID || UIApplication.sharedApplication.applicationState == UIApplicationStateActive) return NO;
    CFAbsoluteTime since = MAX(sg_offeredAt, sg_awayAt);
    if (sg_heardAt >= since || sg_reoffers >= 6) return NO;
    return now - since > MIN(2.0 * (1 << sg_reoffers), 30.0);
}

static void requestedAsset(BOOL video) {
    dispatch_async(dispatch_get_main_queue(), ^{
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        NSInteger askedMs = (NSInteger)((now - sg_offeredAt) * 1000);
        if (video && !sg_leadMeasured && sg_offeredAt > 0 && askedMs < kStallMs) {
            // The ask, and about a tenth of a second more for the lock screen to open the file and show its first frame.
            sg_leadMeasured = YES;
            NSInteger sample = askedMs + kShowMs;
            sg_leadMs = MIN(MAX((sg_leadMs * 7 + sample * 3) / 10, kLeadLeastMs), kLeadMostMs);
            static NSUInteger told;
            if (told++ < 5) SGLog(@"lock lyrics: asked %ld ms after the offer, lines now handed over %ld ms ahead",
                                  (long)askedMs, (long)sg_leadMs);
        }
        // Only an ask for the video is the lock screen taking the lines up: it asks for previews it then leaves unshown.
        if (video) {
            sg_heardAt = now;
            sg_reoffers = 0;
            sg_askedAt = now;
        } else {
            sg_previewAskedAt = now;
        }
        tick();
    });
}

// Main thread, as the clip is handed to the lock screen: where it will start against where the song will be then.
static void clipHandedOver(NSString *artworkID) {
    NSNumber *start = sg_clipStarts[artworkID];
    SPTPlayerState *state = SGPlayerState();
    NSInteger position = SGKaraokePositionMs();
    if (!start || !state || state.isPaused || position < 0 || !stillShown(artworkID)) return;
    // In the lines' own time: a song's own timing (LyricsShift.h) moves them as it moves the clips.
    position = SGLyricsShiftedPositionMs(position - SGKaraokeDelayMs(), SGKaraokePlayingTrack());
    NSInteger drift = position + kShowMs - start.integerValue;
    static NSUInteger told;
    if (labs(drift) > kDriftMs || told < 6) {
        told++;
        SGLog(@"lock lyrics: %@ starts %ld ms %@ the song", artworkID, labs(drift), drift > 0 ? @"behind" : @"ahead of");
    }
    if (labs(drift) <= kDriftMs) return;
    sg_resyncID = artworkID;
    tick();
}

API_AVAILABLE(ios(26.0))
static MPMediaItemAnimatedArtwork *artworkFor(NSString *artworkID, SGLockLine *line) {
    CGSize size = lyricsClipSize();
    sg_clipStarts[artworkID] = @((NSInteger)llround(line.from * 1000));
    return [[MPMediaItemAnimatedArtwork alloc] initWithArtworkID:artworkID
        previewImageRequestHandler:^(CGSize wanted, void (^completion)(UIImage *)) {
            requestedAsset(NO);
            // One drawn ahead is handed over at once, as Apple asks of a preview; only a miss waits for drawing.
            UIImage *ready = [sg_previews objectForKey:artworkID];
            if (ready) {
                completion(ready);
                return;
            }
            dispatch_async(sg_previewQueue, ^{
                completion(previewFor(artworkID, line, size));
                static NSUInteger told;
                if (told++ < 10) SGLog(@"lock lyrics: preview of %@ was not drawn ahead", artworkID);
            });
        }
        videoAssetFileURLRequestHandler:^(CGSize wanted, void (^completion)(NSURL *)) {
            requestedAsset(YES);
            // Every ask is answered with a clip. One answered with nothing (asked for a line just gone, or one still
            // queued behind the lines drawn ahead, as after a launch) and the lock screen gave the lyrics up and kept
            // the plain cover until the star was switched off and on again.
            NSURL *ready = [sg_clips objectForKey:artworkID];
            if (ready && [NSFileManager.defaultManager fileExistsAtPath:ready.path]) {
                completion(ready);
                dispatch_async(dispatch_get_main_queue(), ^{ clipHandedOver(artworkID); });
                return;
            }
            dispatch_async(sg_queue, ^{
                NSURL *file = writeClip(artworkID, line, size);
                if (!file) {
                    UIImage *picture = previewFor(artworkID, line, size);
                    NSURL *still = stillFile([artworkID stringByAppendingString:@"-s"]);
                    if (picture && SGLyricsClipWriteStill(still, picture.CGImage, line.seconds)) file = still;
                }
                completion(file);
                dispatch_async(dispatch_get_main_queue(), ^{ clipHandedOver(artworkID); });
            });
        }];
}

static void forgetPassages(void);

static void clear(void) {
    forgetPassages();
    if (!sg_shownID) return;
    setShown(nil);
    @synchronized (sg_lock) { sg_wanted = nil; }
    SGNowPlayingSetExtras(@"lyrics", nil, nil);
}

static NSString *textAt(NSArray<SGKaraokeLine *> *lines, NSInteger index) {
    return index >= 0 && index < (NSInteger)lines.count ? SGKaraokeLineText(lines[index]) : nil;
}

#pragma mark - the cover the lines are drawn over

// The cover is the track's own, found once per track: one set in Edit info, else the image its metadata names,
// downloaded (the address Spotify loads itself). Spotify's now playing artwork is only taken while that has not
// come: right after a change it is often still the last song's, or Spotify's placeholder (a grey picture icon),
// and a track's lines were drawn over that for the whole song. Lines drawn before the cover came are drawn again.
static NSString *sg_coverTrack;
static CFAbsoluteTime sg_coverSince;
static NSData *sg_lastPrint, *sg_print;   // small grey thumbnails: the last track's cover, this one's
static BOOL sg_drawnBare;                  // lines of this track went out before its cover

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

// Spotify's placeholder: a light grey picture icon (#B2B2B2) on a dark grey field (#1F1F1F). Nearly every pixel
// grey, most of them that dark grey (not black: a mostly black cover is a real one), and some light grey.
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

// Main queue.
static void coverArrived(NSString *trackID, UIImage *cover, NSString *from) {
    if (!cover || ![trackID isEqualToString:sg_track] || sg_cover) return;
    sg_cover = cover;
    sg_print = printOf(cover);
    SGLog(@"lock lyrics: cover of %@ from %@ after %.1f s", trackID, from, CFAbsoluteTimeGetCurrent() - sg_coverSince);
    if (sg_drawnBare) {
        // Drawn over no cover: drawn again over this one, under new IDs. The old files stay until the track changes:
        // deleted, the clip the lock screen was opening went with them, and offered again under the same ID the new
        // one was taken for the one it had, so after a launch the lock screen kept the plain cover.
        sg_drawnBare = NO;
        sg_generation++;
        [sg_previews removeAllObjects];
        [sg_clips removeAllObjects];
    }
    tick();
}

static UIImage *imageAt(id value) {
    NSString *path = [value isKindOfClass:NSURL.class] && [value isFileURL] ? [value path]
                   : [value isKindOfClass:NSString.class] && [value hasPrefix:@"/"] ? value : nil;
    if (!path && [value isKindOfClass:NSString.class] && [value hasPrefix:@"file://"]) path = [NSURL URLWithString:value].path;
    return path && [NSFileManager.defaultManager isReadableFileAtPath:path] ? [UIImage imageWithContentsOfFile:path] : nil;
}

// Main queue, once per track.
static void findCover(SPTPlayerTrack *track, NSString *trackID) {
    NSString *uri = SGURIString(track.URI);
    NSDictionary *metadata = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
    NSString *albumURI = [metadata[@"album_uri"] isKindOfClass:NSString.class] ? metadata[@"album_uri"] : nil;
    UIImage *own = uri ? imageAt(SGTrackArtworkCoverPath(SGTrackEditFor(uri, albumURI))) : nil;
    if (own) {
        coverArrived(trackID, own, @"Edit info");
        return;
    }
    NSURL *url = nil;
    for (NSString *field in @[@"image_xlarge_url", @"image_large_url", @"image_url", @"image_small_url"]) {
        id value = metadata[field];
        if ((own = imageAt(value))) {
            coverArrived(trackID, own, @"the file");
            return;
        }
        if (![value isKindOfClass:NSString.class]) continue;
        if ([value hasPrefix:@"https://"]) url = [NSURL URLWithString:value];
        else if ([value hasPrefix:@"spotify:image:"])
            url = [NSURL URLWithString:[@"https://i.scdn.co/image/" stringByAppendingString:[value substringFromIndex:14]]];
        if (url) break;
    }
    if (!url) return;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (image) coverArrived(trackID, image, @"its download");
            else SGLog(@"lock lyrics: the cover of %@ did not download (%@)", trackID, error.localizedDescription ?: @"not an image");
        });
    }] resume];
}

// Main queue: Spotify's own artwork, taken only once it is a real picture and not the last track's (or, failing
// a download, whatever real picture it has after a few seconds).
static void considerNowPlayingCover(SPTPlayerState *state, NSString *trackID) {
    NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    MPMediaItemArtwork *artwork = info[MPMediaItemPropertyArtwork];
    if (!SGNowPlayingTitlesMatch(info[MPMediaItemPropertyTitle], state.track.trackTitle)
        || ![artwork isKindOfClass:MPMediaItemArtwork.class]) return;
    UIImage *image = [artwork imageWithSize:CGSizeMake(600, 600)];
    if (!image || looksLikePlaceholder(image)) return;
    BOOL fresh = !samePicture(printOf(image), sg_lastPrint);
    if (fresh || CFAbsoluteTimeGetCurrent() - sg_coverSince > 4) coverArrived(trackID, image, @"Spotify");
}

void SGLyricsArtworkSetMotion(NSString *uri, NSURL *file) {
    @synchronized (sg_failedMotion) {
        if (file) [sg_failedMotion removeObject:file.path];
    }
    sg_motionURI = uri;
    sg_motion = file;
    dispatch_async(dispatch_get_main_queue(), ^{ tick(); });
}

static SGLockLine *lineAt(NSArray<SGKaraokeLine *> *lines, NSInteger index, BOOL resting, NSURL *motion,
                          UIImage *cover, SGLyricsClipStyle style, SGLyricsClipComposition composition) {
    SGLockLine *shown = [SGLockLine new];
    shown.line = resting ? nil : textAt(lines, index);
    shown.next = textAt(lines, index + 1);
    shown.previous = (composition == SGLyricsClipWords && !resting) ? textAt(lines, index - 1) : nil;
    shown.cover = cover;
    shown.style = style;
    shown.composition = composition;
    shown.motion = motion;
    shown.scrollIn = (style == SGLyricsClipAnimated && !resting && index > 0);
    NSInteger start = index < 0 ? 0 : resting ? SGKaraokeSungEnd(lines[index]) + kBreakMs : lines[index].start;
    NSInteger end = index + 1 < (NSInteger)lines.count ? lines[index + 1].start
                 : index < 0 ? start : SGKaraokeSungEnd(lines[index]) + kBreakMs;
    shown.from = start / 1000.0;
    shown.seconds = MIN(MAX((end - start) / 1000.0 + 0.5, kShortest), kLongest);
    if (!resting && index >= 0 && index < (NSInteger)lines.count) {
        SGKaraokeLine *kLine = lines[index];
        NSInteger lineStart = kLine.start;
        NSInteger lineEnd = SGKaraokeSungEnd(kLine);
        if (lineEnd > lineStart) shown.sungDuration = (lineEnd - lineStart) / 1000.0;
        if (kLine.words.count > 0) {
            NSMutableData *data = [NSMutableData dataWithCapacity:kLine.words.count * sizeof(SGLyricsClipWord)];
            NSUInteger cursor = 0;
            for (SGKaraokeWord *w in kLine.words) {
                NSString *piece = w.text ?: @"";
                if (cursor > 0 && !w.joined) cursor += 1;
                if (piece.length > 0) {
                    SGLyricsClipWord cw = {
                        .location = cursor,
                        .length = piece.length,
                        .start = MAX(0.0, (double)(w.start - lineStart) / 1000.0),
                        .end = MAX(0.06, (double)(MAX(w.end, w.start + 60) - lineStart) / 1000.0),
                    };
                    [data appendBytes:&cw length:sizeof(cw)];
                }
                cursor += piece.length;
            }
            shown.wordSpans = data;
        }
    }
    return shown;
}

// The timer ticks every kTick; a line change due before the next tick gets a tick of its own at its moment, so a line
// is not handed over up to a quarter of a second late.
static void wakeAt(NSInteger inMs) {
    static CFAbsoluteTime pending;
    if (inMs <= 0 || inMs > kTick * 1000 + 20) return;
    CFAbsoluteTime at = CFAbsoluteTimeGetCurrent() + inMs / 1000.0;
    if (pending > CFAbsoluteTimeGetCurrent() && fabs(pending - at) < 0.02) return;
    pending = at;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)inMs * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (pending == at) pending = 0;
        tick();
    });
}

#pragma mark - passages: the words look, a clip for a stretch of the song

// The full-screen words look runs on passages (SGLyricsPassage.h): one clip for some 20 s of the song, its lines
// scrolling up inside it, handed over at a line's start. Lines handed over one by one, every 2 to 5 s, each one a
// chance for the lock screen to come late, flash the plain cover or not take it, made the lyrics run behind, blink
// and stall. A passage is drawn from where the song will be when it starts showing, so after a launch, a skip, a seek
// or a resume the first one is short (quick to draw) and the ones after it longer.
static const double kPassageLeast = 16, kPassageMost = 26;
// Drawn on past its end, shown should the next passage come late, rather than the clip looping to its start.
static const double kPassageTail = 4;
// After a wake, a seek or a launch: a first passage of 1 to 1.6 s with 1 s of tail, drawn in about 0.7 s on the phone,
// so the lyrics move about a second after the screen comes on (4 December: 3.2 s with a first passage of 6 to 8 s).
// The one after it is drawn alongside it on a second queue, as long as fits before its start, and each after that
// as long as fits, until they are the usual 16 to 26 s.
static const double kRampLeast = 1.0, kRampMost = 1.6, kRampTail = 1.0;
// The song further than this from where the passage up is showing (a seek, a stall) has a passage drawn from there.
static const double kPassageOff = 0.6;

@interface SGLockPassage : NSObject
@property (nonatomic) SGLyricsPassage *model;
@property (nonatomic) UIImage *cover;
@property (nonatomic) double from, to;
@property (nonatomic) double tail;  // drawn on past `to` (kPassageTail; less for the short ones after a wake)
@property (nonatomic) BOOL still;   // the paused song: one frame, held
@property (nonatomic) BOOL ahead;   // drawn on sg_aheadQueue, alongside the passage before it
@end

@implementation SGLockPassage
@end

static SGLyricsPassage *sg_passageModel;
static NSArray<SGKaraokeLine *> *sg_passageLines;   // the lines the model was made from
static double sg_shownFrom = -1, sg_shownTo = -1;    // the passage up, in song seconds; -1 for none
static double sg_shownTail = 4;                      // and how far it is drawn past its end (kPassageTail)
static CFAbsoluteTime sg_wokeAt;                     // the screen came on, until the lyrics move again (for the log)
// Each passage as first planned, by its ID: an ID names only where a passage starts, and its end and tail are worked out
// from the time there was to draw it, so a passage planned again later would end elsewhere than the one drawn.
static NSMutableDictionary<NSString *, SGLockPassage *> *sg_plans;
static double sg_offeredSong;                        // where the song was (with the lead) when it went up
static double sg_joinFrom = -1;                      // a passage being drawn to start at this song time
static NSString *sg_resyncedPassage;                 // the passage last found running off, put right once
static double sg_passageCost = 0.12;                 // seconds of drawing per second of clip, on average
// The same at its slowest lately: up at once to a slow write, easing down after. The passage after a wake, a seek or a
// launch is planned with it. On 4 December, on the phone, the average said 2.2 s, drawing took longer, and each passage
// given up for a later start was drawn late again: the lyrics stood on stills for 8 s after the screen came on.
// It starts at the phone's slowest seen (0.34 there, 0.27 on average): starting lower, the first passage after a launch
// was planned too soon, given up, planned too soon again, and the lyrics stood on stills for 10 s.
static double sg_passageCostHigh = 0.35;
// Set once a passage has been written: the first write also makes the cover field and loads the fonts (1.6 s on the
// test Mac), and is planned with that time more.
static atomic_bool sg_passageWarm;
static const double kPassageColdStart = 1.6;
static NSUInteger sg_toldWrites;                     // writes logged; counted again from each time the screen comes on

static void notePassageCost(double sample) {
    if (sample <= 0) return;
    sg_passageCost = sg_passageCost * 0.6 + sample * 0.4;
    sg_passageCostHigh = MAX(sample, sg_passageCostHigh * 0.75 + sample * 0.25);
}

static void forgetPassages(void) {
    sg_shownFrom = sg_shownTo = -1;
    sg_joinFrom = -1;
}

// Whether the phone's screen is off (SpringBoard's hasBlankedScreen state), never while Spotify is in front. Read on
// every tick, so a missed notice cannot leave the lyrics stopped; the notice only ticks at once.
// The harness (lockwake) names a notice of its own, which it can set.
#ifndef SG_SCREEN_BLANKED_NOTICE
#define SG_SCREEN_BLANKED_NOTICE "com.apple.springboard.hasBlankedScreen"
#endif
static int sg_screenToken = -1;
static BOOL sg_wasDark;

static BOOL screenDark(void) {
    if (sg_screenToken < 0 || UIApplication.sharedApplication.applicationState == UIApplicationStateActive) return NO;
    uint64_t state = 0;
    return notify_get_state(sg_screenToken, &state) == NOTIFY_STATUS_OK && state != 0;
}

// Two thirds of the screen's width in pixels, drawn up by the lock screen: the words are large and soft-edged enough
// to stay crisp, and a clip of 20 s at the fill's frame rate stays a few MB, quick to write and quick to load.
static CGSize passageSize(void) {
    static CGSize size;
    if (size.width <= 0) size = SGLyricsClipSize(round(UIScreen.mainScreen.nativeBounds.size.width * 0.66));
    return size;
}

static SGLyricsPassage *passageModelFor(NSArray<SGKaraokeLine *> *lines) {
    if (sg_passageModel && sg_passageLines == lines) return sg_passageModel;
    NSMutableArray<SGLyricsPassageLine *> *made = [NSMutableArray arrayWithCapacity:lines.count];
    for (SGKaraokeLine *line in lines) {
        SGLyricsPassageLine *one = [SGLyricsPassageLine new];
        one.text = SGKaraokeLineText(line);
        one.start = line.start / 1000.0;
        one.end = SGKaraokeSungEnd(line) / 1000.0;
        if (line.words.count) {
            NSMutableData *data = [NSMutableData dataWithCapacity:line.words.count * sizeof(SGLyricsClipWord)];
            NSUInteger cursor = 0;
            for (SGKaraokeWord *word in line.words) {
                NSString *piece = word.text ?: @"";
                if (cursor > 0 && !word.joined) cursor += 1;
                if (piece.length) {
                    SGLyricsClipWord spot = {
                        .location = cursor, .length = piece.length,
                        .start = MAX(0.0, (word.start - line.start) / 1000.0),
                        .end = MAX(0.06, (MAX(word.end, word.start + 60) - line.start) / 1000.0),
                    };
                    [data appendBytes:&spot length:sizeof(spot)];
                }
                cursor += piece.length;
            }
            one.words = data;
        }
        [made addObject:one];
    }
    sg_passageModel = [[SGLyricsPassage alloc] initWithLines:made size:passageSize()];
    sg_passageLines = lines;
    return sg_passageModel;
}

// The passages' blurred and veiled cover, made once per cover and shared by both queues; the caller releases it.
static CGImageRef copyPassageBackdropFor(UIImage *cover, CGSize size) {
    static id made;
    static CGImageRef backdrop;
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    @synchronized (lock) {
        id key = cover ?: NSNull.null;
        if (!backdrop || made != key) {
            CGImageRelease(backdrop);
            backdrop = SGLyricsPassageBackdrop(cover.CGImage, size);
            made = key;
        }
        return CGImageRetain(backdrop);
    }
}

// On sg_previewQueue: the passage's first frame.
static UIImage *passagePreviewFor(NSString *artworkID, SGLockPassage *passage) {
    UIImage *preview = [sg_previews objectForKey:artworkID];
    if (preview) return preview;
    CGImageRef backdrop = copyPassageBackdropFor(passage.cover, passage.model.size);
    CGImageRef frame = SGLyricsPassageFrame(passage.model, backdrop, passage.from);
    CGImageRelease(backdrop);
    if (frame) [sg_previews setObject:(preview = [UIImage imageWithCGImage:frame]) forKey:artworkID];
    CGImageRelease(frame);
    return preview;
}

// On sg_queue: the passage's clip, nil when it could not be written. No encoder: it is written the same way in the
// background as in front.
static NSURL *writePassage(NSString *artworkID, SGLockPassage *passage) {
    NSURL *file = stillFile(artworkID);
    if ([NSFileManager.defaultManager fileExistsAtPath:file.path]) {
        [sg_clips setObject:file forKey:artworkID];
        return file;
    }
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    BOOL ok;
    if (passage.still) {
        UIImage *picture = passagePreviewFor(artworkID, passage);
        ok = picture && SGLyricsClipWriteStill(file, picture.CGImage, 4);
    } else {
        CGImageRef backdrop = copyPassageBackdropFor(passage.cover, passage.model.size);
        // Stopped once no longer wanted (a later start planned instead), so the queue is free for the one that is.
        ok = SGLyricsPassageWriteUnless(file, passage.model, backdrop, passage.from, passage.to, passage.tail, ^BOOL {
            @synchronized (sg_lock) {
                return ![sg_wanted containsObject:artworkID];
            }
        });
        CGImageRelease(backdrop);
    }
    double took = CFAbsoluteTimeGetCurrent() - start;
    atomic_store(&sg_passageWarm, true);
    if (!ok || sg_toldWrites++ < 8)
        SGLog(@"lock lyrics: passage %@ (%.1f to %.1f s) %@ in %.0f ms, %lu frames", artworkID, passage.from, passage.to,
              ok ? @"written" : !passage.still && SGLyricsPassageLastWrite.failed
                   ? [NSString stringWithFormat:@"not written (%s)", SGLyricsPassageLastWrite.failed] : @"not written",
              took * 1000, (unsigned long)(passage.still ? 1 : SGLyricsPassageLastWrite.frames));
    // A write stopped partway still tells how fast drawing goes, as far as it got.
    if (!passage.still && SGLyricsPassageLastWrite.clipSeconds > 0.5)
        notePassageCost(SGLyricsPassageLastWrite.seconds / SGLyricsPassageLastWrite.clipSeconds);
    if (!ok) return nil;
    [sg_clips setObject:file forKey:artworkID];
    return file;
}

// The preview and the clip drawn ahead of the offer, the clip on sg_queue (the one the lock screen waits on first).
static void preparePassage(NSString *artworkID, SGLockPassage *passage, BOOL urgent) {
    for (NSUInteger kind = 0; kind < 2; kind++) {
        BOOL video = kind == 1;
        if (video ? [sg_clips objectForKey:artworkID] != nil : [sg_previews objectForKey:artworkID] != nil) continue;
        NSString *key = [artworkID stringByAppendingString:video ? @"-video" : @"-preview"];
        @synchronized (sg_lock) {
            if ([sg_preparing containsObject:key]) continue;
            [sg_preparing addObject:key];
            if (video && urgent) sg_urgentWaiting++;
        }
        dispatch_queue_t queue = video ? (passage.ahead ? sg_aheadQueue : sg_queue) : sg_previewQueue;
        dispatch_async(queue, ^{
            BOOL wanted;
            @synchronized (sg_lock) {
                if (video && urgent) sg_urgentWaiting--;
                wanted = [sg_wanted containsObject:artworkID];
            }
            BOOL ready = wanted && (video ? writePassage(artworkID, passage) != nil : passagePreviewFor(artworkID, passage) != nil);
            @synchronized (sg_lock) { [sg_preparing removeObject:key]; }
            if (ready) dispatch_async(dispatch_get_main_queue(), ^{ tick(); });
        });
    }
}

API_AVAILABLE(ios(26.0))
static MPMediaItemAnimatedArtwork *passageArtworkFor(NSString *artworkID, SGLockPassage *passage) {
    sg_clipStarts[artworkID] = @((NSInteger)llround(passage.from * 1000));
    return [[MPMediaItemAnimatedArtwork alloc] initWithArtworkID:artworkID
        previewImageRequestHandler:^(CGSize wanted, void (^completion)(UIImage *)) {
            requestedAsset(NO);
            UIImage *ready = [sg_previews objectForKey:artworkID];
            if (ready) {
                completion(ready);
                return;
            }
            dispatch_async(sg_previewQueue, ^{ completion(passagePreviewFor(artworkID, passage)); });
        }
        videoAssetFileURLRequestHandler:^(CGSize wanted, void (^completion)(NSURL *)) {
            requestedAsset(YES);
            // Every ask is answered with a clip: one answered with nothing and the lock screen gave the lyrics up.
            NSURL *ready = [sg_clips objectForKey:artworkID];
            if (ready && [NSFileManager.defaultManager fileExistsAtPath:ready.path]) {
                completion(ready);
                dispatch_async(dispatch_get_main_queue(), ^{ clipHandedOver(artworkID); });
                return;
            }
            dispatch_async(sg_queue, ^{
                completion(writePassage(artworkID, passage));
                dispatch_async(dispatch_get_main_queue(), ^{ clipHandedOver(artworkID); });
            });
        }];
}

static SGLockPassage *passageFrom(double from, double to, BOOL still) {
    SGLockPassage *passage = [SGLockPassage new];
    passage.model = sg_passageModel;
    passage.cover = sg_cover;
    passage.from = from;
    passage.to = to;
    passage.tail = kPassageTail;
    passage.still = still;
    return passage;
}

static NSString *passageID(NSString *trackID, double from, NSString *look) {
    return [NSString stringWithFormat:@"%@-p%ld-%@", trackID, (long)llround(from * 10), look];
}

// The passage planned under this ID before, else `fresh`, kept as the plan.
static SGLockPassage *planned(NSString *artworkID, SGLockPassage *fresh) {
    if (!sg_plans || sg_plans.count > 64) sg_plans = [NSMutableDictionary dictionary];
    SGLockPassage *plan = sg_plans[artworkID];
    if (plan && plan.model == fresh.model && plan.cover == fresh.cover) return plan;
    sg_plans[artworkID] = fresh;
    return fresh;
}

// The passage from `from`, drawn from now (the song at `song`) and ready by its start: as long as can be drawn in that
// time at the slowest drawing lately, up to the usual 16 to 26 s, so after a wake they grow from a few seconds.
static SGLockPassage *passageThatFits(SGLyricsPassage *model, double from, double song, BOOL ahead) {
    double fits = (from - song - 0.3) / (sg_passageCostHigh * 1.1);   // seconds of clip that can be drawn in time
    double least = kPassageLeast, most = kPassageMost, tail = kPassageTail;
    if (fits < kPassageMost + kPassageTail) {
        tail = fits >= 14 ? kPassageTail : fits >= 6 ? 2 : kRampTail;
        most = MAX(kRampMost, fits - tail);
        least = MIN(kPassageLeast, MAX(kRampLeast, most * 0.6));
    }
    SGLockPassage *passage = passageFrom(from, [model endFrom:from least:least most:most], NO);
    passage.tail = tail;
    passage.ahead = ahead;
    return passage;
}

// Main thread, from tick: the words look's passages. `position` is in ms, where the song will be once an artwork
// offered now shows (the lead taken in while playing).
API_AVAILABLE(ios(26.0))
static void tickPassages(SPTPlayerState *state, NSString *trackID, NSArray<SGKaraokeLine *> *lines, NSInteger position, NSString *look) {
    SGLyricsPassage *model = passageModelFor(lines);
    double song = position / 1000.0;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    // With the screen off the lock screen pauses the clip it shows, and nothing drawn now would be seen. The screen
    // coming on shows that paused clip, seconds behind the song: it is forgotten, and drawn again from where the song is.
    if (screenDark()) {
        sg_wasDark = YES;
        return;
    }
    if (sg_wasDark) {
        sg_wasDark = NO;
        SGLog(@"lock lyrics: the screen is on, the clip it paused is behind; drawn again from %.1f s (drawing %.2f s a second of clip, %.2f at the slowest)",
              song, sg_passageCost, sg_passageCostHigh);
        sg_toldWrites = 0;
        sg_wokeAt = now;
        forgetPassages();
    }
    SGLockPassage *offer = nil, *bridge = nil, *ahead = nil;
    BOOL urgent = YES;
    if (state.isPaused) {
        // Held where the song stopped; playing again draws a passage from there.
        forgetPassages();
        offer = passageFrom(song, song, YES);
    } else {
        BOOL up = sg_shownFrom >= 0 && [sg_shownID hasPrefix:trackID];
        // Where the passage up shows the song now, from where it was when it went up.
        double showing = sg_offeredSong + (now - sg_offeredAt);
        BOOL off = up && fabs(song - showing) > kPassageOff;
        BOOL stale = up && ![sg_shownID hasSuffix:[@"-" stringByAppendingString:look]];
        BOOL resync = up && [sg_resyncID isEqualToString:sg_shownID] && ![sg_resyncedPassage isEqualToString:sg_shownID];
        sg_resyncID = nil;
        if (resync) {
            sg_resyncedPassage = sg_shownID;
            SGLog(@"lock lyrics: %@ ran off the song, drawn again from %.1f s", sg_shownID, song);
        } else if (off) {
            SGLog(@"lock lyrics: the song is at %.1f s, %.1f s from where %@ shows it; drawn again from there", song,
                  song - showing, sg_shownID);
        }
        if (up && !off && !stale && !resync && song < sg_shownTo + sg_shownTail - 0.3) {
            // The next passage, drawn ahead and offered as the song reaches its start.
            double from = sg_shownTo;
            offer = planned(passageID(trackID, from, look), passageThatFits(model, from, song, NO));
            urgent = song > from - 3;
            // A short one (just after a wake) drawn: the one after it too, at once, so it has all the time there is.
            if (offer.to - offer.from < kPassageLeast && [sg_clips objectForKey:passageID(trackID, from, look)])
                ahead = planned(passageID(trackID, offer.to, look), passageThatFits(model, offer.to, song, NO));
        } else {
            // A passage from where the song will be once it is drawn.
            // At the slowest drawing lately, for the longest such passage, with a margin: a start missed costs a whole
            // passage more.
            double drawing = sg_passageCostHigh * (kRampMost + kRampTail) * 1.1 + 0.3;
            BOOL warm = atomic_load(&sg_passageWarm);
            BOOL missed = sg_joinFrom >= 0 && song > sg_joinFrom + 0.3;
            // Not begun yet, drawing set up, and too little time left for it: planned again from now, nothing drawn
            // lost. The first passage waits for its still (below), whose setup took 1.6 s on one test Mac and 2.9 s on
            // a busier one, so the time it leaves is known before the passage is begun.
            BOOL behind = NO;
            if (sg_joinFrom >= 0 && !missed && warm && sg_joinFrom - song < drawing - 0.5) {
                NSString *joinID = [NSString stringWithFormat:@"%@-p%ld-%@", trackID, (long)llround(sg_joinFrom * 10), look];
                @synchronized (sg_lock) {
                    behind = ![sg_clips objectForKey:joinID] && ![sg_preparing containsObject:[joinID stringByAppendingString:@"-video"]];
                }
            }
            if (sg_joinFrom < 0 || missed || behind) {
                // A start missed by a little: drawing runs slower than planned. The miss is seen before the write
                // stopped for it tells how slow, so the plan after it is made slower at once; else it missed too.
                if (missed && song < sg_joinFrom + 2) {
                    sg_passageCostHigh = MIN(1.0, sg_passageCostHigh * 1.25);
                    drawing = sg_passageCostHigh * (kRampMost + kRampTail) * 1.1 + 0.3;
                    SGLog(@"lock lyrics: the passage from %.1f s was not drawn in time, planned slower (%.2f s a second of clip)",
                          sg_joinFrom, sg_passageCostHigh);
                } else if (behind) {
                    SGLog(@"lock lyrics: the passage from %.1f s not begun with %.1f s left, planned from %.1f s", sg_joinFrom,
                          sg_joinFrom - song, song + drawing);
                }
                sg_joinFrom = ceil((song + drawing + (warm ? 0 : kPassageColdStart)) * 10) / 10;
            }
            // Short (1 to 1.6 s), so it is drawn in well under a second, and the one after it drawn alongside.
            SGLockPassage *first = passageFrom(sg_joinFrom, [model endFrom:sg_joinFrom least:kRampLeast most:kRampMost], NO);
            first.tail = kRampTail;
            offer = planned(passageID(trackID, sg_joinFrom, look), first);
            ahead = planned(passageID(trackID, offer.to, look), passageThatFits(model, offer.to, song, YES));
            // Until it is drawn and its start comes, a still of where the song is: the lock screen otherwise kept
            // showing lines from elsewhere (a clip the screen's sleep paused, a seek, a passage run out) for the
            // second or two a passage takes to draw. A still takes a few hundredths of a second.
            bridge = passageFrom(song, song, YES);
        }
    }
    NSString *offerID = offer.still ? [NSString stringWithFormat:@"%@-ps%ld-%@", trackID, (long)llround(song * 10), look]
                                    : [NSString stringWithFormat:@"%@-p%ld-%@", trackID, (long)llround(offer.from * 10), look];
    // One still per passage awaited, drawn where the song was when it was first wanted.
    NSString *bridgeID = bridge ? [NSString stringWithFormat:@"%@-pb%ld-%@", trackID, (long)llround(offer.from * 10), look] : nil;
    NSString *aheadID = ahead ? passageID(trackID, ahead.from, look) : nil;
    // Listed before anything is drawn: a queue finding it unlisted skips it.
    @synchronized (sg_lock) {
        NSMutableSet<NSString *> *wanted = [NSMutableSet setWithObject:offerID];
        if (bridgeID) [wanted addObject:bridgeID];
        if (aheadID) [wanted addObject:aheadID];
        if (sg_shownID) [wanted addObject:sg_shownID];
        sg_wanted = wanted;
    }
    // Checked on every tick: a passage up for 20 s is a long time for the lock screen to ignore it.
    if (lockScreenMissedOffer(now)) {
        SGLog(@"lock lyrics: the lock screen did not ask for %@ in %.0f s, offered again", sg_shownID,
              now - MAX(sg_offeredAt, sg_awayAt));
        sg_reoffers++;
        sg_generation++;
        clear();
        dispatch_async(dispatch_get_main_queue(), ^{ tick(); });
        return;
    }
    BOOL moving = !offer.still && [sg_previews objectForKey:offerID] && [sg_clips objectForKey:offerID] && song >= offer.from;
    if (bridgeID && !moving && ![bridgeID isEqualToString:sg_shownID]) {
        // The still first, and the passage only once it is up: its time is then known (see behind, above).
        preparePassage(bridgeID, bridge, YES);
        if (![sg_previews objectForKey:bridgeID] || ![sg_clips objectForKey:bridgeID]) return;
        preparePassage(offerID, offer, urgent);
        if (ahead) preparePassage(aheadID, ahead, YES);
        static NSUInteger told;
        if (told++ < 20) SGLog(@"lock lyrics: a still of %.1f s up while %@ is drawn (%.1f s on)", song, offerID, offer.from - song);
        setShown(bridgeID);
        sg_offeredAt = now;
        sg_offeredSong = song;
        sg_leadMeasured = NO;
        // No passage is up, but the one awaited stays awaited.
        sg_shownFrom = sg_shownTo = -1;
        SGLockMotionShowPlain(NO);
        SGNowPlayingSetExtras(@"lyrics", @{MPNowPlayingInfoProperty3x4AnimatedArtwork: passageArtworkFor(bridgeID, bridge)},
                              state.track.trackTitle);
        return;
    }
    preparePassage(offerID, offer, urgent);
    if (ahead) preparePassage(aheadID, ahead, NO);
    if ([offerID isEqualToString:sg_shownID]) return;
    if (!offer.still) {
        wakeAt((NSInteger)((offer.from - song) * 1000));
        if (song < offer.from) return;
    }
    // Both ready first, so the lock screen switches in one go without the plain cover between.
    if (![sg_previews objectForKey:offerID] || ![sg_clips objectForKey:offerID]) return;
    if (!offer.still && song - offer.from > 0.4) {
        // Drawn too late to start where the song is: one is drawn from where it will be instead.
        SGLog(@"lock lyrics: %@ was ready %.1f s after its start, drawn again", offerID, song - offer.from);
        sg_shownFrom = -1;
        sg_joinFrom = -1;
        return;
    }
    if (![sg_shownID hasPrefix:trackID]) SGLog(@"lock lyrics: passages offered for %@", trackID);
    setShown(offerID);
    sg_offeredAt = now;
    sg_offeredSong = offer.still ? song : offer.from;
    sg_leadMeasured = NO;
    if (offer.still) {
        forgetPassages();
    } else {
        sg_shownFrom = offer.from;
        sg_shownTo = offer.to;
        sg_shownTail = offer.tail;
        sg_joinFrom = -1;
        if (sg_wokeAt > 0) {
            SGLog(@"lock lyrics: moving again %.1f s after the screen came on (%@, %.1f s long)", now - sg_wokeAt, offerID,
                  offer.to - offer.from);
            sg_wokeAt = 0;
        }
    }
    SGLockMotionShowPlain(NO);
    SGNowPlayingSetExtras(@"lyrics", @{MPNowPlayingInfoProperty3x4AnimatedArtwork: passageArtworkFor(offerID, offer)},
                          state.track.trackTitle);
}

static void tick(void) {
    if (@available(iOS 26.0, *)) {
        SPTPlayerState *state = SGPlayerState();
        NSString *trackID = SGKaraokePlayingTrack();
        if (!trackID || !state) {
            clear();
            return;
        }
        if (![trackID isEqualToString:sg_track]) {
            sg_track = trackID;
            sg_cover = nil;
            sg_lastPrint = sg_print ?: sg_lastPrint;
            sg_print = nil;
            sg_drawnBare = NO;
            sg_resumeTrack = nil;
            sg_resumeIndex = NSNotFound;
            sg_resumeBucket = 0;
            CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
            sg_askedAt = sg_previewAskedAt = now;
            sg_reoffers = 0;
            [sg_clips removeAllObjects];
            [sg_previews removeAllObjects];
            [sg_clipStarts removeAllObjects];
            sg_resyncID = nil;
            forgetPassages();
            sg_passageModel = nil;
            sg_passageLines = nil;
            // The IDs name the track, so the last track's clips are never asked for again.
            dispatch_async(sg_queue, ^{
                [NSFileManager.defaultManager removeItemAtURL:folder() error:nil];
                [NSFileManager.defaultManager createDirectoryAtURL:folder() withIntermediateDirectories:YES attributes:nil error:nil];
            });
        }
        NSArray<SGKaraokeLine *> *lines = SGKaraokeLinesForTrack(trackID);
        if (!lines) SGKaraokeRequestLyrics(trackID);
        SGLockArtwork artworkChoice = SGLockScreenEffectiveArtwork();
        BOOL overMotion = SGLockScreenCanvasLyricsEnabled() && SGLockArtworkHasMotion(artworkChoice);
        BOOL lyricsOn = SGLockScreenLyricsViewEnabled() && (artworkChoice == SGLockArtworkLyrics || overMotion);
        if (!lyricsOn) {
            clear();
            SGLockMotionShowPlain(NO);
            return;
        }
        // Plain text has no line being sung; the cover or moving artwork shows without lyric overlays.
        if (!lines.count || SGKaraokeLinesTiming(lines) == SGKaraokeTimingNone) {
            static NSString *told;
            if (lines && ![told isEqualToString:trackID]) {
                told = trackID;
                SGLog(@"lock lyrics: %@ has no synced lines, the lock screen keeps its artwork", trackID);
            }
            clear();
            SGLockMotionShowPlain(YES);
            return;
        }
        NSInteger position = SGKaraokePositionMs();
        if (position < 0) return;
        // Where the song will be when an artwork offered now starts playing on the lock screen.
        position -= SGKaraokeDelayMs();
        position = SGLyricsShiftedPositionMs(position, trackID);
        if (!state.isPaused) position += sg_leadMs;
        NSInteger index = SGKaraokeLeadLine(lines, position);
        BOOL nextFarOff = index + 1 == (NSInteger)lines.count || lines[index + 1].start - position > kBreakMs;
        BOOL resting = index < 0 || (position > SGKaraokeSungEnd(lines[index]) + kBreakMs && nextFarOff);
        SGLyricsClipStyle style = (SGLyricsClipStyle)SGInt(SGKeyLockScreenLyricsStyle, SGLyricsClipAnimated);
        SGLyricsClipComposition composition = (SGLyricsClipComposition)SGInt(SGKeyLockScreenLyricsLook, SGLyricsClipWords);
        NSURL *motion = overMotion && composition == SGLyricsClipWords && [sg_motionURI isEqualToString:SGURIString(state.track.URI)] ? sg_motion : nil;
        if (motion && motionFailed(motion)) motion = nil;
        NSString *look = [NSString stringWithFormat:@"%@-g%lu", SGLyricsClipLook(motion, style, composition),
                                                    (unsigned long)sg_generation];
        if (![sg_coverTrack isEqualToString:trackID]) {
            sg_coverTrack = trackID;
            sg_coverSince = CFAbsoluteTimeGetCurrent();
            findCover(state.track, trackID);
        }
        if (!sg_cover) considerNowPlayingCover(state, trackID);
        if (!sg_cover) sg_drawnBare = YES;

        if (composition == SGLyricsClipWords && !motion) {
            tickPassages(state, trackID, lines, position, look);
            return;
        }
        double elapsedInLine = (!resting && index >= 0) ? MAX(0.0, (double)(position - lines[index].start) / 1000.0) : 0.0;
        NSString *artworkID = nil;
        SGLockLine *currentLine = nil;
        NSInteger joinAt = NSIntegerMin;   // a joined clip's song time, before which it is not offered
        BOOL keepShown = NO;               // this line's joined clip is up: it stays until the next line
        if (state.isPaused) {
            NSInteger pauseBucket = (NSInteger)llround(elapsedInLine * 10.0);
            sg_resumeTrack = trackID;
            sg_resumeIndex = index;
            sg_resumeBucket = pauseBucket;
            artworkID = [NSString stringWithFormat:@"%@-%ld%@-p%ld-%@", trackID, (long)index, resting ? @"r" : @"", (long)pauseBucket, look];
            currentLine = lineAt(lines, index, resting, motion, sg_cover, SGLyricsClipStill, composition);
            currentLine.from = MAX(0.0, (double)position / 1000.0);
            currentLine.elapsedInLine = elapsedInLine;
            currentLine.scrollIn = NO;
        } else if ([sg_resumeTrack isEqualToString:trackID] && index == sg_resumeIndex && !resting && sg_resumeBucket > 2) {
            double resumeElapsed = (double)sg_resumeBucket / 10.0;
            artworkID = [NSString stringWithFormat:@"%@-%ld-res%ld-%@", trackID, (long)index, (long)sg_resumeBucket, look];
            currentLine = lineAt(lines, index, resting, motion, sg_cover, style, composition);
            currentLine.elapsedInLine = resumeElapsed;
            currentLine.from = MAX(0.0, (lines[index].start / 1000.0) + resumeElapsed);
            currentLine.seconds = MAX(kShortest, currentLine.seconds - resumeElapsed);
            currentLine.scrollIn = NO;
        } else {
            sg_resumeIndex = NSNotFound;
            sg_resumeBucket = 0;
            artworkID = [NSString stringWithFormat:@"%@-%ld%@-%@", trackID, (long)index, resting ? @"r" : @"", look];
            currentLine = lineAt(lines, index, resting, motion, sg_cover, style, composition);
            NSInteger late = resting || index < 0 ? 0 : position - lines[index].start;
            BOOL joining = [sg_joinTrack isEqualToString:trackID] && sg_joinIndex == index;
            NSString *lineKey = [NSString stringWithFormat:@"%@-%ld-", trackID, (long)index];
            BOOL shownThisLine = [sg_shownID hasPrefix:lineKey];
            // The clip up for this line was started off the song (clipHandedOver): it is replaced, once per line.
            BOOL resync = shownThisLine && !resting && [sg_resyncID isEqualToString:sg_shownID]
                && ![sg_resyncedLine isEqualToString:lineKey];
            if (resync) {
                sg_resyncedLine = lineKey;
                sg_resyncID = nil;
                joining = NO;
                SGLog(@"lock lyrics: %@ ran off the song, put right", sg_shownID);
            }
            BOOL joinShown = joining
                && [sg_shownID hasPrefix:[NSString stringWithFormat:@"%@j%ld-", lineKey, (long)(sg_joinAt / 100)]];
            keepShown = shownThisLine && !resync && [sg_shownID containsString:@"-j"] && (!joining || joinShown);
            // A line handed over this late is joined however it was drawn: its clip from the line's start, though
            // drawn ahead and ready, ran that far behind the song all line long (turning the lyrics on mid-line did it).
            if (!resting && index >= 0 && (resync || (joining && !joinShown) || (!shownThisLine && late > kJoinLateMs))) {
                // Joined mid-line: drawn from where the song will be once the clip is written, offered when it gets there.
                // A join is moved on only once the song has passed it by more than a join allows (its clip was not
                // written in time). Moved on as soon as the song reached it, it was moved on at the very tick it was
                // due, every time, and never shown: the line's clip from its start stayed up, seconds behind.
                if (!joining || late > sg_joinAt + kJoinLateMs) {
                    sg_joinTrack = trackID;
                    sg_joinIndex = index;
                    sg_joinAt = (late + (NSInteger)(sg_writeSeconds * 1250) + 200 + 99) / 100 * 100;
                    SGLog(@"lock lyrics: %@ line %ld joined %ld ms in, %ld ms late", trackID, (long)index, (long)sg_joinAt,
                          (long)late);
                }
                double into = sg_joinAt / 1000.0;
                if (into < currentLine.seconds - 0.5) {
                    artworkID = [NSString stringWithFormat:@"%@-%ld-j%ld-%@", trackID, (long)index, (long)(sg_joinAt / 100), look];
                    currentLine.elapsedInLine = into;
                    currentLine.from = MAX(0.0, lines[index].start / 1000.0 + into);
                    currentLine.seconds = MAX(kShortest, currentLine.seconds - into);
                    currentLine.scrollIn = NO;
                    joinAt = lines[index].start + sg_joinAt;
                }
            }
        }

        // Refresh preparation after the first system request too, even if the lyric hasn't changed.
        NSMutableDictionary<NSString *, SGLockLine *> *aheadLines = [NSMutableDictionary dictionary];
        for (NSInteger aheadIndex = index + 1; aheadIndex < MIN(index + 3, (NSInteger)lines.count); aheadIndex++) {
            NSString *ahead = [NSString stringWithFormat:@"%@-%ld-%@", trackID, (long)aheadIndex, look];
            aheadLines[ahead] = lineAt(lines, aheadIndex, NO, motion, sg_cover, style, composition);
        }
        if (index >= 0 && !resting && nextFarOff) {
            NSString *restID = [NSString stringWithFormat:@"%@-%ldr-%@", trackID, (long)index, look];
            aheadLines[restID] = lineAt(lines, index, YES, motion, sg_cover, style, composition);
        }
        @synchronized (sg_lock) {
            NSMutableSet *wanted = [NSMutableSet setWithArray:aheadLines.allKeys];
            [wanted addObject:keepShown ? sg_shownID : artworkID];
            sg_wanted = wanted;
        }
        if (!keepShown) drawAhead(artworkID, currentLine, YES);
        for (NSString *ahead in aheadLines) drawAhead(ahead, aheadLines[ahead], NO);
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (lockScreenMissedOffer(now)) {
            SGLog(@"lock lyrics: the lock screen did not ask for %@ in %.0f s, offered again", sg_shownID,
                  now - MAX(sg_offeredAt, sg_awayAt));
            sg_reoffers++;
            // Under new IDs: offered again under the same one, the lock screen took it for what it had.
            sg_generation++;
            clear();
            dispatch_async(dispatch_get_main_queue(), ^{ tick(); });
            return;
        }
        wakeAt(index + 1 < (NSInteger)lines.count ? lines[index + 1].start - position : NSIntegerMax);
        if (joinAt != NSIntegerMin) wakeAt(joinAt - position);
        if (keepShown) return;
        if ([artworkID isEqualToString:sg_shownID]) return;
        if (joinAt != NSIntegerMin && position < joinAt) return;
        // Wait until both the preview image and video clip are ready in cache before notifying SpringBoard,
        // so the lock screen switches clips synchronously in 0 ms without flashing the plain album cover.
        if (![sg_previews objectForKey:artworkID] || ![sg_clips objectForKey:artworkID]) return;
        if (![sg_shownID hasPrefix:trackID]) {
            SGLog(@"lock lyrics: lines offered for %@", trackID);
            if (!sg_previewAskedAt) sg_previewAskedAt = now;
            if (!sg_askedAt) sg_askedAt = now;
        }
        if (motion && ![sg_shownID hasSuffix:[@"-" stringByAppendingString:look]])
            SGLog(@"lock lyrics: lines over moving artwork %@", motion.lastPathComponent);
        setShown(artworkID);
        sg_offeredAt = now;
        sg_leadMeasured = NO;
        SGLockMotionShowPlain(NO);
        SGNowPlayingSetExtras(@"lyrics", @{MPNowPlayingInfoProperty3x4AnimatedArtwork:
                                               artworkFor(artworkID, currentLine)},
                              state.track.trackTitle);
    }
}

// Main thread, as everything the timer touches is.
static void setTicking(BOOL on) {
    if (on == (sg_timer != nil)) return;
    if (!on) {
        dispatch_source_cancel(sg_timer);
        sg_timer = nil;
        return;
    }
    // A strict GCD timer: the main run loop's timers are throttled while the screen is off, and the lines stood
    // still on a locked phone.
    sg_timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, DISPATCH_TIMER_STRICT, dispatch_get_main_queue());
    uint64_t every = (uint64_t)(kTick * NSEC_PER_SEC);
    dispatch_source_set_timer(sg_timer, dispatch_time(DISPATCH_TIME_NOW, every), every, 10 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(sg_timer, ^{
        static CFAbsoluteTime last;
        static int late;
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (last && now - last > 2 && late++ < 5) SGLog(@"%s: ticked %.1f s late", __FILE_NAME__, now - last - kTick);
        last = now;
        tick();
    });
    dispatch_resume(sg_timer);
}

@interface SGLyricsArtwork : NSObject <SGPlayerStateObserver>
@end

@implementation SGLyricsArtwork
// A paused player's line swaps to a freeze-frame at the exact paused word and phase; resuming continues from there.
- (void)playerStateDidChange:(SPTPlayerState *)state {
    SGLockArtwork choice = SGLockScreenEffectiveArtwork();
    BOOL on = SGLockScreenLyricsViewEnabled()
        && (choice == SGLockArtworkLyrics || (SGLockScreenCanvasLyricsEnabled() && SGLockArtworkHasMotion(choice)));
    setTicking(on && !state.isPaused);
    if (on) tick();
    else {
        clear();
        SGLockMotionShowPlain(NO);
    }
}
@end

%ctor {
    if (@available(iOS 26.0, *)) {
        sg_lock = [NSObject new];
        sg_queue = dispatch_queue_create("spotifyglass.lockscreen.lyrics", DISPATCH_QUEUE_SERIAL);
        sg_previewQueue = dispatch_queue_create("spotifyglass.lockscreen.lyrics.preview", DISPATCH_QUEUE_SERIAL);
        sg_aheadQueue = dispatch_queue_create("spotifyglass.lockscreen.lyrics.ahead", DISPATCH_QUEUE_SERIAL);
        sg_previews = [NSCache new];
        sg_clips = [NSCache new];
        sg_clips.countLimit = 8;
        sg_preparing = [NSMutableSet set];
        sg_failedMotion = [NSMutableSet set];
        sg_clipStarts = [NSMutableDictionary dictionary];
        sg_previews.countLimit = 8;
        static SGLyricsArtwork *observer;
        observer = [SGLyricsArtwork new];
        SGAddPlayerStateObserver(observer);
        // Heard on the writing thread and handed to main without waiting (AGENTS.md).
        static SGLockArtwork choice;
        static BOOL canvasLyrics;
        static BOOL lyricsView;
        static NSInteger lyricsStyle, lyricsLook;
        choice = SGLockScreenEffectiveArtwork();
        canvasLyrics = SGLockScreenCanvasLyricsEnabled();
        lyricsView = SGLockScreenLyricsViewEnabled();
        lyricsStyle = SGInt(SGKeyLockScreenLyricsStyle, SGLyricsClipAnimated);
        lyricsLook = SGInt(SGKeyLockScreenLyricsLook, SGLyricsClipWords);
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                BOOL enabled = SGLockScreenCanvasLyricsEnabled();
                BOOL viewEnabled = SGLockScreenLyricsViewEnabled();
                NSInteger style = SGInt(SGKeyLockScreenLyricsStyle, SGLyricsClipAnimated);
                NSInteger look = SGInt(SGKeyLockScreenLyricsLook, SGLyricsClipWords);
                if (SGLockScreenEffectiveArtwork() == choice && enabled == canvasLyrics && viewEnabled == lyricsView
                    && style == lyricsStyle && look == lyricsLook) return;
                choice = SGLockScreenEffectiveArtwork();
                canvasLyrics = enabled;
                lyricsView = viewEnabled;
                lyricsStyle = style;
                lyricsLook = look;
                SGLog(@"lock lyrics: artwork mode, lyrics look or overlay changed");
                [observer playerStateDidChange:SGPlayerState()];
            });
        }];
        // The screen going off and on (screenDark): on again, the lyrics are put right at once rather than at the next
        // tick. Logged, so the phone's log shows the screen's moments beside the passages drawn after them.
        notify_register_dispatch(SG_SCREEN_BLANKED_NOTICE, &sg_screenToken, dispatch_get_main_queue(), ^(int token) {
            uint64_t state = 0;
            notify_get_state(token, &state);
            static NSUInteger told;
            if (told++ < 40) SGLog(@"lock lyrics: the screen went %@", state ? @"off" : @"on");
            tick();
        });
        SGLog(@"lock lyrics: watching the screen go off and on: %@", sg_screenToken >= 0 ? @"yes" : @"no");
        // Leaving Spotify (locking the phone) is when the lock screen first can ask: the wait for its ask starts then.
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil
                                                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            sg_awayAt = CFAbsoluteTimeGetCurrent();
            sg_reoffers = 0;
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:SGNotificationLockScreenEffectiveArtworkChanged
                                                        object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *note) {
            [observer playerStateDidChange:SGPlayerState()];
        }];
        BOOL lyricsOn = lyricsView && (choice == SGLockArtworkLyrics || (canvasLyrics && SGLockArtworkHasMotion(choice)));
        SGLog(@"lock lyrics: %@, the lock screen takes %@", lyricsOn ? @"on" : @"off",
              MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys);
    }
}
