// Vesper's progress line on the player, "the trace": the part of the song already heard is drawn as bars as loud as
// it was, the part still to come as a dotted hairline, and a navy playhead between them. While a finger holds the
// line it gives way to the plain capsule (PlayerControls.x), which shows where a drag lands more exactly.
//
// The loudness comes from the spectrum the Visualiser reads (SGRSpectrum.h): while a song plays, the recorder reads
// it a few times a second and keeps, per song, how loud each of kTraceBins slices of it was. A slice nobody heard
// (skipped past, or played before Vesper started) is drawn as the quietest bar.
#import <UIKit/UIKit.h>

#define SGRKeyPlayerTrace @"spotifyglass.redesign.player.trace"

// The switch in the player's settings, on unless turned off.
BOOL SGRTraceEnabled(void);
// Starts the recorder, once, from the player's %ctor (PlayerControls.x); nothing with the trace off.
void SGRTraceStart(void);

@interface SGRTraceView : UIView
// How far through the song, 0 to 1.
@property (nonatomic) CGFloat progress;
// Each slice's loudness 0 to 1, or below 0 where it was not heard; resampled to the bars the width has room for.
- (void)setLevels:(const float *)levels count:(NSUInteger)count;
// For the harness: the bars drawn (heard), the dots drawn (to come), each bar's height, and the playhead's frame.
@property (nonatomic, readonly) NSUInteger heardBars, comingDots;
@property (nonatomic, readonly) NSArray<NSNumber *> *barHeights;
@property (nonatomic, readonly) CGRect playheadFrame;
@end

// The slider's look: at rest its own track and thumb are clear and the trace is drawn over it; held (or with the
// trace off) the capsule shows as before. Call from outside the slider's own layout: a tint set inside it lays the
// slider out again and again.
void SGRTraceStyleSlider(UISlider *slider, BOOL held);
// Keeps the trace's frame and progress with the slider; from the slider's layout and its value changes.
void SGRTraceFollowSlider(UISlider *slider);

// The recorder, for the harness: the loudness recorded for a song so far (kTraceBins values, below 0 where unheard).
extern const NSUInteger SGRTraceBins;
NSArray<NSNumber *> *SGRTraceRecorded(NSString *trackURI);
// One reading, as the recorder's timer takes it: the spectrum's level at the player's position now.
void SGRTraceRecordNow(void);
