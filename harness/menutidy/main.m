// The ⋯ menu put in order (Redesigned/ContextMenu/MenuTidy.m), on the rows of Spotify's own sheets as they come, in
// their groups. Checks:
//   1 a song's sheet: every row gets a system symbol, and every symbol exists on this iOS
//   2 its order: play, save, go to, share, other, then the remove rows last and red; "Don't play this artist" is
//     not taken for "Go to artist"
//   3 a playlist's sheet: every row a symbol that exists; Delete playlist last and red
//   4 a sheet in another language is left in Spotify's own groups
// The log ends with "menutidy checks: n of 4 right -- PASS".
#import <UIKit/UIKit.h>
#import "MenuTidy.h"

static NSArray<NSArray<NSString *> *> *songSheet(void) {
    return @[@[@"Add to playlist", @"Remove from this playlist", @"Add to Liked Songs", @"Hide song"],
             @[@"Add to queue", @"Download"],
             @[@"Go to song radio", @"Go to album", @"Go to artist", @"View song credits"],
             @[@"Share", @"Show Spotify Code", @"Sleep timer", @"Exclude from your taste profile",
               @"Don't play this artist", @"Report"],
             @[@"Edit info", @"Find info online"]];
}

static NSArray<NSArray<NSString *> *> *playlistSheet(void) {
    return @[@[@"Delete playlist", @"Add to Your Library", @"Download"],
             @[@"Add songs", @"Edit playlist", @"Sort", @"Mix", @"Invite collaborators", @"Make public"],
             @[@"Add to other playlist", @"Add to profile", @"Pin playlist", @"Add to folder", @"Add to queue"],
             @[@"Share", @"Go to playlist radio", @"About recommendations", @"Exclude from your taste profile", @"Report"]];
}

static NSString *(^const sg_title)(id) = ^NSString *(id row) { return row; };

// Every row's symbol, or why a row has none.
static NSArray<NSString *> *missingSymbols(NSArray<NSArray<NSString *> *> *sheet) {
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    for (NSArray<NSString *> *group in sheet) {
        for (NSString *title in group) {
            SGRMenuRowKind kind = SGRMenuKindOf(title);
            if (!kind.symbol) [missing addObject:[NSString stringWithFormat:@"%@: none", title]];
            else if (![UIImage systemImageNamed:@(kind.symbol)]) [missing addObject:[NSString stringWithFormat:@"%@: %s not on this iOS", title, kind.symbol]];
        }
    }
    return missing;
}

static NSString *described(NSArray<NSArray<NSString *> *> *groups) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSArray<NSString *> *group in groups) [parts addObject:[group componentsJoinedByString:@", "]];
    return [parts componentsJoinedByString:@" | "];
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    NSUInteger checks = 0, failures = 0;

    // 1
    NSArray<NSString *> *missing = missingSymbols(songSheet());
    checks++;
    if (missing.count) failures++;
    NSLog(@"[harness] check 1 song sheet symbols: %@ -- %@", missing.count ? [missing componentsJoinedByString:@"; "] : @"all",
          missing.count ? @"WRONG" : @"ok");

    // 2
    NSArray<NSArray<NSString *> *> *tidy = (NSArray *)SGRMenuTidy(songSheet(), sg_title);
    NSMutableArray<NSString *> *wrong = [NSMutableArray array];
    SGRMenuSection last = SGRMenuSectionPlay;
    for (NSArray<NSString *> *group in tidy) {
        SGRMenuSection section = SGRMenuKindOf(group.firstObject).section;
        if (section < last) [wrong addObject:[NSString stringWithFormat:@"%@ out of order", group.firstObject]];
        last = section;
        for (NSString *title in group)
            if (SGRMenuKindOf(title).section != section) [wrong addObject:[NSString stringWithFormat:@"%@ in the wrong group", title]];
    }
    if (![tidy.firstObject.firstObject isEqualToString:@"Add to queue"]) [wrong addObject:@"does not start with Add to queue"];
    if (![tidy.lastObject isEqualToArray:@[@"Remove from this playlist"]] || !SGRMenuKindOf(@"Remove from this playlist").destructive)
        [wrong addObject:@"Remove from this playlist not last and red"];
    if (SGRMenuKindOf(@"Don't play this artist").section != SGRMenuSectionOther || SGRMenuKindOf(@"Don’t play this artist").section != SGRMenuSectionOther)
        [wrong addObject:@"Don't play this artist taken for Go to artist"];
    checks++;
    if (wrong.count) failures++;
    NSLog(@"[harness] check 2 song sheet order: %@ -- %@", described(tidy), wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

    // 3
    missing = missingSymbols(playlistSheet());
    NSArray<NSArray<NSString *> *> *playlist = (NSArray *)SGRMenuTidy(playlistSheet(), sg_title);
    BOOL deleteLast = [playlist.lastObject isEqualToArray:@[@"Delete playlist"]] && SGRMenuKindOf(@"Delete playlist").destructive;
    checks++;
    if (missing.count || !deleteLast) failures++;
    NSLog(@"[harness] check 3 playlist sheet: %@; symbols %@ -- %@", described(playlist),
          missing.count ? [missing componentsJoinedByString:@"; "] : @"all", missing.count || !deleteLast ? @"WRONG" : @"ok");

    // 4
    NSArray<NSArray<NSString *> *> *german = @[@[@"Zur Playlist hinzufügen", @"Zur Warteschlange hinzufügen"],
                                               @[@"Zum Album", @"Zum Künstler", @"Teilen"]];
    NSArray *kept = SGRMenuTidy(german, sg_title);
    checks++;
    if (![kept isEqualToArray:german]) failures++;
    NSLog(@"[harness] check 4 another language: %@ -- %@", described(kept), [kept isEqualToArray:german] ? @"ok" : @"WRONG (regrouped)");

    NSLog(@"[harness] menutidy checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
