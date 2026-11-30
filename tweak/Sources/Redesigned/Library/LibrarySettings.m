#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Library.h"
#import "LibraryHide.h"

// Every item Your Library has shown, hidden or not: the hidden ones first, so what was put away is easy to find.
static UIViewController *hiddenItemsPage(void) {
    NSMutableArray<NSString *> *hidden = [NSMutableArray array], *shown = [NSMutableArray array];
    for (NSString *title in SGRLibrarySeenTitles()) [SGRLibraryIsHidden(title) ? hidden : shown addObject:title];
    NSArray<NSString *> *ordered = [hidden arrayByAddingObjectsFromArray:[shown sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]];
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    for (NSString *title in ordered) {
        SGModRow *row = SGOptionRow(title, nil, [SGRKeyLibraryHiddenPrefix stringByAppendingString:title]);
        row.changed = ^(BOOL on) {
            [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryHiddenDidChangeNotification object:title];
        };
        [rows addObject:row];
    }
    if (!rows.count) [rows addObject:SGStatRow(@"Open Your Library first", nil)];
    return [[SGModPage alloc] initWithTitle:@"Hidden items"
                                      intro:@"Switch an item on to hide it from Your Library: Liked Songs, Local Files, a playlist or an artist. Nothing is removed or unfollowed, and switching it off brings it back."
                                   sections:@[SGSection(nil, rows)]
                                     footer:@"Items are listed once Your Library has shown them. Hiding works in the list view."];
}

UIViewController *SGRLibrarySettingsPage(void) {
    SGModRow *chips = SGOptionRow(@"Hide filter chips", @"Playlists, Podcasts, Albums and Artists under the title", SGRKeyLibraryHideChips);
    SGModRow *items = SGWithSymbol(SGPageRow(@"Hidden items", ^UIViewController *{ return hiddenItemsPage(); }), @"eye.slash");
    items.value = ^NSString *{
        NSUInteger count = 0;
        for (NSString *title in SGRLibrarySeenTitles()) if (SGRLibraryIsHidden(title)) count++;
        return count ? [NSString stringWithFormat:@"%lu", (unsigned long)count] : @"None";
    };
    return [[SGModPage alloc] initWithTitle:@"Library"
                                      intro:nil
                                   sections:@[SGSection(nil, @[items]), SGNotedSection(nil, @[chips], @"Changes apply after restarting Spotify.")]
                                     footer:nil];
}
