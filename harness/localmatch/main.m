// Finding a local file's names online (Shared/LocalFiles/LocalMatch.m), on catalog answers written out here the way
// the iTunes Search API gives them. Checks:
//   1 filename-style titles cleaned for the search
//   2 the version whose length matches the file wins over the same song at another length and over a cover version
//   3 only a near-certain match is applied without asking: not one with the wrong length, not one with no artist
//   4 the same entry twice is offered once, and covers are asked for at full size
//   5 songs added from the Files app: audio only, and a name already taken gets " 2" rather than replacing it
//   6 a song played from a list (its URI with Spotify's "#..." after it) finds its edit; rows find their cover by
//     title, a playing row's dots and case aside; a title two songs share with different covers finds none
// The log ends with "localmatch checks: n of 6 right -- PASS".
#import <UIKit/UIKit.h>
#import "Shared/LocalFiles/LocalMatch.h"

static NSDictionary *song(NSString *title, NSString *artist, NSString *album, NSInteger ms) {
    return @{@"trackName": title, @"artistName": artist, @"collectionName": album, @"trackTimeMillis": @(ms),
             @"artworkUrl100": @"https://is1-ssl.mzstatic.com/image/thumb/Music/x/100x100bb.jpg"};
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
    NSDictionary<NSString *, NSString *> *titles = @{
        @"01 - Blinding Lights (Official Video)": @"Blinding Lights",
        @"07. Midnight City [HQ]": @"Midnight City",
        @"Bad_Guy (Lyrics)": @"Bad Guy",
        @"Levitating (feat. DaBaby)": @"Levitating (feat. DaBaby)",
        @"Halo (Live)": @"Halo (Live)",
        @"22": @"22",
        @"99 Problems": @"99 Problems",
        @"3 - Song 2 (Official Audio) [4K]": @"Song 2",
    };
    NSMutableArray<NSString *> *wrong = [NSMutableArray array];
    for (NSString *raw in titles) {
        NSString *clean = SGLocalFileCleanTitle(raw);
        if (![clean isEqualToString:titles[raw]]) [wrong addObject:[NSString stringWithFormat:@"\"%@\" -> \"%@\", want \"%@\"", raw, clean, titles[raw]]];
    }
    checks++;
    if (wrong.count) failures++;
    NSLog(@"[harness] check 1 titles cleaned: %lu cases -- %@", (unsigned long)titles.count,
          wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

    // 2
    NSArray *results = @[
        song(@"Blinding Lights", @"Piano Covers Club", @"Pop Piano Hits", 262000),
        song(@"Blinding Lights", @"The Weeknd", @"After Hours", 200040),
        song(@"Blinding Lights (Extended Version)", @"The Weeknd", @"Blinding Lights - Single", 262500),
        song(@"Save Your Tears", @"The Weeknd", @"After Hours", 215000),
    ];
    NSArray<NSDictionary *> *ranked = SGLocalFileRankMatches(results, @"01 - Blinding Lights (Official Audio)", @"The Weeknd", 262);
    NSDictionary *best = ranked.firstObject;
    BOOL extended = [best[@"title"] isEqualToString:@"Blinding Lights (Extended Version)"] && [best[@"artist"] isEqualToString:@"The Weeknd"];
    NSArray<NSDictionary *> *albumLength = SGLocalFileRankMatches(results, @"Blinding Lights", @"The Weeknd", 200);
    BOOL album = [albumLength.firstObject[@"album"] isEqualToString:@"After Hours"]
        && [albumLength.firstObject[@"title"] isEqualToString:@"Blinding Lights"];
    checks++;
    if (!extended || !album) failures++;
    NSLog(@"[harness] check 2 ranked: 4:22 file -> %@ by %@ (%.2f); 3:20 file -> %@ on %@ -- %@", best[@"title"], best[@"artist"],
          [best[@"score"] doubleValue], albumLength.firstObject[@"title"], albumLength.firstObject[@"album"],
          extended && album ? @"ok" : @"WRONG");

    // 3
    BOOL sure = SGLocalFileMatchConfident(best, 262);
    BOOL wrongLength = SGLocalFileMatchConfident(SGLocalFileRankMatches(results, @"Blinding Lights", @"The Weeknd", 300).firstObject, 300);
    BOOL noArtist = SGLocalFileMatchConfident(SGLocalFileRankMatches(results, @"Blinding Lights", nil, 262).firstObject, 262);
    BOOL otherSong = SGLocalFileMatchConfident(SGLocalFileRankMatches(@[results[3]], @"Blinding Lights", @"The Weeknd", 215).firstObject, 215);
    checks++;
    if (!sure || wrongLength || noArtist || otherSong) failures++;
    NSLog(@"[harness] check 3 applied without asking: right one %d, wrong length %d, no artist %d, another song %d -- %@",
          sure, wrongLength, noArtist, otherSong, sure && !wrongLength && !noArtist && !otherSong ? @"ok" : @"WRONG");

    // 4
    NSArray *twice = [results arrayByAddingObject:results[1]];
    NSArray<NSDictionary *> *once = SGLocalFileRankMatches(twice, @"Blinding Lights", @"The Weeknd", 200);
    BOOL big = [once.firstObject[@"artwork"] containsString:@"1200x1200bb"];
    checks++;
    if (once.count != results.count || !big) failures++;
    NSLog(@"[harness] check 4 %lu answers for %lu entries, cover %@ -- %@", (unsigned long)once.count, (unsigned long)twice.count,
          once.firstObject[@"artwork"], once.count == results.count && big ? @"ok" : @"WRONG");

    // 5
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *docs = [root stringByAppendingPathComponent:@"Documents"], *picked = [root stringByAppendingPathComponent:@"Inbox"];
    [NSFileManager.defaultManager createDirectoryAtPath:docs withIntermediateDirectories:YES attributes:nil error:nil];
    [NSFileManager.defaultManager createDirectoryAtPath:picked withIntermediateDirectories:YES attributes:nil error:nil];
    [@"mine" writeToFile:[docs stringByAppendingPathComponent:@"Song.mp3"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSMutableArray<NSURL *> *pickedFiles = [NSMutableArray array];
    for (NSString *name in @[@"Song.mp3", @"Other.M4A", @"notes.txt"]) {
        NSString *path = [picked stringByAppendingPathComponent:name];
        [name writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [pickedFiles addObject:[NSURL fileURLWithPath:path]];
    }
    NSArray<NSString *> *skipped = nil;
    NSArray<NSString *> *placed = SGLocalFilePlaceImports(pickedFiles, docs, &skipped);
    NSString *kept = [NSString stringWithContentsOfFile:[docs stringByAppendingPathComponent:@"Song.mp3"] encoding:NSUTF8StringEncoding error:nil];
    NSString *second = [NSString stringWithContentsOfFile:[docs stringByAppendingPathComponent:@"Song 2.mp3"] encoding:NSUTF8StringEncoding error:nil];
    BOOL placedRight = [placed isEqualToArray:@[@"Song 2.mp3", @"Other.M4A"]] && [skipped isEqualToArray:@[@"notes.txt"]]
        && [kept isEqualToString:@"mine"] && [second isEqualToString:@"Song.mp3"]
        && ![NSFileManager.defaultManager fileExistsAtPath:[docs stringByAppendingPathComponent:@"notes.txt"]];
    checks++;
    if (!placedRight) failures++;
    NSLog(@"[harness] check 5 songs added: %@, left %@, the song already there %@ -- %@", [placed componentsJoinedByString:@", "],
          [skipped componentsJoinedByString:@", "], kept, placedRight ? @"ok" : @"WRONG");
    [NSFileManager.defaultManager removeItemAtPath:root error:nil];

    // 6
    NSString *played = SGLocalFileBaseURI(@"spotify:local:::Death+Metal:59#1796051801398");
    NSDictionary *edits = @{
        @"spotify:local:::Death+Metal:59": @{@"cover": @"death.jpg"},
        @"spotify:local:Yeat::Out+the+way:150": @{@"title": @"Out thë way", @"cover": @"yeat.jpg"},
        @"spotify:local:::Intro:30": @{@"cover": @"one.jpg"},
        @"spotify:local:Other::Intro:41": @{@"cover": @"two.jpg"},
        @"spotify:local:::Plain:20": @{@"title": @"Plain"},
    };
    NSDictionary *byTitle = SGLocalFileCoversByTitle(edits, ^NSString *(NSString *uri) {
        NSArray *parts = [uri componentsSeparatedByString:@":"];
        return parts.count > 4 ? [parts[4] stringByReplacingOccurrencesOfString:@"+" withString:@" "] : nil;
    });
    NSString *row = byTitle[SGLocalFileTitleKey(@"… Death Metal")];
    NSString *accented = byTitle[SGLocalFileTitleKey(@"OUT THE WAY")];
    BOOL titled = [played isEqualToString:@"spotify:local:::Death+Metal:59"]
        && [SGLocalFileBaseURI(@"spotify:track:abc#x") isEqualToString:@"spotify:track:abc#x"]
        && [row isEqualToString:@"death.jpg"] && [accented isEqualToString:@"yeat.jpg"]
        && !byTitle[SGLocalFileTitleKey(@"Intro")] && !byTitle[SGLocalFileTitleKey(@"Plain")];
    checks++;
    if (!titled) failures++;
    NSLog(@"[harness] check 6 played from a list: %@; rows: playing row %@, accents %@, shared title %@ -- %@", played, row, accented,
          byTitle[SGLocalFileTitleKey(@"Intro")] ?: @"none", titled ? @"ok" : @"WRONG");

    NSLog(@"[harness] localmatch checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
