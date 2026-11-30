// The ⋯ menu's rows put in order (ContextMenu.x): Spotify's sheet groups them its own way, some with a glyph and
// some without, so the menu read straight off it was long and uneven. Each row Spotify names in English gets a
// system symbol and a place in a fixed order of groups, the destructive ones last and red; a sheet whose rows are
// mostly not recognised (another language) keeps Spotify's own groups and glyphs.
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SGRMenuSection) {
    SGRMenuSectionPlay = 0,    // queue, play next, radio, Jam, Smart Shuffle
    SGRMenuSectionSave,        // Liked Songs, playlists, Your Library, download, follow, pin, folder, profile
    SGRMenuSectionGo,          // album, artist, playlist, queue, credits, lyrics
    SGRMenuSectionEdit,        // the mod's own (Edit info, Find info online, Sort, Mix) and the playlist's editing
    SGRMenuSectionShare,       // share, Spotify Code, copy link
    SGRMenuSectionOther,       // sleep timer, taste profile, hide, snooze, report, and anything not recognised
    SGRMenuSectionRemove,      // remove from this playlist or Your Library, delete: last, red
    SGRMenuSectionCount,
};

// What a row is, from its title; `known` NO (and the Other section) for a title not recognised.
typedef struct {
    SGRMenuSection section;
    BOOL known, destructive;
    const char *symbol;   // a system symbol's name; NULL when not known
} SGRMenuRowKind;

SGRMenuRowKind SGRMenuKindOf(NSString *title);

// `groups` (arrays of rows, as Spotify had them) in the tidy order, empty groups dropped, rows keeping their order
// within a group. Returned as given when fewer than half the rows are recognised.
NSArray<NSArray *> *SGRMenuTidy(NSArray<NSArray *> *groups, NSString *(^titleOf)(id row));
