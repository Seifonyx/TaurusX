// The lock screen's lyrics as passages: one clip runs through a stretch of the song (about 20 s, a few lines), the
// lines gliding up inside it a moment before each is sung and each word filling white as it is sung, the way Apple
// Music's lyrics read.
//
// It replaces a clip per line for the full-screen words look. A clip per line meant the lock screen took new artwork
// every 2 to 5 s, and every take was a chance to come late, flash the plain cover or not be taken at all. A passage
// is handed over a few times a minute, always at a line's start, where the picture changes anyway.
//
// The look is the Lyrics page's, so the lock screen reads like the app: its cover field (the cover's colours blurred
// and held dark) behind 30 pt bold lines 24 pt apart, the sung words filling white with a soft glow, every other line
// dim, a little smaller and blurred more the further it is from the one sung, moving with the page's spring.
//
// Core Graphics, Core Text, Core Image, ImageIO and AVFoundation only. Frames are stored as JPEG in a QuickTime movie,
// so no video encoder is needed: the lock screen asks while the app is in the background, where iOS refuses one.
// Threading: an SGLyricsPassage may be drawn from more than one queue at once.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import "SGLyricsClip.h"

// One line of the song: its text, when it starts and when its singing ends (seconds into the song), and its words'
// timing (SGLyricsClipWord, seconds from the line's start); with no words, they are spread evenly over the line.
@interface SGLyricsPassageLine : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) double start, end;
@property (nonatomic, copy) NSData *words;
@end

// Where the song is, as the clip shows it at a moment.
typedef struct {
    NSInteger focus;     // the line at the anchor (being sung, or next up while waiting)
    NSInteger from;      // the line the scroll comes from; focus when not scrolling
    double scroll;       // 0 to 1 through the scroll from `from` to `focus`, eased; 1 when still
    BOOL waiting;        // the focus line has not started yet (before the song's first line, or in a long break)
    NSUInteger lit;      // words of the focus line started
    double fill;         // how far the last one started has filled, 0 to 1
} SGLyricsPassageState;

@interface SGLyricsPassage : NSObject
// Lines in time order. `size` is the clip's (SGLyricsClipSize).
- (instancetype)initWithLines:(NSArray<SGLyricsPassageLine *> *)lines size:(CGSize)size;
@property (nonatomic, readonly) NSArray<SGLyricsPassageLine *> *lines;
@property (nonatomic, readonly) CGSize size;
@property (nonatomic, readonly) CGFloat fontSize;
// What shows at song time `t`.
- (SGLyricsPassageState)stateAt:(double)t;
// The moments the focus moves to another line, in order: each line's start, and a long break's start (focus to
// the next line, still unlit).
@property (nonatomic, readonly) NSArray<NSNumber *> *focusChanges;
// Where a passage from `from` should end: the first focus change at least `least` seconds on, but not past `most`;
// past the last line, the song's end of lyrics and a few seconds more.
- (double)endFrom:(double)from least:(double)least most:(double)most;
// The top of line `index` from the top of the clip at time `t`, in pixels (for the harness).
- (CGFloat)topOfLine:(NSInteger)index at:(double)t;
// The moments a clip from `from` to `to` draws a new frame: a scroll's steps and the fill's, while a line is sung.
- (NSArray<NSNumber *> *)frameTimesFrom:(double)from to:(double)to;
@end

// The Lyrics page's cover field, still, for the passages' look; black for a NULL cover.
CGImageRef SGLyricsPassageBackdrop(CGImageRef cover, CGSize size) CF_RETURNS_RETAINED;
// The frame at song time `t`.
CGImageRef SGLyricsPassageFrame(SGLyricsPassage *passage, CGImageRef backdrop, double t) CF_RETURNS_RETAINED;
// Writes song time `from` to `to`, and `tail` seconds more (shown should the next passage come late), as a QuickTime
// movie of JPEG frames to `file` (a .mov name), replacing it. NO if it could not be written.
BOOL SGLyricsPassageWrite(NSURL *file, SGLyricsPassage *passage, CGImageRef backdrop, double from, double to, double tail);
// The same, stopping between frames once `stop` says so (the passage no longer wanted): a passage given up kept the
// queue drawing it for seconds, and the next one waited behind it (4 December, on the phone after the screen came on).
BOOL SGLyricsPassageWriteUnless(NSURL *file, SGLyricsPassage *passage, CGImageRef backdrop, double from, double to, double tail,
                                BOOL (^stop)(void));

// How the last write went, for the log and the harness.
typedef struct {
    double seconds;       // the write's wall time (to where it stopped, when it did)
    NSUInteger frames;    // frames stored
    double clipSeconds;   // the movie's length (stopped: the song time drawn)
    const char *failed;   // why a write failed, for the harness; NULL when it did not
} SGLyricsPassageWriteStats;
extern SGLyricsPassageWriteStats SGLyricsPassageLastWrite;

// The weight of the font the lines are drawn in at `fontSize` (0.4 is bold), for the harness.
CGFloat SGLyricsPassageFontWeight(CGFloat fontSize);

// The scroll's length in seconds (it starts a little before the line), and the anchor: the focus line's top as a
// share of the clip's height.
extern const double SGLyricsPassageScrollSeconds;
extern const CGFloat SGLyricsPassageAnchor;
