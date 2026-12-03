// The line being sung in the playing bar: over the artist's name, in its font and colour, while a line is sung;
// the artist comes back between lines, in a break, while the bar changes songs or when the song has no timed lyrics.
// Player > Playing bar line turns it off.
#import <UIKit/UIKit.h>

#define SGRKeyBarLyricLine @"spotifyglass.redesign.nowPlayingBar.lyricLine"

// The switch, on unless turned off.
BOOL SGRBarLyricLineEnabled(void);
// The line to show for these lines at this position: the one being sung, nil between lines or without timed lines.
NSString *SGRBarLyricLineText(NSArray *lines, NSInteger positionMs);
// Shows `line` over `artist` in `card` (nil puts the artist back), crossfading between them. `hold` puts the artist
// back at once, without a fade, as when the bar is moving between songs. From the bar's tick.
void SGRBarLyricLineShow(UIView *card, UILabel *artist, NSString *line, BOOL hold);
// The label over the artist in `card`, for the harness; nil when none was made.
UILabel *SGRBarLyricLineLabelIn(UIView *card);
