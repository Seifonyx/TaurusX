// Finding a local file's real names and cover online, in Apple's catalog (the iTunes Search API: public, no key).
// Candidates are ranked by how well their title and artist match the file's and how close their length is to the
// file's own: the file's URI carries its length, so the radio edit and the album version of a song tell apart.
#import <Foundation/Foundation.h>

// A title as people name files: "01 - Song (Official Video) [HQ]" -> "Song". Track numbers in front, brackets of
// video/audio/lyrics/quality words, "_" for spaces and repeated spaces go; remix, live, feat. and the like stay.
NSString *SGLocalFileCleanTitle(NSString *raw);

// The Search API's `results` ranked for a file, best first, each {title, artist, album, seconds, artwork (a 1200 px
// cover's address, or absent), score (0 to 1)}. `seconds` 0 when the file's length is not known.
NSArray<NSDictionary<NSString *, id> *> *SGLocalFileRankMatches(NSArray<NSDictionary *> *results, NSString *title,
                                                                NSString *artist, NSInteger seconds);

// A match sure enough to apply without asking: names close and, where both are known, lengths within 3 s.
BOOL SGLocalFileMatchConfident(NSDictionary<NSString *, id> *match, NSInteger seconds);

// Asks the catalog and ranks what it gives; `done` on the main queue, with an empty array when nothing came back.
void SGLocalFileFindMatches(NSString *title, NSString *artist, NSInteger seconds,
                            void (^done)(NSArray<NSDictionary<NSString *, id> *> *matches));

// A match's cover, downloaded; nil when it has none or it did not come. Main queue.
void SGLocalFileMatchCover(NSDictionary<NSString *, id> *match, void (^done)(id image));

// Songs picked in the Files app, put into `folder` (Spotify's Documents, which its Local Files reads) under their own
// names; a name taken gets " 2", " 3" and so on rather than replacing the song there. Each file is moved when it can
// be (the picker's copies are Spotify's to move) and copied otherwise. What is not audio, or could not be put there,
// is left and named in `skipped`. Returns the names given, in the order picked. Any thread.
NSArray<NSString *> *SGLocalFilePlaceImports(NSArray<NSURL *> *files, NSString *folder, NSArray<NSString *> **skipped);

// A local file's URI without what Spotify puts after a "#" when it plays one from a list (spotify:local:::Song:59#17960518):
// edits are kept under the URI without it. Anything else is returned as it is.
NSString *SGLocalFileBaseURI(NSString *uri);

// The covers of local files by the title their rows show, for rows that show Spotify's placeholder: `edits` are the
// local files' edits by URI ({title, cover...}), `fileTitle` a file's own title from its URI. Keys are titles folded
// for comparison (SGLocalFileTitleKey); a title two files share with different covers is left out.
NSDictionary<NSString *, NSString *> *SGLocalFileCoversByTitle(NSDictionary<NSString *, NSDictionary *> *edits,
                                                              NSString *(^fileTitle)(NSString *uri));
// A row's title folded for SGLocalFileCoversByTitle: case, accents and width ignored, a playing row's leading dots or
// marks and the spaces around it taken off.
NSString *SGLocalFileTitleKey(NSString *title);
