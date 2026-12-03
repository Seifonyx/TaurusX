// A song's lyrics moved in time, for lyrics that run early or late on one song: a nudge kept per song, by its track
// id, and taken into account wherever the sung line is found from the player's position (the redesigned lyrics, the
// player's Lyrics card, the playing bar's line, the lock screen). Set from the player's ⋯ > Lyrics Timing.
#import <Foundation/Foundation.h>

#define SGKeyLyricsSongShifts @"spotifyglass.lyrics.songShifts"

// One tap of Earlier or Later, and how far a song's lyrics can be moved either way.
extern const NSInteger SGLyricsShiftStepMs, SGLyricsShiftMostMs;
// Posted on the main queue when a song's shift changes, with the track id as the object.
extern NSNotificationName const SGLyricsShiftDidChangeNotification;

// How far this song's lyrics are moved, in milliseconds: above 0 each line comes that much sooner, below 0 later.
NSInteger SGLyricsSongShiftMs(NSString *trackID);
// Kept for the song, within SGLyricsShiftMostMs either way and on a step; 0 forgets it.
void SGLyricsSetSongShiftMs(NSString *trackID, NSInteger ms);
// The position to find this song's line at: the player's, moved by the song's shift; unknown (below 0) stays so.
NSInteger SGLyricsShiftedPositionMs(NSInteger positionMs, NSString *trackID);
// "On time", "0.25 s earlier", "1.5 s later".
NSString *SGLyricsShiftText(NSInteger ms);
