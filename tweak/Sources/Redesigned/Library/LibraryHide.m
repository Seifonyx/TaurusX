// LibraryHide.h says what this is and why it is done in the layout.
//
// The list's own layout object is given a subclass of its class made at run time (as KVO does), whose answers are
// the class's own with the hidden rows taken out: every element after a hidden row moved up by that row's slot (its
// height and the spacing to the next row), the hidden row's cell hidden, the content that much shorter. A rect asked
// for is widened by the slots taken out before the class's own answer is read, so the rows moved into it are there.
#import <objc/runtime.h>
#import "LibraryHide.h"

NSNotificationName const SGRLibraryHiddenDidChangeNotification = @"spotifyglass.redesign.library.hiddenChanged";

static const NSUInteger kSeenMost = 300;
static char kTitlesKey, kOriginalKey;

static NSString *keyFor(NSString *title) {
    return [SGRKeyLibraryHiddenPrefix stringByAppendingString:title ?: @""];
}

BOOL SGRLibraryIsHidden(NSString *title) {
    return title.length && [NSUserDefaults.standardUserDefaults boolForKey:keyFor(title)];
}

void SGRLibrarySetHidden(NSString *title, BOOL hidden) {
    if (!title.length) return;
    if (hidden) [NSUserDefaults.standardUserDefaults setBool:YES forKey:keyFor(title)];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:keyFor(title)];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryHiddenDidChangeNotification object:title];
}

NSArray<NSString *> *SGRLibrarySeenTitles(void) {
    NSArray *seen = [NSUserDefaults.standardUserDefaults arrayForKey:SGRKeyLibrarySeenTitles];
    return [seen isKindOfClass:NSArray.class] ? seen : @[];
}

static void noteSeen(NSString *title) {
    static NSMutableArray<NSString *> *seen;
    if (!seen) seen = [SGRLibrarySeenTitles() mutableCopy];
    NSUInteger at = [seen indexOfObject:title];
    if (at == 0) return;
    if (at != NSNotFound) [seen removeObjectAtIndex:at];
    [seen insertObject:title atIndex:0];
    while (seen.count > kSeenMost) [seen removeLastObject];
    [NSUserDefaults.standardUserDefaults setObject:seen forKey:SGRKeyLibrarySeenTitles];
}

#pragma mark - the layout

// A hidden row's place: where it starts and how much is taken out with it.
@interface SGRHiddenSlot : NSObject
@property (nonatomic) NSIndexPath *path;
@property (nonatomic) CGFloat y, slot;
@end
@implementation SGRHiddenSlot
@end

static Class originalOf(UICollectionViewLayout *layout) {
    return objc_getAssociatedObject(object_getClass(layout), &kOriginalKey);
}

static UICollectionViewLayoutAttributes *superItem(UICollectionViewLayout *layout, NSIndexPath *path) {
    Class original = originalOf(layout);
    SEL selector = @selector(layoutAttributesForItemAtIndexPath:);
    IMP imp = original ? class_getMethodImplementation(original, selector) : NULL;
    return imp ? ((UICollectionViewLayoutAttributes *(*)(id, SEL, NSIndexPath *))imp)(layout, selector, path) : nil;
}

static NSArray<SGRHiddenSlot *> *slotsOf(UICollectionViewLayout *layout) {
    UICollectionView *list = layout.collectionView;
    NSDictionary<NSIndexPath *, NSString *> *titles = list ? objc_getAssociatedObject(list, &kTitlesKey) : nil;
    if (!titles.count) return @[];
    NSMutableArray<SGRHiddenSlot *> *slots = [NSMutableArray array];
    NSInteger sections = list.numberOfSections;
    for (NSIndexPath *path in titles) {
        if (!SGRLibraryIsHidden(titles[path])) continue;
        if (path.section >= sections || path.item >= [list numberOfItemsInSection:path.section]) continue;
        UICollectionViewLayoutAttributes *row = superItem(layout, path);
        // One column only: in a grid the rows beside it would be moved up too.
        if (!row || row.frame.size.width < list.bounds.size.width * 0.7) continue;
        CGFloat slot = row.frame.size.height;
        if (path.item + 1 < [list numberOfItemsInSection:path.section]) {
            UICollectionViewLayoutAttributes *next = superItem(layout, [NSIndexPath indexPathForItem:path.item + 1 inSection:path.section]);
            CGFloat gap = next ? CGRectGetMinY(next.frame) - CGRectGetMaxY(row.frame) : 0;
            if (gap > 0 && gap < 64) slot += gap;
        }
        SGRHiddenSlot *hidden = [SGRHiddenSlot new];
        hidden.path = path;
        hidden.y = CGRectGetMinY(row.frame);
        hidden.slot = slot;
        [slots addObject:hidden];
    }
    return slots;
}

static CGFloat shiftAbove(NSArray<SGRHiddenSlot *> *slots, CGFloat y, NSIndexPath *except) {
    CGFloat shift = 0;
    for (SGRHiddenSlot *slot in slots)
        if (slot.y < y - 0.5 && ![slot.path isEqual:except]) shift += slot.slot;
    return shift;
}

static UICollectionViewLayoutAttributes *moved(UICollectionViewLayoutAttributes *attributes, NSArray<SGRHiddenSlot *> *slots) {
    if (!attributes || !slots.count) return attributes;
    UICollectionViewLayoutAttributes *copy = [attributes copy];
    BOOL cell = copy.representedElementCategory == UICollectionElementCategoryCell;
    NSIndexPath *path = cell ? copy.indexPath : nil;
    BOOL hidden = NO;
    if (path) for (SGRHiddenSlot *slot in slots) if ([slot.path isEqual:path]) hidden = YES;
    CGRect frame = copy.frame;
    frame.origin.y -= shiftAbove(slots, CGRectGetMinY(attributes.frame), path);
    copy.frame = frame;
    if (hidden) {
        copy.hidden = YES;
        copy.alpha = 0;
    }
    return copy;
}

static NSArray *hidingElementsInRect(UICollectionViewLayout *self, SEL _cmd, CGRect rect) {
    Class original = originalOf(self);
    IMP imp = class_getMethodImplementation(original, _cmd);
    NSArray<SGRHiddenSlot *> *slots = slotsOf(self);
    if (!slots.count) return ((NSArray *(*)(id, SEL, CGRect))imp)(self, _cmd, rect);
    CGFloat taken = 0;
    for (SGRHiddenSlot *slot in slots) taken += slot.slot;
    CGRect wider = rect;
    wider.size.height += taken;
    NSArray<UICollectionViewLayoutAttributes *> *all = ((NSArray *(*)(id, SEL, CGRect))imp)(self, _cmd, wider);
    NSMutableArray *shown = [NSMutableArray arrayWithCapacity:all.count];
    for (UICollectionViewLayoutAttributes *attributes in all) {
        UICollectionViewLayoutAttributes *placed = moved(attributes, slots);
        if (CGRectIntersectsRect(placed.frame, rect)) [shown addObject:placed];
    }
    return shown;
}

static UICollectionViewLayoutAttributes *hidingItem(UICollectionViewLayout *self, SEL _cmd, NSIndexPath *path) {
    IMP imp = class_getMethodImplementation(originalOf(self), _cmd);
    return moved(((UICollectionViewLayoutAttributes *(*)(id, SEL, NSIndexPath *))imp)(self, _cmd, path), slotsOf(self));
}

static UICollectionViewLayoutAttributes *hidingSupplementary(UICollectionViewLayout *self, SEL _cmd, NSString *kind, NSIndexPath *path) {
    IMP imp = class_getMethodImplementation(originalOf(self), _cmd);
    return moved(((UICollectionViewLayoutAttributes *(*)(id, SEL, NSString *, NSIndexPath *))imp)(self, _cmd, kind, path), slotsOf(self));
}

static CGSize hidingContentSize(UICollectionViewLayout *self, SEL _cmd) {
    IMP imp = class_getMethodImplementation(originalOf(self), _cmd);
    CGSize size = ((CGSize (*)(id, SEL))imp)(self, _cmd);
    for (SGRHiddenSlot *slot in slotsOf(self)) size.height -= slot.slot;
    size.height = MAX(0, size.height);
    return size;
}

static Class hidingClassFor(Class original) {
    if (objc_getAssociatedObject(original, &kOriginalKey)) return original;   // already ours
    NSString *name = [@"SGRHiding_" stringByAppendingString:NSStringFromClass(original)];
    Class made = NSClassFromString(name);
    if (made) return made;
    made = objc_allocateClassPair(original, name.UTF8String, 0);
    if (!made) return nil;
    class_addMethod(made, @selector(layoutAttributesForElementsInRect:), (IMP)hidingElementsInRect, "@@:{CGRect={CGPoint=dd}{CGSize=dd}}");
    class_addMethod(made, @selector(layoutAttributesForItemAtIndexPath:), (IMP)hidingItem, "@@:@");
    class_addMethod(made, @selector(layoutAttributesForSupplementaryViewOfKind:atIndexPath:), (IMP)hidingSupplementary, "@@:@@");
    class_addMethod(made, @selector(collectionViewContentSize), (IMP)hidingContentSize, "{CGSize=dd}@:");
    objc_registerClassPair(made);
    objc_setAssociatedObject(made, &kOriginalKey, original, OBJC_ASSOCIATION_ASSIGN);
    return made;
}

static void attach(UICollectionView *list) {
    UICollectionViewLayout *layout = list.collectionViewLayout;
    if (!layout) return;
    Class current = object_getClass(layout);
    if (objc_getAssociatedObject(current, &kOriginalKey)) return;
    // A layout KVO has already subclassed is left alone: two run-time subclasses of one object do not mix.
    if ([NSStringFromClass(current) hasPrefix:@"NSKVONotifying_"]) return;
    Class hiding = hidingClassFor(current);
    if (hiding) object_setClass(layout, hiding);
}

static void watchChanges(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:SGRLibraryHiddenDidChangeNotification object:nil
                                                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            for (UIWindowScene *scene in UIApplication.sharedApplication.connectedScenes) {
                if (![scene isKindOfClass:UIWindowScene.class]) continue;
                for (UIWindow *window in scene.windows) {
                    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:window];
                    while (queue.count) {
                        UIView *view = queue.lastObject;
                        [queue removeLastObject];
                        if ([view isKindOfClass:UICollectionView.class] && objc_getAssociatedObject(view, &kTitlesKey))
                            [((UICollectionView *)view).collectionViewLayout invalidateLayout];
                        [queue addObjectsFromArray:view.subviews];
                    }
                }
            }
        }];
    });
}

void SGRLibraryHideNoteCell(UICollectionView *list, UICollectionViewCell *cell, NSString *title) {
    if (!list || !cell || !title.length) return;
    NSIndexPath *path = [list indexPathForCell:cell];
    if (!path) return;
    watchChanges();
    noteSeen(title);
    NSMutableDictionary<NSIndexPath *, NSString *> *titles = objc_getAssociatedObject(list, &kTitlesKey);
    if (!titles) {
        titles = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(list, &kTitlesKey, titles, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    attach(list);
    NSString *before = titles[path];
    if ([before isEqualToString:title]) return;
    // Another row is here now (the list's data changed): what the layout hides is put right.
    BOOL matters = SGRLibraryIsHidden(title) || (before && SGRLibraryIsHidden(before));
    for (NSIndexPath *other in titles.allKeys)
        if ([titles[other] isEqualToString:title] && ![other isEqual:path]) [titles removeObjectForKey:other];
    titles[path] = title;
    if (matters) [list.collectionViewLayout invalidateLayout];
}
