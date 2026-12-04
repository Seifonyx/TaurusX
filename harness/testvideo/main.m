// The test runner's videos (App/TestRunner/TestVideo.m): a screen recording the size of the phone's (1179 x 2556, 60
// frames a second, 3 s, a white bar sliding down a screen that changes colour every second) is written here, as iOS
// writes one, and shrunk as the owner's recordings are before they are sent. ReplayKit's capture and the photo picker
// need a person, so they are checked on the phone. Checks:
//   1 the shrunk video is the recording's length, every frame kept (60 a second), the long side 1280 and the short in
//     proportion, both even
//   2 it is a fraction of the recording's size, and within the size asked for
//   3 what it shows is the recording's: at 0.5 s, 1.5 s and 2.5 s the colour of that second, and the bar where it was
//   4 the screen is not being recorded here (nothing to wait for)
// The log ends with "testvideo checks: n of 4 right -- PASS".
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import "TestRunner.h"

static NSUInteger checks, failures;

static void check(BOOL right, NSString *what) {
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check %lu %@ -- %@", (unsigned long)checks, what, right ? @"ok" : @"WRONG");
}

static const size_t kWidth = 1179, kHeight = 2556;
static const int kFPS = 60;
static const double kSeconds = 3;
static const size_t kNoiseWidth = 240;

// The screen at frame n: the second's colour, and a white bar 200 px tall whose top slides from 0 down the screen.
static void colourOf(int second, uint8_t *r, uint8_t *g, uint8_t *b) {
    static const uint8_t colours[3][3] = {{200, 30, 30}, {30, 180, 40}, {40, 60, 210}};
    *r = colours[second % 3][0]; *g = colours[second % 3][1]; *b = colours[second % 3][2];
}

static size_t barTop(double t) {
    return (size_t)(t / kSeconds * (kHeight - 200));
}

static CVPixelBufferRef frameAt(int n, CVPixelBufferPoolRef pool) {
    CVPixelBufferRef buffer = NULL;
    CVPixelBufferPoolCreatePixelBuffer(NULL, pool, &buffer);
    CVPixelBufferLockBaseAddress(buffer, 0);
    uint8_t *base = CVPixelBufferGetBaseAddress(buffer);
    size_t row = CVPixelBufferGetBytesPerRow(buffer);
    double t = (double)n / kFPS;
    uint8_t r, g, b;
    colourOf((int)t, &r, &g, &b);
    size_t top = barTop(t);
    uint32_t seed = 2463534242u + (uint32_t)n * 7919u;
    for (size_t y = 0; y < kHeight; y++) {
        uint32_t *line = (uint32_t *)(base + y * row);
        BOOL bar = y >= top && y < top + 200;
        uint32_t pixel = bar ? 0xFFFFFFFF : (0xFF000000u | (uint32_t)r << 16 | (uint32_t)g << 8 | b);   // BGRA in memory
        for (size_t x = 0; x < kWidth; x++) line[x] = pixel;
        // Detail down the left edge, new every frame, as a real screen has: one flat colour squeezes to almost nothing
        // at any bit rate, so the recording came out as small as its shrunk copy. Kept away from the middle, where the
        // colours are read back.
        for (size_t x = 0; x < kNoiseWidth; x++) {
            seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5;
            line[x] = 0xFF000000u | (seed & 0x00FFFFFFu);
        }
    }
    CVPixelBufferUnlockBaseAddress(buffer, 0);
    return buffer;
}

// The phone's own screen recording, as big as iOS makes one: H.264 at full size, 12 Mbit/s.
static BOOL writeRecording(NSURL *url) {
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeQuickTimeMovie error:nil];
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264, AVVideoWidthKey: @(kWidth), AVVideoHeightKey: @(kHeight),
        AVVideoCompressionPropertiesKey: @{AVVideoAverageBitRateKey: @12000000}}];
    AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input
        sourcePixelBufferAttributes:@{(__bridge NSString *)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
                                      (__bridge NSString *)kCVPixelBufferWidthKey: @(kWidth), (__bridge NSString *)kCVPixelBufferHeightKey: @(kHeight)}];
    [writer addInput:input];
    if (![writer startWriting]) return NO;
    [writer startSessionAtSourceTime:kCMTimeZero];
    int frames = (int)(kSeconds * kFPS);
    for (int n = 0; n < frames; n++) {
        while (!input.readyForMoreMediaData) [NSThread sleepForTimeInterval:0.002];
        CVPixelBufferRef frame = frameAt(n, adaptor.pixelBufferPool);
        if (!frame) return NO;
        BOOL ok = [adaptor appendPixelBuffer:frame withPresentationTime:CMTimeMake(n, kFPS)];
        CVPixelBufferRelease(frame);
        if (!ok) return NO;
    }
    [input markAsFinished];
    [writer endSessionAtSourceTime:CMTimeMake(frames, kFPS)];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    return writer.status == AVAssetWriterStatusCompleted;
}

// The video's frames: how many, its size, and the pixel (r, g, b) at the middle of the screen and at the middle of the
// bar's expected place, at three moments.
static void readBack(NSURL *url, NSUInteger *frames, CGSize *size, double *seconds, NSMutableArray<NSString *> *looks, BOOL *looksRight) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    *size = track.naturalSize;
    *seconds = CMTimeGetSeconds(asset.duration);
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:nil];
    AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track
        outputSettings:@{(__bridge NSString *)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA)}];
    [reader addOutput:output];
    [reader startReading];
    NSArray<NSNumber *> *moments = @[@0.5, @1.5, @2.5];
    NSUInteger next = 0, count = 0;
    BOOL right = YES;
    CMSampleBufferRef sample;
    while ((sample = [output copyNextSampleBuffer])) {
        CVImageBufferRef image = CMSampleBufferGetImageBuffer(sample);
        double t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample));
        if (image) count++;
        if (image && next < moments.count && t >= moments[next].doubleValue - 0.001) {
            double at = moments[next].doubleValue;
            CVPixelBufferLockBaseAddress(image, kCVPixelBufferLock_ReadOnly);
            uint8_t *base = CVPixelBufferGetBaseAddress(image);
            size_t row = CVPixelBufferGetBytesPerRow(image), w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image);
            double scale = (double)h / kHeight;
            // Away from the bar: the second's colour. In the bar's middle: white.
            size_t top = barTop(t);
            size_t clearY = (size_t)((top > kHeight / 2 ? top / 2 : (top + 200 + kHeight) / 2) * scale);
            size_t barY = (size_t)((top + 100) * scale);
            uint8_t *clear = base + clearY * row + (w / 2) * 4, *bar = base + MIN(barY, h - 1) * row + (w / 2) * 4;
            uint8_t r, g, b;
            colourOf((int)at, &r, &g, &b);
            BOOL colour = abs(clear[2] - r) < 40 && abs(clear[1] - g) < 40 && abs(clear[0] - b) < 40;
            BOOL white = bar[0] > 200 && bar[1] > 200 && bar[2] > 200;
            if (!colour || !white) right = NO;
            [looks addObject:[NSString stringWithFormat:@"%.1f s: rgb %d %d %d (want %d %d %d), bar %d %d %d", at, clear[2], clear[1], clear[0],
                              r, g, b, bar[2], bar[1], bar[0]]];
            CVPixelBufferUnlockBaseAddress(image, kCVPixelBufferLock_ReadOnly);
            next++;
        }
        CFRelease(sample);
    }
    *frames = count;
    *looksRight = right && next == moments.count;
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    self.window.rootViewController.view.backgroundColor = UIColor.blackColor;
    [self.window makeKeyAndVisible];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ [self run]; });
    return YES;
}

- (void)run {
    NSURL *folder = [NSURL fileURLWithPath:NSTemporaryDirectory()];
    NSURL *recording = [folder URLByAppendingPathComponent:@"recording.mov"], *small = [folder URLByAppendingPathComponent:@"small.mp4"];
    CFAbsoluteTime began = CFAbsoluteTimeGetCurrent();
    BOOL written = writeRecording(recording);
    unsigned long long big = [NSFileManager.defaultManager attributesOfItemAtPath:recording.path error:nil].fileSize;
    NSLog(@"[harness] the recording: %@, %.1f MB in %.1f s", written ? @"written" : @"NOT written", big / 1048576.0,
          CFAbsoluteTimeGetCurrent() - began);
    began = CFAbsoluteTimeGetCurrent();
    double seconds = 0;
    unsigned long long atMost = 2ull * 1024 * 1024;
    BOOL shrunk = written && SGTestVideoShrink(recording, small, atMost, &seconds);
    unsigned long long bytes = [NSFileManager.defaultManager attributesOfItemAtPath:small.path error:nil].fileSize;
    NSLog(@"[harness] shrunk %@ in %.1f s: %.2f s, %.2f MB", shrunk ? @"yes" : @"NO", CFAbsoluteTimeGetCurrent() - began, seconds, bytes / 1048576.0);

    NSUInteger frames = 0;
    CGSize size = CGSizeZero;
    double length = 0;
    NSMutableArray<NSString *> *looks = [NSMutableArray array];
    BOOL looksRight = NO;
    if (shrunk) readBack(small, &frames, &size, &length, looks, &looksRight);
    double wantShort = 1280.0 * kWidth / kHeight;
    BOOL sized = size.height == 1280 && fabs(size.width - wantShort) <= 2 && (int)size.width % 2 == 0;
    check(shrunk && fabs(length - kSeconds) < 0.1 && frames >= kSeconds * kFPS - 2 && sized,
          [NSString stringWithFormat:@"the shrunk video: %.2f s, %lu frames, %.0f x %.0f", length, (unsigned long)frames, size.width, size.height]);
    check(shrunk && bytes > 0 && bytes < big / 2 && bytes <= atMost * 1.2,
          [NSString stringWithFormat:@"its size: %.2f MB from %.2f MB (asked for at most %.1f MB)", bytes / 1048576.0, big / 1048576.0,
           atMost / 1048576.0]);
    check(looksRight, [NSString stringWithFormat:@"it shows the recording: %@", [looks componentsJoinedByString:@"; "]]);
    __block BOOL captured = YES;
    dispatch_sync(dispatch_get_main_queue(), ^{ captured = SGTestVideoScreenCaptured(); });
    check(!captured, @"the screen is not being recorded here");
    NSLog(@"[harness] testvideo checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
