// A test run on video, in place of its pictures (asked for on 4 December: "replace the photos ... so you only work with
// screen recordings"). Two kinds, both written as small H.264 MP4s (the long side at most 1280 pixels) beside the run's
// results and sent with them:
//   - the app itself, the whole run, through ReplayKit's in-app capture (iOS asks the phone's owner once to allow it).
//     It sees only Spotify's own windows, and nothing while Spotify is in the background: the video holds its last
//     frame over the time away. When Spotify comes back the capture is started again.
//   - the owner's own screen recording (Control Center), which sees everything, the lock screen too: picked in the photo
//     picker (no access to the photo library is asked for; only the one picked is read), then shrunk.
#import <AVFoundation/AVFoundation.h>
#import <PhotosUI/PhotosUI.h>
#import <ReplayKit/ReplayKit.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "TestRunner.h"

static const CGFloat kLongSide = 1280;
static const NSInteger kLiveBitRate = 2500000;

#pragma mark - writing

// Frames in, an MP4 out, scaled down by the encoder. Live frames that come while the encoder is busy are dropped; a file
// being shrunk waits for it instead.
@interface SGTestVideoWriter : NSObject
@property (nonatomic, readonly) double seconds;
@property (nonatomic, readonly) NSString *path;
@property (nonatomic) CGAffineTransform transform;
- (instancetype)initWithURL:(NSURL *)url bitRate:(NSInteger)bitRate live:(BOOL)live;
- (BOOL)append:(CMSampleBufferRef)sample;
- (BOOL)finish;
@end

@implementation SGTestVideoWriter {
    NSURL *_url;
    NSInteger _bitRate;
    BOOL _live, _failed;
    AVAssetWriter *_writer;
    AVAssetWriterInput *_input;
    CMTime _first, _last;
}

- (instancetype)initWithURL:(NSURL *)url bitRate:(NSInteger)bitRate live:(BOOL)live {
    if ((self = [super init])) {
        _url = url;
        _bitRate = bitRate;
        _live = live;
        _transform = CGAffineTransformIdentity;
        _first = _last = kCMTimeInvalid;
    }
    return self;
}

- (NSString *)path {
    return _url.path;
}

- (double)seconds {
    @synchronized (self) {
        return CMTIME_IS_VALID(_first) && CMTIME_IS_VALID(_last) ? CMTimeGetSeconds(CMTimeSubtract(_last, _first)) : 0;
    }
}

// The size the frames are written at: the long side at most kLongSide, both sides even (H.264 wants them so).
static CGSize outputSize(size_t width, size_t height) {
    CGFloat scale = MIN(1, kLongSide / MAX(width, height));
    return CGSizeMake(MAX(2, floor(width * scale / 2) * 2), MAX(2, floor(height * scale / 2) * 2));
}

- (BOOL)start:(CMSampleBufferRef)sample {
    CVImageBufferRef image = CMSampleBufferGetImageBuffer(sample);
    if (!image) return NO;
    CGSize size = outputSize(CVPixelBufferGetWidth(image), CVPixelBufferGetHeight(image));
    [NSFileManager.defaultManager removeItemAtURL:_url error:nil];
    _writer = [AVAssetWriter assetWriterWithURL:_url fileType:AVFileTypeMPEG4 error:nil];
    _writer.shouldOptimizeForNetworkUse = YES;
    NSDictionary *settings = @{
        AVVideoCodecKey: AVVideoCodecTypeH264,
        AVVideoWidthKey: @(size.width),
        AVVideoHeightKey: @(size.height),
        AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
        AVVideoCompressionPropertiesKey: @{
            AVVideoAverageBitRateKey: @(_bitRate),
            AVVideoExpectedSourceFrameRateKey: @60,
            AVVideoMaxKeyFrameIntervalKey: @60,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        },
    };
    _input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:settings];
    _input.expectsMediaDataInRealTime = _live;
    _input.transform = _transform;
    if (!_writer || ![_writer canAddInput:_input]) return NO;
    [_writer addInput:_input];
    if (![_writer startWriting]) return NO;
    _first = CMSampleBufferGetPresentationTimeStamp(sample);
    [_writer startSessionAtSourceTime:_first];
    return YES;
}

- (BOOL)append:(CMSampleBufferRef)sample {
    @synchronized (self) {
        if (_failed || !CMSampleBufferIsValid(sample) || !CMSampleBufferGetImageBuffer(sample)) return NO;
        if (!_writer && ![self start:sample]) {
            _failed = YES;
            return NO;
        }
        CMTime at = CMSampleBufferGetPresentationTimeStamp(sample);
        if (CMTIME_IS_VALID(_last) && CMTimeCompare(at, _last) <= 0) return YES;
        if (_live) {
            if (!_input.readyForMoreMediaData) return YES;   // dropped: the next frame comes in a sixtieth of a second
        } else {
            CFAbsoluteTime giveUp = CFAbsoluteTimeGetCurrent() + 10;
            while (!_input.readyForMoreMediaData && _writer.status == AVAssetWriterStatusWriting && CFAbsoluteTimeGetCurrent() < giveUp)
                [NSThread sleepForTimeInterval:0.002];
        }
        if (_writer.status != AVAssetWriterStatusWriting || ![_input appendSampleBuffer:sample]) {
            _failed = YES;
            return NO;
        }
        _last = at;
        return YES;
    }
}

- (BOOL)finish {
    AVAssetWriter *writer;
    @synchronized (self) {
        writer = _writer;
        if (!writer || _failed || writer.status != AVAssetWriterStatusWriting) {
            if (writer.status == AVAssetWriterStatusWriting) [writer cancelWriting];
            return NO;
        }
        [_input markAsFinished];
        [writer endSessionAtSourceTime:_last];
    }
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)))) {
        [writer cancelWriting];
        return NO;
    }
    return writer.status == AVAssetWriterStatusCompleted;
}

@end

#pragma mark - the app, through ReplayKit

static SGTestVideoWriter *sg_live;
static CFTimeInterval sg_liveStarted = -1;   // CACurrentMediaTime of the video's first frame
static id sg_activeObserver;
static BOOL sg_livePaused;   // main queue

static void startCapture(void (^started)(NSError *error)) {
    RPScreenRecorder *recorder = RPScreenRecorder.sharedRecorder;
    recorder.microphoneEnabled = NO;
    [recorder startCaptureWithHandler:^(CMSampleBufferRef sample, RPSampleBufferType type, NSError *error) {
        if (error || type != RPSampleBufferTypeVideo) return;
        SGTestVideoWriter *writer = sg_live;
        if (!writer) return;
        BOOL first = writer.seconds == 0 && sg_liveStarted < 0;
        if ([writer append:sample] && first) sg_liveStarted = CACurrentMediaTime();
    } completionHandler:^(NSError *error) {
        if (started) started(error);
    }];
}

BOOL SGTestVideoStart(NSString *path, NSString **why) {
    if (sg_live) {
        if (why) *why = @"a video is being made already";
        return NO;
    }
    __block NSError *failed = nil;
    __block BOOL available = YES;
    dispatch_semaphore_t answered = dispatch_semaphore_create(0);
    sg_liveStarted = -1;
    sg_live = [[SGTestVideoWriter alloc] initWithURL:[NSURL fileURLWithPath:path] bitRate:kLiveBitRate live:YES];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!RPScreenRecorder.sharedRecorder.available) {
            available = NO;
            dispatch_semaphore_signal(answered);
            return;
        }
        startCapture(^(NSError *error) {
            failed = error;
            dispatch_semaphore_signal(answered);
        });
    });
    // iOS asks the owner first ("Allow screen recording?"): a minute to answer.
    if (dispatch_semaphore_wait(answered, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(60 * NSEC_PER_SEC)))) {
        failed = [NSError errorWithDomain:@"SGTestVideo" code:1 userInfo:@{NSLocalizedDescriptionKey: @"not allowed within a minute"}];
    }
    if (!available || failed) {
        if (why) *why = available ? failed.localizedDescription ?: @"not started" : @"screen recording is not available";
        sg_live = nil;
        if (failed) dispatch_async(dispatch_get_main_queue(), ^{ [RPScreenRecorder.sharedRecorder stopCaptureWithHandler:nil]; });
        return NO;
    }
    // Back from the background (the lock screen, Control Center), the capture is started again: it stops while away.
    dispatch_async(dispatch_get_main_queue(), ^{
        sg_activeObserver = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                                             queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if (sg_live && !sg_livePaused && !RPScreenRecorder.sharedRecorder.recording) {
                SGLog(@"test runner: the video goes on after the time away");
                startCapture(nil);
            }
        }];
    });
    SGLog(@"test runner: video of the run started");
    return YES;
}

double SGTestVideoNow(void) {
    return sg_live && sg_liveStarted >= 0 ? CACurrentMediaTime() - sg_liveStarted : -1;
}

BOOL SGTestVideoRecording(void) {
    return sg_live != nil;
}

BOOL SGTestVideoStop(double *seconds, unsigned long long *bytes) {
    SGTestVideoWriter *writer = sg_live;
    if (!writer) return NO;
    NSString *path = writer.path;
    dispatch_semaphore_t stopped = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (sg_activeObserver) [NSNotificationCenter.defaultCenter removeObserver:sg_activeObserver];
        sg_activeObserver = nil;
        if (RPScreenRecorder.sharedRecorder.recording) {
            [RPScreenRecorder.sharedRecorder stopCaptureWithHandler:^(NSError *error) { dispatch_semaphore_signal(stopped); }];
        } else {
            dispatch_semaphore_signal(stopped);
        }
    });
    dispatch_semaphore_wait(stopped, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));
    sg_live = nil;
    sg_liveStarted = -1;
    dispatch_async(dispatch_get_main_queue(), ^{ sg_livePaused = NO; });
    BOOL ok = [writer finish];
    if (seconds) *seconds = writer.seconds;
    if (bytes) *bytes = ok ? [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil].fileSize : 0;
    SGLog(@"test runner: video of the run %@, %.1f s", ok ? @"written" : @"not written", writer.seconds);
    return ok;
}

// While the owner makes their own recording the app's capture is stopped (its file stays open, and holds the last frame
// over the time), so the screen shows as recorded only by theirs.
void SGTestVideoPause(BOOL paused) {
    if (!sg_live) return;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_main_queue(), ^{
        sg_livePaused = paused;
        RPScreenRecorder *recorder = RPScreenRecorder.sharedRecorder;
        if (paused && recorder.recording) {
            [recorder stopCaptureWithHandler:^(NSError *error) { dispatch_semaphore_signal(done); }];
        } else {
            if (!paused && !recorder.recording) startCapture(nil);
            dispatch_semaphore_signal(done);
        }
    });
    dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));
}

#pragma mark - a recording made smaller

BOOL SGTestVideoShrink(NSURL *from, NSURL *to, unsigned long long bytesAtMost, double *seconds) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:from options:nil];
    __block NSArray<AVAssetTrack *> *tracks = nil;
    __block CMTime duration = kCMTimeInvalid;
    dispatch_semaphore_t loaded = dispatch_semaphore_create(0);
    [asset loadTracksWithMediaType:AVMediaTypeVideo completionHandler:^(NSArray<AVAssetTrack *> *found, NSError *error) {
        tracks = found;
        dispatch_semaphore_signal(loaded);
    }];
    dispatch_semaphore_wait(loaded, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));
    AVAssetTrack *track = tracks.firstObject;
    if (!track) return NO;
    __block CGAffineTransform transform = CGAffineTransformIdentity;
    [asset loadValuesAsynchronouslyForKeys:@[@"duration"] completionHandler:^{ dispatch_semaphore_signal(loaded); }];
    dispatch_semaphore_wait(loaded, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));
    duration = asset.duration;
    [track loadValuesAsynchronouslyForKeys:@[@"preferredTransform"] completionHandler:^{ dispatch_semaphore_signal(loaded); }];
    dispatch_semaphore_wait(loaded, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));
    transform = track.preferredTransform;
    double length = CMTIME_IS_NUMERIC(duration) ? CMTimeGetSeconds(duration) : 0;
    // As sharp as fits: 3 Mbit/s at most, less for a long recording, so it stays near bytesAtMost.
    NSInteger bitRate = length > 0 ? (NSInteger)MIN(3000000.0, bytesAtMost * 8 * 0.9 / length) : 3000000;
    bitRate = MAX(bitRate, 500000);

    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:nil];
    AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:@{
        (__bridge NSString *)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)}];
    output.alwaysCopiesSampleData = NO;
    if (!reader || ![reader canAddOutput:output]) return NO;
    [reader addOutput:output];
    if (![reader startReading]) return NO;
    SGTestVideoWriter *writer = [[SGTestVideoWriter alloc] initWithURL:to bitRate:bitRate live:NO];
    writer.transform = transform;
    BOOL ok = YES;
    CMSampleBufferRef sample;
    while (ok && (sample = [output copyNextSampleBuffer])) {
        if (CMSampleBufferGetImageBuffer(sample)) ok = [writer append:sample];
        CFRelease(sample);
    }
    if (reader.status == AVAssetReaderStatusFailed) ok = NO;
    [reader cancelReading];
    ok = ok && [writer finish];
    if (seconds) *seconds = writer.seconds;
    return ok;
}

#pragma mark - the owner's recording, picked

@interface SGTestRecordingPicker : NSObject <PHPickerViewControllerDelegate>
@property (nonatomic, copy) void (^done)(NSURL *picked);
@end

@implementation SGTestRecordingPicker
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (![provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) {
        self.done(nil);
        return;
    }
    [provider loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *error) {
        // The file is the picker's only until this returns: it is used from here.
        self.done(url);
    }];
}
@end

static SGTestRecordingPicker *sg_picker;

BOOL SGTestVideoPickRecording(NSURL *to, NSTimeInterval limit) {
    __block BOOL copied = NO;
    dispatch_semaphore_t picked = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_main_queue(), ^{
        PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
        config.filter = [PHPickerFilter screenRecordingsFilter];
        config.selectionLimit = 1;
        config.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
        picker.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        sg_picker = [SGTestRecordingPicker new];
        sg_picker.done = ^(NSURL *file) {
            if (file) {
                [NSFileManager.defaultManager removeItemAtURL:to error:nil];
                copied = [NSFileManager.defaultManager copyItemAtURL:file toURL:to error:nil];
            }
            dispatch_semaphore_signal(picked);
        };
        picker.delegate = sg_picker;
        UIViewController *top = SGTopController();
        if (!top) {
            dispatch_semaphore_signal(picked);
            return;
        }
        [top presentViewController:picker animated:YES completion:nil];
    });
    dispatch_semaphore_wait(picked, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(limit * NSEC_PER_SEC)));
    dispatch_async(dispatch_get_main_queue(), ^{ sg_picker = nil; });
    return copied;
}

BOOL SGTestVideoScreenCaptured(void) {
    __block BOOL captured = NO;
    void (^look)(void) = ^{
        if (@available(iOS 17.0, *)) {
            for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
                if ([scene isKindOfClass:UIWindowScene.class]
                    && ((UIWindowScene *)scene).traitCollection.sceneCaptureState == UISceneCaptureStateActive) captured = YES;
            }
        } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            captured = UIScreen.mainScreen.isCaptured;
#pragma clang diagnostic pop
        }
    };
    if (NSThread.isMainThread) look();
    else dispatch_sync(dispatch_get_main_queue(), look);
    return captured;
}
