// MenuTidy.h says what this is for.
#import "MenuTidy.h"

typedef struct {
    const char *match;          // lower case; "^" in front: the title starts with it, else it holds it
    SGRMenuSection section;
    BOOL destructive;
    const char *symbol;
} Rule;

// First match wins, so the narrower titles come before the wider ones: "remove from this playlist" before "playlist",
// "don't play this artist" before "artist".
static const Rule kRules[] = {
    {"liked songs", SGRMenuSectionSave, NO, NULL},             // symbol by add or remove, below
    {"^like", SGRMenuSectionSave, NO, "heart"},
    {"^unlike", SGRMenuSectionSave, NO, "heart.slash"},
    {"remove from this playlist", SGRMenuSectionRemove, YES, "minus.circle"},
    {"remove from playlist", SGRMenuSectionRemove, YES, "minus.circle"},
    {"remove from your library", SGRMenuSectionRemove, YES, "minus.circle"},
    {"remove from library", SGRMenuSectionRemove, YES, "minus.circle"},
    {"delete", SGRMenuSectionRemove, YES, "trash"},
    {"leave playlist", SGRMenuSectionRemove, YES, "rectangle.portrait.and.arrow.right"},
    {"sleep timer", SGRMenuSectionOther, NO, "moon.zzz"},
    {"taste profile", SGRMenuSectionOther, NO, "person.crop.circle.badge.xmark"},
    {"don't play", SGRMenuSectionOther, NO, "nosign"},
    {"do not play", SGRMenuSectionOther, NO, "nosign"},
    {"hide", SGRMenuSectionOther, NO, "eye.slash"},
    {"snooze", SGRMenuSectionOther, NO, "zzz"},
    {"report", SGRMenuSectionOther, NO, "exclamationmark.bubble"},
    {"remove download", SGRMenuSectionSave, NO, "arrow.down.circle.fill"},
    {"download", SGRMenuSectionSave, NO, "arrow.down.circle"},
    {"remove from profile", SGRMenuSectionSave, NO, "person.crop.circle.badge.minus"},
    {"add to profile", SGRMenuSectionSave, NO, "person.crop.circle.badge.plus"},
    {"add to other playlist", SGRMenuSectionSave, NO, "text.badge.plus"},
    {"add to playlist", SGRMenuSectionSave, NO, "text.badge.plus"},
    {"add to folder", SGRMenuSectionSave, NO, "folder.badge.plus"},
    {"move to folder", SGRMenuSectionSave, NO, "folder"},
    {"add to your library", SGRMenuSectionSave, NO, "plus.circle"},
    {"add to library", SGRMenuSectionSave, NO, "plus.circle"},
    {"save to your library", SGRMenuSectionSave, NO, "plus.circle"},
    {"^unfollow", SGRMenuSectionSave, NO, "person.badge.minus"},
    {"^follow", SGRMenuSectionSave, NO, "person.badge.plus"},
    {"^unpin", SGRMenuSectionSave, NO, "pin.slash"},
    {"^pin", SGRMenuSectionSave, NO, "pin"},
    {"add to queue", SGRMenuSectionPlay, NO, "text.line.last.and.arrowtriangle.forward"},
    {"play next", SGRMenuSectionPlay, NO, "text.line.first.and.arrowtriangle.forward"},
    {"play later", SGRMenuSectionPlay, NO, "text.line.last.and.arrowtriangle.forward"},
    {"radio", SGRMenuSectionPlay, NO, "dot.radiowaves.left.and.right"},
    {"jam", SGRMenuSectionPlay, NO, "person.3"},
    {"shuffle", SGRMenuSectionPlay, NO, "shuffle"},
    {"create mix", SGRMenuSectionPlay, NO, "wand.and.stars"},
    {"queue", SGRMenuSectionGo, NO, "list.bullet"},
    {"album", SGRMenuSectionGo, NO, "square.stack"},
    {"artist", SGRMenuSectionGo, NO, "music.mic"},
    {"go to playlist", SGRMenuSectionGo, NO, "music.note.list"},
    {"go to show", SGRMenuSectionGo, NO, "mic"},
    {"go to podcast", SGRMenuSectionGo, NO, "mic"},
    {"go to episode", SGRMenuSectionGo, NO, "play.square"},
    {"credits", SGRMenuSectionGo, NO, "info.circle"},
    {"lyrics", SGRMenuSectionGo, NO, "quote.bubble"},
    {"about recommendations", SGRMenuSectionGo, NO, "questionmark.circle"},
    {"edit info", SGRMenuSectionEdit, NO, "pencil"},
    {"find info", SGRMenuSectionEdit, NO, "magnifyingglass"},
    {"edit", SGRMenuSectionEdit, NO, "pencil"},
    {"rename", SGRMenuSectionEdit, NO, "pencil"},
    {"sort", SGRMenuSectionEdit, NO, "arrow.up.arrow.down"},
    {"^mix", SGRMenuSectionEdit, NO, "slider.horizontal.3"},
    {"add songs", SGRMenuSectionEdit, NO, "plus"},
    {"add to this playlist", SGRMenuSectionEdit, NO, "plus"},
    {"invite", SGRMenuSectionEdit, NO, "person.2"},
    {"collaborat", SGRMenuSectionEdit, NO, "person.2"},
    {"make public", SGRMenuSectionEdit, NO, "globe"},
    {"make private", SGRMenuSectionEdit, NO, "lock"},
    {"make secret", SGRMenuSectionEdit, NO, "lock"},
    {"cover", SGRMenuSectionEdit, NO, "photo"},
    {"translat", SGRMenuSectionEdit, NO, "character.bubble"},
    {"spotify code", SGRMenuSectionShare, NO, "qrcode"},
    {"copy link", SGRMenuSectionShare, NO, "link"},
    {"share", SGRMenuSectionShare, NO, "square.and.arrow.up"},
    {"settings", SGRMenuSectionOther, NO, "gearshape"},
};

SGRMenuRowKind SGRMenuKindOf(NSString *title) {
    SGRMenuRowKind kind = {SGRMenuSectionOther, NO, NO, NULL};
    NSString *lower = [[title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    lower = [lower stringByReplacingOccurrencesOfString:@"’" withString:@"'"];
    if (!lower.length) return kind;
    for (size_t i = 0; i < sizeof(kRules) / sizeof(kRules[0]); i++) {
        const char *match = kRules[i].match;
        BOOL start = match[0] == '^';
        NSString *text = @(start ? match + 1 : match);
        if (start ? ![lower hasPrefix:text] : ![lower containsString:text]) continue;
        kind.section = kRules[i].section;
        kind.known = YES;
        kind.destructive = kRules[i].destructive;
        kind.symbol = kRules[i].symbol;
        if (!strcmp(match, "liked songs")) kind.symbol = [lower hasPrefix:@"remove"] ? "heart.slash" : "heart";
        return kind;
    }
    return kind;
}

NSArray<NSArray *> *SGRMenuTidy(NSArray<NSArray *> *groups, NSString *(^titleOf)(id row)) {
    NSUInteger all = 0, known = 0;
    NSMutableArray<NSMutableArray *> *sections = [NSMutableArray array];
    for (NSInteger i = 0; i < SGRMenuSectionCount; i++) [sections addObject:[NSMutableArray array]];
    for (NSArray *group in groups) {
        for (id row in group) {
            SGRMenuRowKind kind = SGRMenuKindOf(titleOf(row));
            all++;
            if (kind.known) known++;
            [sections[kind.section] addObject:row];
        }
    }
    if (!all || known * 2 < all) return groups;
    NSMutableArray<NSArray *> *tidy = [NSMutableArray array];
    for (NSMutableArray *section in sections) if (section.count) [tidy addObject:[section copy]];
    return tidy;
}
