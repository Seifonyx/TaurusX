// The lock screen's lyrics as passages (Shared/LockScreenLyrics/SGLyricsPassage.m), checked for what the lock screen
// shows:
//   - where the song is: the line at the anchor, the scroll to the next one (starting a moment before it is sung), a
//     long break moving on to the next line unlit, and the words filling as they are sung;
//   - the stack's place: the line being sung settles at the anchor, the next one coming up from below;
//   - where a passage ends: at a line's start at least so far on, never past the most;
//   - the movie written: as long as asked, the frames planned (the fill's and the scroll's) and no more, a few MB;
//   - the look, the Lyrics page's: words lit white only once sung, the cover's colours held dark, bold type, blur growing
//     with the distance from the sung line;
//   - lyrics saved for offline (Shared/Lyrics/LyricsDownloadCore.m): which contexts, their Web API pages, and the
//     songs read from each kind of answer.
// The end photo is a frame on a mock of the lock screen: the clip across the screen, its middle at 0.4 of the height,
// under the clock and over the player's controls, as iOS 26 shows it.
// The log ends with "lockpassage checks: n of n right -- PASS".
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import "SGLyricsPassage.h"
#import "Shared/Lyrics/LyricsDownload.h"

static NSUInteger sg_checks, sg_failures;

static void check(NSString *name, BOOL right, NSString *detail) {
    sg_checks++;
    if (!right) sg_failures++;
    NSLog(@"[harness] check %lu %@: %@ -- %@", (unsigned long)sg_checks, name, detail, right ? @"ok" : @"WRONG");
    if (!right) NSLog(@"[harness] error: check %lu %@: %@", (unsigned long)sg_checks, name, detail);
}

static SGLyricsPassageLine *line(NSString *text, double start, double end) {
    SGLyricsPassageLine *made = [SGLyricsPassageLine new];
    made.text = text;
    made.start = start;
    made.end = end;
    return made;
}

static NSArray<SGLyricsPassageLine *> *song(void) {
    SGLyricsPassageLine *first = line(@"We drove out past the city lights", 10.0, 12.6);
    // Timed words, as Spotify's syllable-synced lyrics give them.
    NSArray *spans = @[@[@0, @2, @0.0, @0.3], @[@3, @5, @0.3, @0.7], @[@9, @3, @0.7, @1.0], @[@13, @4, @1.0, @1.4],
                       @[@18, @3, @1.4, @1.7], @[@22, @4, @1.7, @2.1], @[@27, @6, @2.1, @2.6]];
    NSMutableData *words = [NSMutableData data];
    for (NSArray *span in spans) {
        SGLyricsClipWord word = {[span[0] unsignedIntegerValue], [span[1] unsignedIntegerValue], [span[2] doubleValue], [span[3] doubleValue]};
        [words appendBytes:&word length:sizeof(word)];
    }
    first.words = words;
    return @[first,
             line(@"Hold the light", 13.0, 14.6),
             line(@"Every window turning gold", 15.0, 17.4),
             line(@"Till the morning finds us here", 17.8, 20.4),
             line(@"Say it slow", 21.0, 22.2),
             line(@"Say it like you mean it", 22.6, 24.8),
             // After a break of 15 s: the focus moves on 3 s after the last line ends.
             line(@"One more time", 40.0, 41.5)];
}

// A cover: warm and busy, with a light patch, to show the veil keeps the words readable.
static CGImageRef newCover(BOOL white) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, 600, 600, 8, 0, space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    if (white) {
        CGContextSetRGBFillColor(context, 1, 1, 1, 1);
        CGContextFillRect(context, CGRectMake(0, 0, 600, 600));
    } else {
        CGFloat colors[] = {0.95, 0.55, 0.25, 1, 0.55, 0.12, 0.30, 1, 0.12, 0.18, 0.45, 1};
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space, colors, NULL, 3);
        CGContextDrawLinearGradient(context, gradient, CGPointMake(0, 600), CGPointMake(600, 0), 0);
        CGGradientRelease(gradient);
        CGContextSetRGBFillColor(context, 1, 0.92, 0.75, 1);
        CGContextFillEllipseInRect(context, CGRectMake(330, 340, 190, 190));
    }
    CGImageRef cover = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return cover;
}

// RGBA bytes of an image, top row first.
static NSData *pixelsOf(CGImageRef image) {
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    NSMutableData *bytes = [NSMutableData dataWithLength:width * height * 4];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(bytes.mutableBytes, width, height, 8, width * 4, space,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return bytes;
}

// Pixels near white in the rows from `top` to `bottom` (top-down).
static NSUInteger brightIn(CGImageRef image, CGFloat top, CGFloat bottom) {
    NSData *data = pixelsOf(image);
    const uint8_t *bytes = data.bytes;
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    NSUInteger count = 0;
    for (size_t y = (size_t)MAX(top, 0); y < (size_t)MIN(bottom, height); y++) {
        for (size_t x = 0; x < width; x++) {
            const uint8_t *p = bytes + (y * width + x) * 4;
            if (p[0] > 232 && p[1] > 232 && p[2] > 232) count++;
        }
    }
    return count;
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate {
    SGLyricsPassage *_passage;
    CGImageRef _backdrop;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];

    // The passages' size on an iPhone 15 Pro: two thirds of its screen's width in pixels, 3:4 (LyricsArtwork.x).
    _passage = [[SGLyricsPassage alloc] initWithLines:song() size:CGSizeMake(784, 1040)];
    CGImageRef cover = newCover(NO);
    _backdrop = SGLyricsPassageBackdrop(cover, _passage.size);
    CGImageRelease(cover);

    [self checkTimeline];
    [self checkStack];
    [self checkEnds];
    [self checkMovie];
    [self checkLook];
    [self checkDownloadPages];
    [self checkDownloadTaps];
    [self checkDownloadedPages];
    [self checkSongNames];
    [self showLockScreenIn:root.view];
    NSLog(@"[harness] keep the screenshot");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSLog(@"[harness] lockpassage checks: %lu of %lu right -- %@", (unsigned long)(sg_checks - sg_failures),
              (unsigned long)sg_checks, sg_failures ? @"FAIL" : @"PASS");
    });
    return YES;
}

- (void)checkTimeline {
    SGLyricsPassageState before = [_passage stateAt:5], sung = [_passage stateAt:10.75], moving = [_passage stateAt:13.1],
                         still = [_passage stateAt:13.5], resting = [_passage stateAt:30], last = [_passage stateAt:40.2],
                         early = [_passage stateAt:12.85];
    BOOL right = before.focus == 0 && before.waiting && before.lit == 0
        && sung.focus == 0 && !sung.waiting && sung.lit == 3 && sung.fill > 0.1 && sung.fill < 0.25
        && early.focus == 1 && early.waiting && early.from == 0
        && moving.focus == 1 && moving.from == 0 && moving.scroll > 0 && moving.scroll < 1
        && still.focus == 1 && still.scroll == 1
        && resting.focus == 6 && resting.waiting && resting.lit == 0
        && last.focus == 6 && !last.waiting && last.lit == 1;
    check(@"where the song is", right,
          [NSString stringWithFormat:@"5 s: line %ld waiting %d; 10.75 s: line %ld, %lu words started, the last %.2f filled; "
                                     @"12.85 s (before line 1): line %ld waiting %d; 13.1 s: %ld to %ld, %.2f through; "
                                     @"13.5 s: %.2f; 30 s: line %ld waiting %d; 40.2 s: line %ld, %lu lit",
           (long)before.focus, before.waiting, (long)sung.focus, (unsigned long)sung.lit, sung.fill, (long)early.focus, early.waiting,
           (long)moving.from, (long)moving.focus,
           moving.scroll, still.scroll, (long)resting.focus, resting.waiting, (long)last.focus, (unsigned long)last.lit]);
}

- (void)checkStack {
    CGFloat anchor = round(_passage.size.height * SGLyricsPassageAnchor);
    CGFloat atStart = [_passage topOfLine:1 at:13.0], during = [_passage topOfLine:1 at:13.12], settled = [_passage topOfLine:1 at:13.6];
    CGFloat sungAbove = [_passage topOfLine:0 at:13.6], nextBelow = [_passage topOfLine:2 at:13.6];
    BOOL right = atStart > during && during > settled && settled == anchor && sungAbove < anchor && nextBelow > anchor
        && [_passage topOfLine:0 at:11] == anchor;
    check(@"the stack's place", right,
          [NSString stringWithFormat:@"line 1 at %.0f, %.0f, %.0f px (anchor %.0f); line 0 above at %.0f, line 2 below at %.0f",
           atStart, during, settled, anchor, sungAbove, nextBelow]);
}

- (void)checkEnds {
    double a = [_passage endFrom:10 least:6 most:26], b = [_passage endFrom:22 least:6 most:26], c = [_passage endFrom:41 least:6 most:26],
           d = [_passage endFrom:0 least:6 most:8];
    // From 22 the first move 6 s on is the break's (27.8 s is 5.8 s on, too soon), so the next line's, at 40.
    // From 10, the first move 6 s on is to line 3, a moment (0.22 s) before its start at 17.8.
    BOOL right = fabs(a - 17.58) < 0.001 && b == 40 && c == 47 && d == 8;
    check(@"where a passage ends", right, [NSString stringWithFormat:@"from 10: %.1f, from 22: %.1f, from 41: %.1f, from 0 at most 8: %.1f", a, b, c, d]);
}

- (void)checkMovie {
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"passage.mov"]];
    NSArray<NSNumber *> *times = [_passage frameTimesFrom:10 to:21.8];
    BOOL written = SGLyricsPassageWrite(file, _passage, _backdrop, 10, 17.8, 4);
    SGLyricsPassageWriteStats stats = SGLyricsPassageLastWrite;
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:file options:nil];
    double seconds = CMTimeGetSeconds(asset.duration);
    // Frames are counted by the samples each buffer holds: the reader also hands out buffers that hold none (markers).
    NSUInteger read = 0, buffers = 0;
    AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    if (track) {
        AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:nil];
        AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:nil];
        if ([reader canAddOutput:output]) {
            [reader addOutput:output];
            [reader startReading];
            CMSampleBufferRef sample;
            while ((sample = [output copyNextSampleBuffer])) {
                buffers++;
                read += (NSUInteger)CMSampleBufferGetNumSamples(sample);
                CFRelease(sample);
            }
        }
    }
    unsigned long long bytes = [[NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil] fileSize];
    // The fill at 20 frames a second and the moves at 30, as smooth as a clip of a few MB a passage allows.
    BOOL right = written && fabs(seconds - 11.8) < 0.05 && read == stats.frames && read == times.count && read > 200 && read < 480
        && bytes < 20e6;
    check(@"the movie written", right,
          [NSString stringWithFormat:@"%.2f s long, %lu frames read (%lu buffers), %lu written, %lu planned, %.0f ms to write, %.1f MB%@",
           seconds, (unsigned long)read, (unsigned long)buffers, (unsigned long)stats.frames, (unsigned long)times.count, stats.seconds * 1000, bytes / 1e6,
           stats.failed ? [NSString stringWithFormat:@"; failed: %s", stats.failed] : @""]);
}

- (void)checkLook {
    // "One more time": waiting through the break, half sung, then all sung.
    CGFloat top = [_passage topOfLine:6 at:30], bottom = top + _passage.fontSize * 1.3;
    CGImageRef waiting = SGLyricsPassageFrame(_passage, _backdrop, 30);
    CGImageRef half = SGLyricsPassageFrame(_passage, _backdrop, 40.6);
    CGImageRef sung = SGLyricsPassageFrame(_passage, _backdrop, 41.45);
    NSUInteger none = brightIn(waiting, top, bottom), some = brightIn(half, top, bottom), all = brightIn(sung, top, bottom);
    CGImageRelease(waiting);
    CGImageRelease(half);
    CGImageRelease(sung);
    check(@"words lit only once sung", none < 20 && some > 200 && all > some * 1.2,
          [NSString stringWithFormat:@"near-white pixels in the line: %lu waiting, %lu half sung, %lu sung", (unsigned long)none,
           (unsigned long)some, (unsigned long)all]);

    // The page's field: a white cover held dark under the words (its light capped as the page's is), and a coloured
    // one keeping its colour, not greyed under a veil.
    CGImageRef white = newCover(YES);
    CGImageRef held = SGLyricsPassageBackdrop(white, _passage.size);
    CGImageRelease(white);
    NSData *pixels = pixelsOf(held);
    size_t under = ((size_t)(_passage.size.height * SGLyricsPassageAnchor) * (size_t)_passage.size.width + (size_t)_passage.size.width / 2) * 4;
    const uint8_t *middle = (const uint8_t *)pixels.bytes + under;
    CGImageRelease(held);
    NSData *warm = pixelsOf(_backdrop);
    const uint8_t *tinted = (const uint8_t *)warm.bytes + under;
    int spread = MAX(MAX(tinted[0], tinted[1]), tinted[2]) - MIN(MIN(tinted[0], tinted[1]), tinted[2]);
    check(@"the cover's colours held dark, as the Lyrics page's", MAX(MAX(middle[0], middle[1]), middle[2]) < 100 && spread > 12
          && MAX(MAX(tinted[0], tinted[1]), tinted[2]) < 120,
          [NSString stringWithFormat:@"white cover under the line: rgb %d %d %d; warm cover: rgb %d %d %d", middle[0], middle[1], middle[2],
           tinted[0], tinted[1], tinted[2]]);

    // The page's type: bold, not the semibold the lock screen had.
    CGFloat weight = SGLyricsPassageFontWeight(_passage.fontSize);
    check(@"bold lines, as the Lyrics page's", weight > 0.35, [NSString stringWithFormat:@"weight %.2f (bold 0.40)", weight]);

    // Blur that grows with the distance from the sung line, as the page's: at 13.75 s line 1 is sung, line 2 is one
    // away and line 3 two. Sharpness is how steep the letters' edges are: the mean of a line's steepest pixel-to-pixel
    // changes over its brightest pixel, on black. (Over all its pixels, the sung line's soft glow read as blur.)
    double sharpFocus = [self sharpnessOfLine:1 at:13.75], sharpNear = [self sharpnessOfLine:2 at:13.75], sharpFar = [self sharpnessOfLine:3 at:13.75];
    check(@"lines blur more the further they are from the sung one",
          sharpFar > 0 && sharpFocus > sharpNear * 1.2 && sharpNear > sharpFar * 1.1,
          [NSString stringWithFormat:@"edge steepness: sung %.3f, one away %.3f, two away %.3f", sharpFocus, sharpNear, sharpFar]);
}

- (double)sharpnessOfLine:(NSInteger)index at:(double)t {
    CGImageRef frame = SGLyricsPassageFrame(_passage, NULL, t);
    NSData *data = pixelsOf(frame);
    size_t width = CGImageGetWidth(frame), height = CGImageGetHeight(frame);
    CGImageRelease(frame);
    const uint8_t *bytes = data.bytes;
    CGFloat top = [_passage topOfLine:index at:t];
    if (top < 0 || top + _passage.fontSize * 1.2 > height) return 0;   // off the frame
    NSMutableArray<NSNumber *> *changes = [NSMutableArray array];
    int brightest = 0;
    for (size_t y = (size_t)top; y < (size_t)(top + _passage.fontSize * 1.2); y++) {
        for (size_t x = 0; x + 1 < width; x++) {
            const uint8_t *p = bytes + (y * width + x) * 4;
            int change = abs((int)p[5] - (int)p[1]);
            if (change) [changes addObject:@(change)];
            brightest = MAX(brightest, p[1]);
        }
    }
    if (changes.count < 50 || !brightest) return 0;
    [changes sortUsingSelector:@selector(compare:)];
    NSUInteger take = MAX(changes.count / 100, (NSUInteger)20);
    double sum = 0;
    for (NSUInteger i = changes.count - take; i < changes.count; i++) sum += changes[i].doubleValue;
    return sum / take / brightest;
}

- (void)checkSongNames {
    // The Saved lyrics list names each song from the answers read: a playlist's page and /v1/tracks?ids=.
    NSDictionary *page = SGLyricsDownloadNamesIn(@{@"items": @[
        @{@"track": @{@"id": @"t1", @"name": @"Hold the Light", @"artists": @[@{@"name": @"Night Drive"}, @{@"name": @"Ana"}]}},
        @{@"item": @{@"id": @"t2", @"name": @"Say It Slow", @"artists": @[]}},
        @{@"track": [NSNull null]}, @{@"track": @{@"id": @"t3"}}]});
    NSDictionary *tracks = SGLyricsDownloadNamesIn(@{@"tracks": @[@{@"id": @"t4", @"name": @"One More Time", @"artists": @[@{@"name": @"Lune"}]}, [NSNull null]]});
    BOOL right = page.count == 2 && [page[@"t1"] isEqualToArray:@[@"Hold the Light", @"Night Drive, Ana"]]
        && [page[@"t2"] isEqualToArray:@[@"Say It Slow", @""]]
        && tracks.count == 1 && [tracks[@"t4"] isEqualToArray:@[@"One More Time", @"Lune"]];
    check(@"saved songs are named", right, [NSString stringWithFormat:@"page %@, tracks %@", page, tracks]);
}

- (void)checkDownloadedPages {
    // A page that shows the button as Downloaded (from before) catches up its lyrics, twice a day at most.
    NSString *done = @"DownloadButton.Granular.Downloaded";
    NSDate *now = [NSDate dateWithTimeIntervalSince1970:1800000000];
    BOOL pages = [SGLyricsDownloadContextShown(done, @"spotify:playlist:PL1") isEqualToString:@"spotify:playlist:PL1"]
        && [SGLyricsDownloadContextShown(done, @"spotify:collection") isEqualToString:@"spotify:collection:tracks"]
        && !SGLyricsDownloadContextShown(@"DownloadButton.Granular.None", @"spotify:playlist:PL1")
        && !SGLyricsDownloadContextShown(@"DownloadButton.Granular.Downloading", @"spotify:album:AL1")
        && !SGLyricsDownloadContextShown(done, @"spotify:collection:podcasts:episodes")
        && !SGLyricsDownloadContextShown(done, @"spotify:artist:0OdUWJ0sBjDrqHygGUXeCF");
    BOOL due = SGLyricsDownloadDue(nil, now) && !SGLyricsDownloadDue([now dateByAddingTimeInterval:-3600], now)
        && SGLyricsDownloadDue([now dateByAddingTimeInterval:-13 * 3600], now) && SGLyricsDownloadDue([now dateByAddingTimeInterval:600], now);
    check(@"a downloaded page saves its missing lyrics, twice a day at most", pages && due,
          [NSString stringWithFormat:@"pages %d (Downloaded playlist gives %@), due %d (1 h ago %d, 13 h ago %d)", pages,
           SGLyricsDownloadContextShown(done, @"spotify:playlist:PL1"), due,
           SGLyricsDownloadDue([now dateByAddingTimeInterval:-3600], now), SGLyricsDownloadDue([now dateByAddingTimeInterval:-13 * 3600], now)]);
}

- (void)checkDownloadTaps {
    // A tap on Spotify's Download button saves the page's lyrics only when it starts a download, on a playlist, album
    // or Liked Songs; removing a download, an artist's page or Your Episodes saves nothing.
    NSString *none = @"DownloadButton.Granular.None";
    BOOL right = [SGLyricsDownloadContextForTap(none, @"spotify:playlist:PL1") isEqualToString:@"spotify:playlist:PL1"]
        && [SGLyricsDownloadContextForTap(@"DownloadButton.Granular.Error", @"spotify:album:AL1") isEqualToString:@"spotify:album:AL1"]
        && [SGLyricsDownloadContextForTap(none, @"spotify:collection") isEqualToString:@"spotify:collection:tracks"]
        && [SGLyricsDownloadContextForTap(none, @"spotify:user:someone:collection") isEqualToString:@"spotify:collection:tracks"]
        && !SGLyricsDownloadContextForTap(@"DownloadButton.Granular.Downloaded", @"spotify:playlist:PL1")
        && !SGLyricsDownloadContextForTap(@"DownloadButton.Granular.Downloading", @"spotify:playlist:PL1")
        && !SGLyricsDownloadContextForTap(@"DownloadButton.Granular.Waiting", @"spotify:album:AL1")
        && !SGLyricsDownloadContextForTap(none, @"spotify:collection:podcasts:episodes")
        && !SGLyricsDownloadContextForTap(none, @"spotify:artist:0OdUWJ0sBjDrqHygGUXeCF")
        && !SGLyricsDownloadContextForTap(none, nil)
        && !SGLyricsDownloadContextForTap(@"Components.UI.AddToButton", @"spotify:playlist:PL1");
    check(@"Spotify's Download saves lyrics only when it starts one", right,
          [NSString stringWithFormat:@"None on a playlist gives %@, Downloaded gives %@, Your Episodes gives %@",
           SGLyricsDownloadContextForTap(none, @"spotify:playlist:PL1"),
           SGLyricsDownloadContextForTap(@"DownloadButton.Granular.Downloaded", @"spotify:playlist:PL1"),
           SGLyricsDownloadContextForTap(none, @"spotify:collection:podcasts:episodes")]);
}

- (void)checkDownloadPages {
    BOOL kinds = [SGLyricsDownloadKind(@"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M") isEqualToString:@"Playlist"]
        && [SGLyricsDownloadKind(@"spotify:album:4aawyAB9vmqN3uQ7FjRGTy") isEqualToString:@"Album"]
        && [SGLyricsDownloadKind(@"spotify:user:someone:collection") isEqualToString:@"Liked Songs"]
        && [SGLyricsDownloadKind(@"spotify:collection:tracks") isEqualToString:@"Liked Songs"]
        && !SGLyricsDownloadKind(@"spotify:artist:0OdUWJ0sBjDrqHygGUXeCF") && !SGLyricsDownloadKind(nil);
    BOOL pages = [SGLyricsDownloadFirstPage(@"spotify:playlist:PL1") isEqualToString:@"https://api.spotify.com/v1/playlists/PL1/items?limit=100"]
        && [SGLyricsDownloadFirstPage(@"spotify:album:AL1") isEqualToString:@"https://api.spotify.com/v1/albums/AL1/tracks?limit=50"]
        && [SGLyricsDownloadFirstPage(@"spotify:collection:tracks") isEqualToString:@"https://api.spotify.com/v1/me/tracks?limit=50"];
    NSString *next = nil, *albumNext = @"x";
    NSArray *playlist = SGLyricsDownloadTrackIDsIn(@{
        @"items": @[@{@"track": @{@"id": @"t1", @"type": @"track"}},
                    @{@"track": @{@"id": @"e1", @"type": @"episode"}},
                    @{@"item": @{@"id": @"t2", @"type": @"track"}},
                    @{@"track": @{@"id": @"t1", @"type": @"track"}},
                    @{@"track": @{@"id": @"loc", @"type": @"track", @"is_local": @YES}},
                    @{@"track": [NSNull null]}],
        @"next": @"https://api.spotify.com/v1/playlists/PL1/items?offset=100&limit=100"}, &next);
    NSArray *album = SGLyricsDownloadTrackIDsIn(@{@"items": @[@{@"id": @"a1", @"type": @"track"}, @{@"id": @"a2"}], @"next": [NSNull null]}, &albumNext);
    BOOL songs = [playlist isEqualToArray:@[@"t1", @"t2"]] && [next hasSuffix:@"offset=100&limit=100"]
        && [album isEqualToArray:@[@"a1", @"a2"]] && albumNext == nil;
    check(@"lyrics saved for a playlist, album or Liked Songs", kinds && pages && songs,
          [NSString stringWithFormat:@"kinds %d, pages %d; playlist %@ then %@; album %@", kinds, pages,
           [playlist componentsJoinedByString:@","], next.lastPathComponent, [album componentsJoinedByString:@","]]);
}

// The lock screen as iOS 26 lays it out: the clip at the screen's width, its middle at 0.4 of the height, the clock
// above and the player's controls from 0.63 down.
- (void)showLockScreenIn:(UIView *)page {
    CGSize screen = page.bounds.size;
    CGImageRef frame = SGLyricsPassageFrame(_passage, _backdrop, 13.75);
    UIImageView *clip = [[UIImageView alloc] initWithImage:[UIImage imageWithCGImage:frame]];
    CGImageRelease(frame);
    CGFloat height = screen.width * 4 / 3;
    clip.frame = CGRectMake(0, screen.height * 0.4 - height / 2, screen.width, height);
    [page addSubview:clip];
    UIView *below = [[UIView alloc] initWithFrame:CGRectMake(0, CGRectGetMaxY(clip.frame), screen.width, screen.height - CGRectGetMaxY(clip.frame))];
    below.backgroundColor = UIColor.blackColor;
    [page addSubview:below];

    UILabel *date = [UILabel new];
    date.text = @"Friday 4 December";
    date.font = [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold];
    date.textColor = [UIColor colorWithWhite:1 alpha:0.85];
    date.textAlignment = NSTextAlignmentCenter;
    date.frame = CGRectMake(0, screen.height * 0.07, screen.width, 24);
    [page addSubview:date];
    UILabel *clock = [UILabel new];
    clock.text = @"9:41";
    clock.font = [UIFont systemFontOfSize:86 weight:UIFontWeightBold];
    clock.textColor = [UIColor colorWithWhite:1 alpha:0.92];
    clock.textAlignment = NSTextAlignmentCenter;
    clock.frame = CGRectMake(0, screen.height * 0.07 + 22, screen.width, 96);
    [page addSubview:clock];

    UIView *controls = [[UIView alloc] initWithFrame:CGRectMake(14, screen.height * 0.63, screen.width - 28, screen.height * 0.25)];
    controls.backgroundColor = [UIColor colorWithWhite:0.14 alpha:0.55];
    controls.layer.cornerRadius = 30;
    controls.layer.cornerCurve = kCACornerCurveContinuous;
    [page addSubview:controls];
    UILabel *title = [UILabel new];
    title.text = @"Hold the Light";
    title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    title.textColor = UIColor.whiteColor;
    title.frame = CGRectMake(20, 18, controls.bounds.size.width - 40, 22);
    [controls addSubview:title];
    UILabel *artist = [UILabel new];
    artist.text = @"Night Drive";
    artist.font = [UIFont systemFontOfSize:15];
    artist.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    artist.frame = CGRectMake(20, 40, controls.bounds.size.width - 40, 20);
    [controls addSubview:artist];
    UIView *track = [[UIView alloc] initWithFrame:CGRectMake(20, 76, controls.bounds.size.width - 40, 5)];
    track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.25];
    track.layer.cornerRadius = 2.5;
    [controls addSubview:track];
    UIView *played = [[UIView alloc] initWithFrame:CGRectMake(0, 0, track.bounds.size.width * 0.32, 5)];
    played.backgroundColor = [UIColor colorWithWhite:1 alpha:0.8];
    played.layer.cornerRadius = 2.5;
    [track addSubview:played];
    NSArray *symbols = @[@"backward.fill", @"pause.fill", @"forward.fill"];
    for (NSUInteger i = 0; i < symbols.count; i++) {
        UIImageView *button = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbols[i]
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:i == 1 ? 34 : 26]]];
        button.tintColor = UIColor.whiteColor;
        button.center = CGPointMake(controls.bounds.size.width * (0.27 + 0.23 * i), 128);
        [controls addSubview:button];
    }
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
