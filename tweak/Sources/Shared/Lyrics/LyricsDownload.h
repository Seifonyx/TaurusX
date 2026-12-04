// Lyrics kept on the phone a playlist, album or Liked Songs at a time, so they show with no connection: in the
// player, on the Lyrics card and on the lock screen.
//
// One way in, one place to see it. A playlist's lyrics are saved when Spotify's Download button downloads it (or when
// a page that says Downloaded is opened and some are missing), or from the ⋯ of the playlist or of the player (Save
// Lyrics). Each saved playlist is remembered with its name and songs, and Settings > Lyrics > Saved Lyrics lists them:
// what is saving now and what waits, every playlist saved with how many of its songs have lyrics, the songs kept as
// they played, and deleting any of it.
//
// Each song's lyrics are asked for as when it plays (spclient, or the chosen sources), three songs at a time, and
// written where saved lyrics are read from (KaraokeSource.x). The songs and the playlist's name are read from
// Spotify's Web API as the signed-in app asks it (PlaylistImport.h's SGSpotifyWebAPI).
// Threading: main queue.
#import <Foundation/Foundation.h>

extern NSNotificationName const SGLyricsDownloadDidChangeNotification;

#pragma mark - what a context is (LyricsDownloadCore.m, pure, for the harness too)

// "Playlist", "Album" or "Liked Songs"; nil for anything else.
NSString *SGLyricsDownloadKind(NSString *contextURI);
// The one name a context is kept under (Liked Songs' several links are spotify:collection:tracks); nil for one that
// is not a playlist, album or Liked Songs.
NSString *SGLyricsDownloadContext(NSString *contextURI);
// The Web API address of the context's first page of songs; nil for one it cannot read.
NSString *SGLyricsDownloadFirstPage(NSString *contextURI);
// The Web API address that names the context ("Liked Songs" needs none: nil).
NSString *SGLyricsDownloadNameAddress(NSString *contextURI);
// The track IDs in one page of the Web API's answer (a playlist's, an album's or Liked Songs'), and its next page.
NSArray<NSString *> *SGLyricsDownloadTrackIDsIn(id json, NSString **next);
// The context whose lyrics to save when Spotify's download button `identifier` (DownloadButton.Granular.<state>) is
// tapped on the page `pageURI`: the page, when the tap starts a download (None or Error); nil otherwise.
NSString *SGLyricsDownloadContextForTap(NSString *identifier, NSString *pageURI);
// The context whose missing lyrics to save when a page shows Spotify's download button as `identifier`: the page, when
// the button says Downloaded, for a playlist, album or Liked Songs.
NSString *SGLyricsDownloadContextShown(NSString *identifier, NSString *pageURI);
// Whether a downloaded page is looked over again, last saved at `last` (nil for never): twice a day at most.
BOOL SGLyricsDownloadDue(NSDate *last, NSDate *now);
// Each song's name and artists ("Song", "Artist, Artist") in a Web API answer.
NSDictionary<NSString *, NSArray<NSString *> *> *SGLyricsDownloadNamesIn(id json);
// "12 of 80 songs" for a run's progress, "78 of 80 songs" for a saved playlist; "1 song".
NSString *SGLyricsDownloadCount(NSUInteger done, NSUInteger total);

#define SGKeyLyricsWithDownloads @"spotifyglass.lyrics.withDownloads"

#pragma mark - saving

// Saves the lyrics of every song in the context that has none saved. One context at a time: a start while another
// runs waits its turn (a context already saving or waiting is left as it is).
void SGLyricsDownloadStart(NSString *contextURI);
// Saves a downloaded page's missing lyrics, unless they were saved lately (SGLyricsDownloadDue).
void SGLyricsDownloadCatchUp(NSString *contextURI);
// Stops the context's run, or takes it out of the waiting ones.
void SGLyricsDownloadStop(NSString *contextURI);
void SGLyricsDownloadStopAll(void);
BOOL SGLyricsDownloading(void);

// The run going now: its context, name (the kind until the name is read) and progress; NO with none.
typedef struct {
    __unsafe_unretained NSString *context, *name;
    NSUInteger done, total;   // songs looked at, of all; total 0 while the songs are read
} SGLyricsDownloadRun;
BOOL SGLyricsDownloadCurrent(SGLyricsDownloadRun *run);
// The contexts waiting, in order.
NSArray<NSString *> *SGLyricsDownloadWaiting(void);
// What the context is doing, for a menu or a row: "Saving, 12 of 80 songs", "Waiting", "Saved 78 of 80 songs" (its
// last run), or nil when it was never saved.
NSString *SGLyricsDownloadStatusFor(NSString *contextURI);

#pragma mark - what is saved

// Every playlist, album or Liked Songs saved, newest first: @{@"uri", @"name", @"kind", @"songs": [IDs], @"date"}.
NSArray<NSDictionary *> *SGLyricsSavedContexts(void);
NSDictionary *SGLyricsSavedContext(NSString *contextURI);
// The context's name for showing: as saved, or its kind.
NSString *SGLyricsContextName(NSString *contextURI);
// How many of the context's songs have lyrics saved now.
NSUInteger SGLyricsSavedCountIn(NSDictionary *context);
// Songs with lyrics saved that belong to no saved context: kept as they played.
NSArray<NSString *> *SGLyricsLooseTrackIDs(void);
// Keeps the context's name and songs after a run (`complete`: every song was looked at, which dates it for
// SGLyricsDownloadDue). With `songs` nil only an entry already kept takes the name.
void SGLyricsRememberContext(NSString *contextURI, NSString *name, NSArray<NSString *> *songs, BOOL complete);
// Deletes the context's songs' lyrics (but those another saved context has too) and forgets it.
void SGLyricsForgetContext(NSString *contextURI);
// Deletes every saved lyric and forgets every context.
void SGLyricsForgetAll(void);

// The names of songs with lyrics saved, for the lists; those not known are looked up, 50 at a time.
NSDictionary<NSString *, NSArray<NSString *> *> *SGLyricsSavedNames(void);
void SGLyricsRememberNames(NSDictionary<NSString *, NSArray<NSString *> *> *names);
void SGLyricsLookUpNames(NSArray<NSString *> *trackIDs, void (^done)(void));
