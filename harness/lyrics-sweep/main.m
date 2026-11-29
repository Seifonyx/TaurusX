// Renders a lock screen sweep the way a locked phone makes it (SGLyricsClipWriteSweep: JPEG frames, no encoder),
// reads the movie back with AVFoundation the way the lock screen does, and saves frames across the line as PNGs in
// build/, with how long it took. Run by run.sh, on the Mac.
#import <AppKit/AppKit.h>
#import "../../tweak/Sources/Shared/LockScreenLyrics/SGLyricsClip.m"

static void save(CGImageRef image, NSString *path) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:image];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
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
        SGLyricsClipKaraokeSpec spec = {
            .previous = @"Every light in the city is calling", .line = line, .next = @"Tell me that you missed me",
            .words = words, .wordCount = pieces.count, .sungDuration = t, .clipDuration = t + 0.8, .songTime = 42,
        };
        NSURL *file = [NSURL fileURLWithPath:[out stringByAppendingPathComponent:@"sweep.mov"]];
        CFAbsoluteTime started = CFAbsoluteTimeGetCurrent();
        BOOL ok = SGLyricsClipWriteSweep(file, backdrop, size, SGLyricsClipAnimated, SGLyricsClipWords, spec);
        double took = CFAbsoluteTimeGetCurrent() - started;
        NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil];
        printf("%s sweep written in %.2f s, %.1f MB, %.0fx%.0f, line sung over %.1f s\n", ok ? "PASS" : "FAIL", took,
               [attributes fileSize] / 1e6, size.width, size.height, t);
        if (!ok) return 1;

        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:file options:nil];
        AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
        generator.requestedTimeToleranceBefore = kCMTimeZero;
        generator.requestedTimeToleranceAfter = kCMTimeZero;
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
        printf("PASS %d frames read back from the movie\n", saved);
        // The old look, for comparison: the preview drawing at the same moments.
        for (int i = 0; i < 3; i++) {
            SGLyricsClipKaraokeSpec now = spec;
            now.elapsedInLine = t * (i + 1) / 4;
            CGImageRef old = SGLyricsClipKaraokeFrame(backdrop, cover, size, SGLyricsClipAnimated, SGLyricsClipWords, now);
            save(old, [out stringByAppendingPathComponent:[NSString stringWithFormat:@"old-%d.png", i]]);
            CGImageRelease(old);
        }
        free(words);
        CGImageRelease(backdrop);
        CGImageRelease(cover);
    }
    return 0;
}
