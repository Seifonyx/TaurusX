// Track info edits work for Spotify catalog tracks and local files under either look. A local file's URI
// carries its tags, spotify:local:<artist>:<album>:<title>:<seconds>, each part form encoded ("+" for a
// space), and Spotify's core reads them from the file once, when it scans it.
//
//     LocalFiles.m       local names and general per-track/per-album artwork edits, kept by the mod
//     LocalFileInfo.x    edits applied to track metadata, artwork loading and system now playing info
//     EditInfoMenu.x     Edit info in a song's context menu, and its editor
//     LocalLyrics.h      the user's own .lrc files, linked to a local file or matched by its names
//     LocalCover.m       the file's own cover, found where Spotify's player shows a placeholder
//
// Neither a local file nor a Spotify catalog entry is changed: edits are stored by URI or album URI and
// laid over the metadata Spotify read.
//
// Lyrics: Spotify never asks spclient for a local file's lyrics, so the lyrics engine keeps them under
// SGLocalFileLyricsKey and asks the sources by the names here (Shared/Lyrics/KaraokeSource.x).
#import <UIKit/UIKit.h>
@class SPTPlayerTrack;

// URI -> {title, artist, album, cover (a file name in SGLocalFileCoversDirectory), number}.
#define SGKeyLocalFileEdits @"spotifyglass.localFiles.edits"
#define SGKeyTrackEdits @"spotifyglass.trackInfo.edits"

// A local file's URI, or a lyrics key made from one.
BOOL SGLocalFileIs(NSString *uri);
// What the lyrics engine keeps a local file under: its URI, and once its names are edited the edit's
// number after a "#", so a rename reads as a new track and its lyrics are looked up again under the new
// names. A new cover alone keeps the key. Posting SGLocalFileEditsDidChangeNotification is what has the
// lyrics engine ask for the new key while the file plays.
// nil for anything but a local file.
NSString *SGLocalFileLyricsKey(NSString *uri);
// The names a local file goes by, the user's edits over its own tags: title, artist, album (each
// present only when not empty) and seconds. Takes a URI or a lyrics key; nil for anything else.
NSDictionary<NSString *, id> *SGLocalFileInfo(NSString *uri);
// The file's own names, as its URI carries them, with no edit over them.
NSDictionary<NSString *, id> *SGLocalFileTags(NSString *uri);

// The user's local-file edit, nil when there is none. Safe from any thread.
NSDictionary<NSString *, id> *SGLocalFileEditFor(NSString *uri);
// Stores the local names (an empty or missing one, or one the file already has, falls back to the file's
// own) and a new cover when `cover` is set; `keepCover` NO drops the stored one. The file's own names
// with no cover remove the edit. Returns NO with the file or image error. Main thread.
BOOL SGLocalFileSaveEdit(NSString *uri, NSDictionary<NSString *, NSString *> *names, UIImage *cover, BOOL keepCover, NSError **error);
// Where the stored covers are, and the one an edit names; nil when it names none.
NSString *SGLocalFileCoversDirectory(void);
NSString *SGLocalFileCoverPath(NSDictionary<NSString *, id> *edit);
NSDictionary<NSString *, id> *SGTrackEditFor(NSString *uri, NSString *albumURI);
NSDictionary *SGTrackOriginalMetadata(SPTPlayerTrack *track);
NSString *SGTrackArtworkCoverPath(NSDictionary<NSString *, id> *edit);
NSString *SGTrackArtworkMotionPath(NSDictionary<NSString *, id> *edit);
NSString *SGTrackArtworkDirectory(void);
NSURL *SGTrackPrepareMotion(NSURL *motion, BOOL *temporary, NSError **error);
BOOL SGTrackSaveEdit(NSString *uri, NSString *albumURI, NSDictionary<NSString *, NSString *> *names,
                     UIImage *cover, BOOL coverChanged, BOOL coverAlbumWide,
                     NSURL *motion, BOOL motionChanged, BOOL motionAlbumWide, NSError **error);
// A stored cover as the image address Spotify's loader takes for a local file, spotify:localfileimage:
// and the path percent escaped, ":" too, since the loader splits the address on it; and back, nil for
// an address that is not one of these covers.
NSString *SGLocalFileCoverURL(NSString *path);
// A cover the mod puts in an image view itself (Edit info's, where Spotify's own loader shows its placeholder): marked so
// Spotify's PlaceholderView beside it, drawn over the picture, is hidden while it shows (LocalFileInfo.x).
UIImage *SGMarkedCover(UIImage *image);
BOOL SGIsMarkedCover(UIImage *image);
// `cover` drawn at `size` (points, the screen's scale) and marked, kept per cover and size. For an image view whose
// size comes from its picture (a list row's artwork): the full cover's own size made the row hundreds of points tall.
UIImage *SGMarkedCoverSized(UIImage *cover, CGSize size);
// `cover` shown in `box` by a picture view of the mod's own, over everything Spotify draws there, filling it; nil takes it
// away. For Spotify's views that make their picture view only once their own loading returns (the player's cover in
// 9.2.2): the cover box stayed empty for seconds on a local song's first play, with the cover known all along.
void SGOverlayCover(UIView *box, UIImage *cover);
// Everything of the above under `root` taken back, for a song with no cover of the mod's: its overlays removed, marked
// covers out of their image views (Spotify sets its own), and the placeholders it hid shown again. The next local song
// kept the last one's cover in the now playing bar until the app was opened again.
void SGUnshowMarkedCovers(UIView *root);
// The cover of the local file a row of that title is (an edit's, by SGLocalFileCoversByTitle); nil for none. Main thread.
UIImage *SGLocalFileCoverForRowTitle(NSString *title);
// `image`, just given a marked cover, put over whatever Spotify draws in its place: brought to the front of each view
// up to `root`, and the views named as placeholders under `root` hidden. For covers in views other than Encore's
// (the player's ElementView of ImageDataElementInput since 9.1.9x), whose placeholder is not known by class.
void SGShowMarkedCover(UIImageView *image, UIView *root);
// The now playing bar's cover: put on the artwork's own picture in `root` only (never the play button's or the progress
// bar's); with no cover, taken off every picture it was put on. Returns how many pictures show it; `removed` is set to
// how many it came off. Main thread.
NSUInteger SGShowCoverInBar(UIView *root, UIImage *cover, NSUInteger *removed);
// While the bar's artwork has no picture of Spotify's yet, the picture of the row on the screen titled `title` stands in
// over it (taken away as Spotify's comes); YES when one does. Main thread.
BOOL SGShowInterimBarCover(UIView *root, NSString *title);
NSString *SGLocalFileCoverInURL(NSString *url);
// Posted on the main thread after an edit is stored or forgotten, object the URI.
extern NSNotificationName const SGLocalFileEditsDidChangeNotification;

// EditInfoMenu.x: the editor for a track, presented over `presenter`.
void SGTrackPresentEditor(UIViewController *presenter, NSString *uri, NSString *albumURI, NSDictionary *metadata);
// The same editor for a local file, looking it up online as it opens (LocalMatch.h).
void SGLocalFilePresentFinder(UIViewController *presenter, NSString *uri);

// LocalCover.m: the file's own cover for a local track whose player shows Spotify's placeholder, from the
// image fields of its metadata or the system's now playing artwork; nil for any other track, for one with a
// cover picked in Edit info, and until one is found. Main thread.
UIImage *SGLocalFileFallbackCover(SPTPlayerTrack *track);

#define SGKeyLocalFilesPage @"spotifyglass.localfiles.page"
#define SGKeyLocalFilesSuggest @"spotifyglass.localfiles.suggest"
#define SGKeyLocalFilesAnimatedOffline @"spotifyglass.localfiles.animatedOffline"

UIViewController *SGLocalFilesSettingsPage(void);
UIViewController *SGYourFilesBrowserPage(void);
// The Files app picker for songs to add to Spotify's Documents (its Local Files), then what was added; any page.
void SGLocalFilesPresentImporter(UIViewController *presenter);
// Posted on main with the names given to the songs added.
extern NSNotificationName const SGLocalFilesAddedNotification;
