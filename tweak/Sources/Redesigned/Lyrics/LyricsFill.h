// Two more of the Lyrics Style sheet's choices, for how a line is lit and how fast the lines move on:
//   Word fill    Sweep (the light runs through the words as they are sung, the default) or Whole words (each word
//                lights all at once as it starts, the way many karaoke players do it).
//   Line scroll  how fast the lines slide to their new place when the song moves on, 0.5x to 2x the animation's own.
// Both apply at once to every lyrics view, through SGRLyricsLookDidChangeNotification.
#import <UIKit/UIKit.h>

#define SGRKeyLyricsWholeWords @"spotifyglass.redesign.lyricsWholeWords"
#define SGRKeyLyricsScrollSpeed @"spotifyglass.redesign.lyricsScrollSpeed"

BOOL SGRLyricsWholeWords(void);
void SGRSetLyricsWholeWords(BOOL whole, id changer);
// 1 is the animation's own pace; above 1 faster.
CGFloat SGRLyricsScrollSpeed(void);
void SGRSetLyricsScrollSpeed(CGFloat speed, id changer);
// A slide of `duration` at the chosen pace.
NSTimeInterval SGRLyricsScrolledDuration(NSTimeInterval duration);

// Where the fill reaches at `ms` with whole words: past the right edge of every word started by then, before the
// first word (`before`) when none has. `starts` and `rightEdges` are the line's words in order.
CGFloat SGRLyricsWholeWordCursor(const double *starts, const CGFloat *rightEdges, NSUInteger count, double ms, CGFloat before);
