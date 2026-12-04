// What LyricsArtwork.x calls outside itself. The song runs on a clock of the harness's (HarnessPositionMs), the
// lines are four of a slow song, and a clip "takes" HarnessWriteSeconds to write: the stub writes a small file and
// notes the song time of its first frame by path, so the harness, playing the lock screen, can tell how far from
// the song each clip it shows starts.
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"
#import "Shared/Player/PlayerState.h"

BOOL HarnessLyricsOn = YES;
double HarnessWriteSeconds = 0.5;
CFAbsoluteTime HarnessStartedAt;
NSMutableDictionary<NSString *, NSNumber *> *HarnessClipStarts;   // file path -> song ms of frame 0
void (^HarnessOffered)(MPMediaItemAnimatedArtwork *artwork);
id<SGPlayerStateObserver> HarnessObserver;

NSInteger HarnessPositionMs(void) {
    return HarnessStartedAt > 0 ? (NSInteger)((CFAbsoluteTimeGetCurrent() - HarnessStartedAt) * 1000) : 0;
}

@interface HarnessTrack : NSObject
@property (nonatomic) id URI;
@property (nonatomic, copy) NSString *trackTitle;
@property (nonatomic) id metadata;
@end
@implementation HarnessTrack
@end

@interface HarnessState : NSObject
@property (nonatomic) HarnessTrack *track;
@property (nonatomic) BOOL isPaused;
@end
@implementation HarnessState
@end

@implementation SGKaraokeWord
@end
@implementation SGKaraokeLine
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

static SGKaraokeLine *line(NSString *text, NSInteger start, NSInteger next) {
    NSArray<NSString *> *pieces = [text componentsSeparatedByString:@" "];
    NSMutableArray *words = [NSMutableArray array];
    NSInteger sung = next - 300 - start;
    for (NSUInteger i = 0; i < pieces.count; i++) {
        SGKaraokeWord *word = [SGKaraokeWord new];
        word.text = pieces[i];
        word.start = start + sung * (NSInteger)i / (NSInteger)pieces.count;
        word.end = start + sung * (NSInteger)(i + 1) / (NSInteger)pieces.count;
        [words addObject:word];
    }
    SGKaraokeLine *made = [SGKaraokeLine new];
    made.words = words;
    made.start = start;
    made.end = next - 300;
    made.timing = SGKaraokeTimingWords;
    return made;
}

NSArray<SGKaraokeLine *> *HarnessLines(void) {
    static NSArray *lines;
    if (!lines) lines = @[line(@"You're hurting me baby", 0, 4000), line(@"You don't know what it feels like", 4000, 11000),
                          line(@"One day you love me", 11000, 18000), line(@"And you just disappear from sight", 18000, 25000)];
    return lines;
}

void SGLogMessage(NSString *message) { NSLog(@"[harness] tweak: %@", message); }
// The poster look: its clips are a line each, the handovers this harness measures. The words look (the default) runs
// as passages, which the lockpassage harness checks.
NSInteger SGInt(NSString *key, NSInteger fallback) {
    return [key isEqualToString:SGKeyLockScreenLyricsLook] ? SGLyricsClipPoster : fallback;
}
NSString *SGURIString(id uri) { return [uri description]; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) { HarnessObserver = observer; }

SPTPlayerState *SGPlayerState(void) {
    static HarnessState *state;
    if (!state) {
        state = [HarnessState new];
        state.track = [HarnessTrack new];
        state.track.URI = @"spotify:track:trk";
        state.track.trackTitle = @"Song";
        state.track.metadata = @{};
    }
    return (SPTPlayerState *)state;
}

NSString *SGKaraokePlayingTrack(void) { return HarnessStartedAt > 0 ? @"trk" : nil; }
NSInteger SGKaraokePositionMs(void) { return HarnessPositionMs(); }
NSInteger SGKaraokeDelayMs(void) { return 0; }
NSArray<SGKaraokeLine *> *SGKaraokeLinesForTrack(NSString *trackID) { return HarnessLines(); }
void SGKaraokeRequestLyrics(NSString *trackID) {}
SGKaraokeTiming SGKaraokeLinesTiming(NSArray<SGKaraokeLine *> *lines) { return SGKaraokeTimingWords; }

NSString *SGKaraokeLineText(SGKaraokeLine *line) {
    NSMutableArray *texts = [NSMutableArray array];
    for (SGKaraokeWord *word in line.words) [texts addObject:word.text];
    return [texts componentsJoinedByString:@" "];
}

NSInteger SGKaraokeSungEnd(SGKaraokeLine *line) { return line.end; }

NSInteger SGKaraokeLeadLine(NSArray<SGKaraokeLine *> *lines, NSInteger ms) {
    NSInteger last = -1;
    while (last + 1 < (NSInteger)lines.count && lines[(NSUInteger)last + 1].start <= ms) last++;
    for (NSInteger i = 0; i < last; i++) {
        if (SGKaraokeSungEnd(lines[(NSUInteger)i]) > ms) return i;
    }
    return last;
}

SGLockArtwork SGLockScreenEffectiveArtwork(void) { return SGLockArtworkLyrics; }
BOOL SGLockScreenCanvasLyricsEnabled(void) { return NO; }
BOOL SGLockScreenLyricsViewEnabled(void) { return HarnessLyricsOn; }
void SGLockMotionShowPlain(BOOL plain) {}

void SGNowPlayingSetExtras(NSString *owner, NSDictionary *extras, NSString *title) {
    MPMediaItemAnimatedArtwork *artwork = extras[MPNowPlayingInfoProperty3x4AnimatedArtwork];
    if (artwork && HarnessOffered) HarnessOffered(artwork);
}
BOOL SGNowPlayingTitlesMatch(id left, id right) { return [left isEqual:right]; }
NSDictionary<NSString *, id> *SGTrackEditFor(NSString *uri, NSString *albumURI) { return nil; }
NSString *SGTrackArtworkCoverPath(NSDictionary<NSString *, id> *edit) { return nil; }
CGFloat SGMotionPixels(void) { return 300; }

static CGImageRef newImage(void) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 4, 4, 8, 16, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextSetRGBFillColor(context, 0.8, 0.2, 0.3, 1);
    CGContextFillRect(context, CGRectMake(0, 0, 4, 4));
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

SGLyricsClipSweepStats SGLyricsClipLastSweep;
CGSize SGLyricsClipSize(CGFloat pixels) { return CGSizeMake(300, 400); }
CGImageRef SGLyricsClipBackdrop(CGImageRef cover, CGSize size) { return newImage(); }
CGImageRef SGLyricsClipKaraokeFrame(CGImageRef backdrop, CGImageRef cover, CGSize size, SGLyricsClipStyle style,
                                    SGLyricsClipComposition composition, SGLyricsClipKaraokeSpec spec) { return newImage(); }
CGImageRef SGLyricsClipMotionFrame(NSURL *motion, NSString *previous, NSString *line, NSString *next, double from) { return NULL; }
BOOL SGLyricsClipWriteOverMotion(NSURL *file, NSURL *motion, NSString *previous, NSString *line, NSString *next,
                                 double from, double seconds) { return NO; }
BOOL SGLyricsClipWriteKaraoke(NSURL *file, CGImageRef backdrop, CGImageRef cover, CGSize size, SGLyricsClipStyle style,
                              SGLyricsClipComposition composition, SGLyricsClipKaraokeSpec spec) { return NO; }
BOOL SGLyricsClipEncoderAvailable(void) { return NO; }
NSString *SGLyricsClipLook(NSURL *motion, SGLyricsClipStyle style, SGLyricsClipComposition composition) { return @"w"; }

static BOOL writeFile(NSURL *file, double songTime) {
    [NSThread sleepForTimeInterval:HarnessWriteSeconds];
    [NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES
                                            attributes:nil error:nil];
    if (![@"clip" writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil]) return NO;
    @synchronized (HarnessClipStarts) {
        HarnessClipStarts[file.path] = @((NSInteger)llround(songTime * 1000));
    }
    return YES;
}

BOOL SGLyricsClipWriteSweep(NSURL *file, CGImageRef backdrop, CGSize size, SGLyricsClipStyle style,
                            SGLyricsClipComposition composition, SGLyricsClipKaraokeSpec spec) {
    SGLyricsClipLastSweep = (SGLyricsClipSweepStats){.seconds = HarnessWriteSeconds, .drawn = 1, .stored = 1};
    return writeFile(file, spec.songTime);
}

BOOL SGLyricsClipWriteStill(NSURL *file, CGImageRef frame, double seconds) { return writeFile(file, -1); }
