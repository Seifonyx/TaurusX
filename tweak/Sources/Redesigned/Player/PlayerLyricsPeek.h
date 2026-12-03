// The Lyrics card at the bottom of the player, Vesper's: a navy card that peeks up from the bottom edge with "Lyrics"
// and the line being sung, while the song has lyrics and they are not already up. A tap opens them, as the lyrics
// glyph in the footer does (PlayerFooter.x); the footer row stands clear above it.
#import <UIKit/UIKit.h>

#define SGRKeyPlayerLyricsPeek @"spotifyglass.redesign.player.lyricsPeek"

@interface SGRLyricsPeek : UIControl
@property (nonatomic, readonly) UILabel *titleLabel, *lineLabel;
@end

// The switch in the player's settings, on unless turned off.
BOOL SGRLyricsPeekEnabled(void);
// Places the card in `player` along its bottom edge, shown or hidden as the lyrics are: `room` NO hides it (another
// card, Spotify's "Play more from", has that place). Answers the card's top in `player`, or the player's height when
// it is not shown. From the footer's layout.
CGFloat SGRLyricsPeekPlace(UIView *player, BOOL room);
// The card in `player`, if one was made; for the footer to leave out of its own search for bottom cards.
SGRLyricsPeek *SGRLyricsPeekIn(UIView *player);
// The lyrics came, went, opened or closed (SGRPlayerLyricsChanged).
void SGRLyricsPeekRefresh(void);
// The line the card shows for these lines at this position: the one being sung, a note between lines, nil without
// timed lines. For the harness.
NSString *SGRLyricsPeekLine(NSArray *lines, NSInteger positionMs);
