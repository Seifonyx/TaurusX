// Renders a lock screen sweep the way a locked phone makes it (SGLyricsClipWriteSweep: JPEG frames, no encoder),
// reads the movie back with AVFoundation the way the lock screen does, saves frames across the line as PNGs in
// build/, and checks it. Run by run.sh, on the Mac; exits 1 on a failed check.
//   1 size: the line set across most of the screen's width (the lock screen shows the 3:4 clip at full width) and
//     large, as Apple Music's lyrics are, not about 16 pt in the middle half
//   2 smooth: at least 24 distinct frames a second while the line is sung (on a Mac slower than the reference, as
//     many fewer as it is slower)
//   3 keeps up: with every frame made three times as slow (a locked phone is several times slower than this Mac),
//     still written in well under the time the line takes to sing, so the next lines are ready before they are sung;
//     the writer spaces its frames out rather than fall behind
//   4 on time: the lit share of the line grows word by word with the timings, and is all lit once the line is sung
#import <AppKit/AppKit.h>
#import "../../tweak/Sources/Shared/LockScreenLyrics/SGLyricsClip.m"

static int failures = 0;
// The longest a sweep may take to write, as a share of the time its line takes to sing, on the Mac that runs this.
static const double kHarnessQuickest = 0.6;
// A frame's JPEG on the CI Macs these checks were set on (6 to 8.5 ms). GitHub's Macs differ by more than twice: on a
// slower one the writer rightly spaces its frames out further, so "24 frames a second" and "three times slower" are
// taken against this Mac's speed, measured by the writer's own JPEG time, which no change to the drawing touches.
static const double kReferenceJPEG = 0.0075;

static void check(int n, NSString *what, BOOL ok, NSString *detail) {
    if (!ok) failures++;
    printf("check %d %s: %s -- %s\n", n, what.UTF8String, detail.UTF8String, ok ? "ok" : "WRONG");
}

static void save(CGImageRef image, NSString *path) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:image];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
}

// The share of the line's box (Core Graphics' bottom-up coordinates) that is near white.
static double litShare(CGImageRef image, CGRect box, CGSize size) {
    size_t w = (size_t)size.width, h = (size_t)size.height;
    uint8_t *pixels = calloc(w * h, 4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, w, h, 8, w * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextDrawImage(context, CGRectMake(0, 0, w, h), image);
    CGContextRelease(context);
    size_t lit = 0, all = 0;
    for (size_t y = (size_t)CGRectGetMinY(box); y < (size_t)CGRectGetMaxY(box) && y < h; y++) {
        size_t row = h - 1 - y;   // the bitmap's rows run top down
        for (size_t x = (size_t)CGRectGetMinX(box); x < (size_t)CGRectGetMaxX(box) && x < w; x++) {
            uint8_t *p = pixels + (row * w + x) * 4;
            all++;
            if (p[0] > 225 && p[1] > 225 && p[2] > 225) lit++;
        }
    }
    free(pixels);
    return all ? (double)lit / all : 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *out = argc > 1 ? @(argv[1]) : @"harness/lyrics-sweep/build";
        [NSFileManager.defaultManager createDirectoryAtPath:out withIntermediateDirectories:YES attributes:nil error:nil];
        // An iPhone 13 Pro's lyrics clip size (1170 points of width * 1.05).
        CGSize size = SGLyricsClipSize(1228);
        CGContextRef ctx = newContext(CGSizeMake(640, 640), NULL, 0);
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGFloat colors[] = {0.85, 0.25, 0.35, 1, 0.15, 0.2, 0.55, 1};
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space, colors, NULL, 2);
        CGContextDrawLinearGradient(ctx, gradient, CGPointZero, CGPointMake(640, 640), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
        CGContextSetRGBFillColor(ctx, 1, 0.8, 0.2, 1);
        CGContextFillEllipseInRect(ctx, CGRectMake(180, 180, 280, 280));
        CGImageRef cover = CGBitmapContextCreateImage(ctx);
        CGContextRelease(ctx);
        CGImageRef backdrop = SGLyricsClipBackdrop(cover, size);

        NSString *line = @"I been on the road for a minute, now I'm back home";
        NSArray<NSString *> *pieces = [line componentsSeparatedByString:@" "];
        SGLyricsClipWord *words = calloc(pieces.count, sizeof(SGLyricsClipWord));
        NSUInteger cursor = 0;
        double t = 0;
        for (NSUInteger i = 0; i < pieces.count; i++) {
            double length = 0.18 + 0.06 * (double)pieces[i].length;
            if (i + 1 == pieces.count) length = 1.6;   // a held note, to see it glow and settle
            words[i] = (SGLyricsClipWord){.location = cursor, .length = pieces[i].length, .start = t, .end = t + length};
            cursor += pieces[i].length + 1;
            t += length + 0.05;
        }
        NSString *previous = @"Every light in the city is calling", *next = @"Tell me that you missed me";
        SGLyricsClipKaraokeSpec spec = {
            .previous = previous, .line = line, .next = next,
            .words = words, .wordCount = pieces.count, .sungDuration = t, .clipDuration = t + 0.8, .songTime = 42,
        };

        // 1
        KaraokePlan plan = makeKaraokePlan(previous, line, next, size);
        double font = plan.activeFontSize / size.width, column = plan.lineBox.size.width / size.width;
        // On a 393 pt wide screen.
        check(1, @"size", font >= 0.07 && column >= 0.8,
              [NSString stringWithFormat:@"font %.3f of the width (about %.0f pt on the screen), column %.2f of the width; "
                                          "want 0.07+ and 0.8+", font, font * 393, column]);
        CGRect lineBox = plan.lineBox;
        freeKaraokePlan(plan);

        NSURL *file = [NSURL fileURLWithPath:[out stringByAppendingPathComponent:@"sweep.mov"]];
        CFAbsoluteTime started = CFAbsoluteTimeGetCurrent();
        BOOL ok = SGLyricsClipWriteSweep(file, backdrop, size, SGLyricsClipAnimated, SGLyricsClipWords, spec);
        double took = CFAbsoluteTimeGetCurrent() - started;
        NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil];
        printf("%s sweep written in %.2f s, %.1f MB, %.0fx%.0f, line sung over %.1f s\n", ok ? "PASS" : "FAIL", took,
               [attributes fileSize] / 1e6, size.width, size.height, t);
        if (!ok) return 1;
        printf("sweep: %lu frames drawn, %lu stored; drawing %.2f s, JPEG %.2f s\n", (unsigned long)SGLyricsClipLastSweep.drawn,
               (unsigned long)SGLyricsClipLastSweep.stored, SGLyricsClipLastSweep.drawSeconds, SGLyricsClipLastSweep.encodeSeconds);

        // How much slower than the reference this Mac is, at least 1.
        double jpeg = SGLyricsClipLastSweep.encodeSeconds / MAX(1.0, (double)SGLyricsClipLastSweep.stored);
        double machine = MAX(1.0, jpeg / kReferenceJPEG);
        double wantFPS = 24 / machine, slowdown = MAX(1.0, 3 / machine);
        printf("this Mac: %.1f ms a JPEG frame, %.2fx the reference; want %.1f frames a second, \"three times slower\" is x%.2f here\n",
               jpeg * 1000, machine, wantFPS, slowdown);

        // 2: distinct frames while the line is sung.
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:file options:nil];
        AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:nil];
        AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:nil];
        [reader addOutput:output];
        [reader startReading];
        NSUInteger sung = 0, all = 0;
        CMSampleBufferRef sample;
        while ((sample = [output copyNextSampleBuffer])) {
            if (CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample)) < t - 0.3) sung++;
            all++;
            CFRelease(sample);
        }
        double fps = sung / (t - 0.3);
        check(2, @"smooth", fps >= wantFPS, [NSString stringWithFormat:@"%.1f distinct frames a second while sung (%lu in all); want %.1f+",
                                                                        fps, (unsigned long)all, wantFPS]);

        // 3
        NSURL *slowFile = [NSURL fileURLWithPath:[out stringByAppendingPathComponent:@"sweep-slow.mov"]];
        SGLyricsClipSweepSlowdown = slowdown;
        CFAbsoluteTime slowFrom = CFAbsoluteTimeGetCurrent();
        BOOL slowOK = SGLyricsClipWriteSweep(slowFile, backdrop, size, SGLyricsClipAnimated, SGLyricsClipWords, spec);
        double slowTook = CFAbsoluteTimeGetCurrent() - slowFrom;
        SGLyricsClipSweepSlowdown = 1;
        printf("slow sweep: %lu frames drawn, %lu stored; drawing %.2f s, JPEG %.2f s, all %.2f s\n",
               (unsigned long)SGLyricsClipLastSweep.drawn, (unsigned long)SGLyricsClipLastSweep.stored,
               SGLyricsClipLastSweep.drawSeconds, SGLyricsClipLastSweep.encodeSeconds, SGLyricsClipLastSweep.seconds);
        double share = slowTook / t;
        check(3, @"keeps up", slowOK && share <= kHarnessQuickest,
              [NSString stringWithFormat:@"at full speed %.2f s (%.0f%% of the %.1f s line); three times slower %.2f s, %.0f%%, "
                                          "%lu frames; want %.0f%% or less", took, took / t * 100, t, slowTook, share * 100,
                                          (unsigned long)SGLyricsClipLastSweep.stored, kHarnessQuickest * 100]);

        // 4: lit share at each word's end, and once the line is sung.
        AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
        generator.requestedTimeToleranceBefore = kCMTimeZero;
        generator.requestedTimeToleranceAfter = kCMTimeZero;
        NSMutableArray<NSString *> *shares = [NSMutableArray array];
        double last = -1, first = 0;
        BOOL rising = YES;
        for (NSUInteger i = 0; i <= pieces.count; i++) {
            double at = i == 0 ? 0.02 : words[i - 1].end + 0.05;
            CGImageRef frame = [generator copyCGImageAtTime:CMTimeMakeWithSeconds(at, 600) actualTime:NULL error:nil];
            if (!frame) {
                rising = NO;
                [shares addObject:@"none"];
                continue;
            }
            double lit = litShare(frame, lineBox, size);
            CGImageRelease(frame);
            if (i == 0) first = lit;
            if (lit + 0.002 < last) rising = NO;
            last = lit;
            [shares addObject:[NSString stringWithFormat:@"%.3f", lit]];
        }
        check(4, @"on time", rising && last > first + 0.05,
              [NSString stringWithFormat:@"lit share at each word's end: %@", [shares componentsJoinedByString:@" "]]);

        int saved = 0;
        for (double at = 0; at <= t + 0.7; at += t / 11) {
            NSError *error = nil;
            CGImageRef frame = [generator copyCGImageAtTime:CMTimeMakeWithSeconds(at, 600) actualTime:NULL error:&error];
            if (!frame) {
                printf("FAIL no frame at %.2f s: %s\n", at, error.localizedDescription.UTF8String);
                return 1;
            }
            save(frame, [out stringByAppendingPathComponent:[NSString stringWithFormat:@"sweep-%02d-%.2fs.png", saved++, at]]);
            CGImageRelease(frame);
        }
        printf("%d frames saved\n", saved);
        free(words);
        CGImageRelease(backdrop);
        CGImageRelease(cover);
    }
    printf("lyrics-sweep checks: %d of 4 right -- %s\n", 4 - failures, failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
