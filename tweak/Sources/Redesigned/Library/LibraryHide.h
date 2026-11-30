// Items hidden from Your Library (Liked Songs, Local Files, a playlist or an artist), by their title: chosen in
// Library settings, among the titles the list has shown (LibraryHide.m).
//
// Spotify's list has no way to leave an item out that the mod can reach, so the list's layout does it: a hidden
// row's cell is hidden and the rows after it move up by its height and spacing, so there is no gap; the content is
// that much shorter. Nothing of Spotify's data changes, so an index path is still Spotify's own (a tap on a row
// opens what that row is), and switching the setting off puts the row back. Only a list with one column: in the
// grid view nothing is hidden.
//
// Which row is which is known from the cells as they are laid out (SGRLibraryHideNoteCell); a row not yet shown
// since the list's data changed is shown until its cell is laid out, then hidden.
//
// Threading: main thread.
#import <UIKit/UIKit.h>

#define SGRKeyLibraryHiddenPrefix @"spotifyglass.redesign.library.hidden."
#define SGRKeyLibrarySeenTitles @"spotifyglass.redesign.library.seenTitles"

BOOL SGRLibraryIsHidden(NSString *title);
void SGRLibrarySetHidden(NSString *title, BOOL hidden);
// The titles the library list has shown, most recent first, for the settings page; at most 300.
NSArray<NSString *> *SGRLibrarySeenTitles(void);

// `cell` of `list` is showing `title`: noted for the layout, which hides it when it is hidden. Puts the hiding
// layout on `list` the first time.
void SGRLibraryHideNoteCell(UICollectionView *list, UICollectionViewCell *cell, NSString *title);

// Posted on main when an item is hidden or shown again; every list with the hiding layout is laid out again.
extern NSNotificationName const SGRLibraryHiddenDidChangeNotification;
