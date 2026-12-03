// Copyright (c) 2025 SoqlX contributors
//
// Permission is hereby granted, free of charge, to any person obtaining a
// copy of this software and associated documentation files (the "Software"),
// to deal in the Software without restriction, including without limitation
// the rights to use, copy, modify, merge, publish, distribute, sublicense,
// and/or sell copies of the Software, and to permit persons to whom the
// Software is furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included
// in all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS
// OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.

#import "QueryBuilderView.h"
#import "SidebarOutlineView.h"
#import "HighlightTextFieldCell.h"
#import "SnippetLibrary.h"
#import "SavedQueries.h"
#import "SXControls.h"
#import "DesignTokens.h"

// MARK: Nodes

@interface QBNode : NSObject
@property (copy) NSString *key;      // stable identifier for expansion tracking
@property (copy) NSString *title;
@end
@implementation QBNode
@end

@interface QBSection : QBNode
@property (strong) NSArray *children;
@end
@implementation QBSection
@end

@interface QBCategory : QBNode
@property (strong) NSArray *children;
@end
@implementation QBCategory
@end

@interface QBSnippetLeaf : QBNode
@property (strong) SoqlSnippet *snippet;
@end
@implementation QBSnippetLeaf
@end

@interface QBSavedLeaf : QBNode
@property (assign) NSUInteger index;
@property (copy) NSString *soql;
@end
@implementation QBSavedLeaf
@end

@interface QBRecentLeaf : QBNode
@property (copy) NSString *soql;
@end
@implementation QBRecentLeaf
@end

static NSString *OneLine(NSString *s) {
    NSArray *parts = [s componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *p in parts) {
        if (p.length > 0) [words addObject:p];
    }
    return [words componentsJoinedByString:@" "];
}

// MARK: View

@interface QueryBuilderView () <NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate>
@property (strong) SidebarOutlineView *outline;
@property (strong) NSScrollView *scroll;
@property (strong) NSButton *saveButton;
@property (strong) QBSection *snippetsSection;
@property (strong) QBSection *savedSection;
@property (strong) QBSection *recentSection;
@property (strong) NSArray<QBSection *> *sections;
@property (strong) NSMutableDictionary<NSString *, QBCategory *> *categoryNodes;
@property (strong) NSMutableSet<NSString *> *expandedKeys;
@property (assign) BOOL loaded;
@end

@implementation QueryBuilderView

-(instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (!self) return nil;
    self.categoryNodes = [NSMutableDictionary dictionary];
    self.expandedKeys = [NSMutableSet set];
    self.snippetsSection = [self sectionWithKey:@"section:snippets" title:@"Insert Snippet"];
    self.savedSection = [self sectionWithKey:@"section:saved" title:@"Saved Queries"];
    self.recentSection = [self sectionWithKey:@"section:recent" title:@"Recent Queries"];
    self.sections = @[self.snippetsSection, self.savedSection, self.recentSection];
    for (QBSection *s in self.sections) [self.expandedKeys addObject:s.key];

    self.saveButton = [SXControls defaultButtonWithTitle:@"Save Current Query…" target:self action:@selector(saveCurrentQuery:)];
    [self addSubview:self.saveButton];

    self.outline = [[SidebarOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"query"];
    col.resizingMask = NSTableColumnAutoresizingMask;
    col.width = 200;   // matches the outline's initial frame; autoresizing keeps it filling the panel
    col.editable = NO;
    col.dataCell = [[HighlightTextFieldCell alloc] initTextCell:@""];
    [self.outline addTableColumn:col];
    self.outline.outlineTableColumn = col;
    self.outline.headerView = nil;
    self.outline.columnAutoresizingStyle = NSTableViewFirstColumnOnlyAutoresizingStyle;
    self.outline.dataSource = self;
    self.outline.delegate = self;
    self.outline.target = self;
    self.outline.action = @selector(outlineClicked:);
    [self.outline applySidebarStyle];

    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    menu.delegate = self;
    self.outline.menu = menu;

    self.scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    self.scroll.translatesAutoresizingMaskIntoConstraints = NO;
    self.scroll.borderType = NSNoBorder;
    self.scroll.hasVerticalScroller = YES;
    self.scroll.hasHorizontalScroller = NO;
    self.scroll.autohidesScrollers = YES;
    self.scroll.drawsBackground = YES;
    self.scroll.backgroundColor = [SXTokens surface];
    self.scroll.documentView = self.outline;
    [self addSubview:self.scroll];

    CGFloat barHeight = SXControlMD + 2 * SXSpace2;
    [NSLayoutConstraint activateConstraints:@[
        [self.saveButton.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:SXSpace2],
        [self.saveButton.topAnchor constraintEqualToAnchor:self.topAnchor constant:SXSpace2],
        [self.scroll.topAnchor constraintEqualToAnchor:self.topAnchor constant:barHeight],
        [self.scroll.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [self.scroll.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [self.scroll.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
    ]];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(savedQueriesChanged:)
                                                 name:SavedQueriesDidChangeNotification object:nil];
    return self;
}

-(void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

-(QBSection *)sectionWithKey:(NSString *)key title:(NSString *)title {
    QBSection *s = [[QBSection alloc] init];
    s.key = key;
    s.title = title;
    s.children = @[];
    return s;
}

-(void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (self.window && !self.loaded) [self reload];
}

-(void)savedQueriesChanged:(NSNotification *)note {
    [self reload];
}

// MARK: Reload

-(void)reload {
    self.loaded = YES;
    SnippetLibrary *lib = [SnippetLibrary shared];
    [lib reload];

    NSMutableArray *cats = [NSMutableArray array];
    for (NSString *name in lib.categories) {
        QBCategory *cat = self.categoryNodes[name];
        if (!cat) {
            cat = [[QBCategory alloc] init];
            cat.key = [@"category:" stringByAppendingString:name];
            cat.title = name;
            self.categoryNodes[name] = cat;
        }
        NSMutableArray *leaves = [NSMutableArray array];
        for (SoqlSnippet *sn in [lib snippetsInCategory:name]) {
            QBSnippetLeaf *leaf = [[QBSnippetLeaf alloc] init];
            leaf.key = [NSString stringWithFormat:@"snippet:%@/%@", name, sn.name];
            leaf.title = sn.name;
            leaf.snippet = sn;
            [leaves addObject:leaf];
        }
        cat.children = leaves;
        [cats addObject:cat];
    }
    self.snippetsSection.children = cats;
    self.snippetsSection.title = @"Insert Snippet";

    NSMutableArray *saved = [NSMutableArray array];
    NSUInteger i = 0;
    for (SavedQuery *q in [SavedQueries all]) {
        QBSavedLeaf *leaf = [[QBSavedLeaf alloc] init];
        leaf.key = [NSString stringWithFormat:@"saved:%lu", (unsigned long)i];
        leaf.title = q.name;
        leaf.soql = q.soql;
        leaf.index = i++;
        [saved addObject:leaf];
    }
    self.savedSection.children = saved;

    NSMutableArray *recent = [NSMutableArray array];
    NSArray<NSString *> *queries = [self.delegate recentQueriesForQueryBuilder:self] ?: @[];
    NSUInteger r = 0;
    for (NSString *soql in queries) {
        QBRecentLeaf *leaf = [[QBRecentLeaf alloc] init];
        leaf.key = [NSString stringWithFormat:@"recent:%lu", (unsigned long)r++];
        leaf.title = OneLine(soql);
        leaf.soql = soql;
        [recent addObject:leaf];
    }
    self.recentSection.children = recent;

    NSSet *wanted = [self.expandedKeys copy];
    [self.outline reloadData];
    for (QBSection *s in self.sections) {
        if ([wanted containsObject:s.key]) [self.outline expandItem:s];
        for (id child in s.children) {
            if ([child isKindOfClass:[QBCategory class]] && [wanted containsObject:[child key]]) {
                [self.outline expandItem:child];
            }
        }
    }
    self.expandedKeys = [wanted mutableCopy];
}

// MARK: Data source

-(NSArray *)childrenOf:(id)item {
    if (item == nil) return self.sections;
    if ([item isKindOfClass:[QBSection class]]) return [(QBSection *)item children];
    if ([item isKindOfClass:[QBCategory class]]) return [(QBCategory *)item children];
    return @[];
}

-(NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item {
    return (NSInteger)[self childrenOf:item].count;
}

-(id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item {
    return [self childrenOf:item][(NSUInteger)index];
}

-(BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item {
    return [item isKindOfClass:[QBSection class]] || [item isKindOfClass:[QBCategory class]];
}

-(id)outlineView:(NSOutlineView *)outlineView objectValueForTableColumn:(NSTableColumn *)tableColumn byItem:(id)item {
    return [(QBNode *)item title];
}

// MARK: Delegate

-(BOOL)outlineView:(NSOutlineView *)outlineView isGroupItem:(id)item {
    return NO;
}

-(BOOL)outlineView:(NSOutlineView *)outlineView shouldSelectItem:(id)item {
    return !([item isKindOfClass:[QBSection class]] || [item isKindOfClass:[QBCategory class]]);
}

-(NSCell *)outlineView:(NSOutlineView *)ov dataCellForTableColumn:(NSTableColumn *)tableColumn item:(id)item {
    if (tableColumn == nil) return nil;
    HighlightTextFieldCell *c = tableColumn.dataCell;
    c.icon = nil;
    c.detailText = nil;
    c.standout = NO;
    c.dimmed = NO;
    NSInteger row = [ov rowForItem:item];
    c.selectedRow = row >= 0 && [ov isRowSelected:row];
    c.stringValue = [(QBNode *)item title] ?: @"";
    if ([item isKindOfClass:[QBSection class]]) {
        c.rowStyle = SidebarRowGroup;
        c.detailText = [NSString stringWithFormat:@"%lu", (unsigned long)[self leafCountOfSection:item]];
    } else if ([item isKindOfClass:[QBCategory class]]) {
        c.rowStyle = SidebarRowObject;
    } else {
        c.rowStyle = SidebarRowField;
    }
    return c;
}

-(NSUInteger)leafCountOfSection:(QBSection *)s {
    NSUInteger n = 0;
    for (id child in s.children) {
        if ([child isKindOfClass:[QBCategory class]]) n += [[(QBCategory *)child children] count];
        else n++;
    }
    return n;
}

-(CGFloat)outlineView:(NSOutlineView *)ov heightOfRowByItem:(id)item {
    if ([item isKindOfClass:[QBSection class]]) return ov.rowHeight + 4;
    return ov.rowHeight;
}

-(NSString *)outlineView:(NSOutlineView *)ov toolTipForCell:(NSCell *)cell rect:(NSRectPointer)rect
             tableColumn:(NSTableColumn *)tableColumn item:(id)item mouseLocation:(NSPoint)mouseLocation {
    if ([item isKindOfClass:[QBSnippetLeaf class]]) {
        SoqlSnippet *sn = [(QBSnippetLeaf *)item snippet];
        if (sn.summary.length > 0) return [NSString stringWithFormat:@"%@\n\n%@", sn.summary, sn.soql];
        return sn.soql;
    }
    if ([item isKindOfClass:[QBSavedLeaf class]]) return [(QBSavedLeaf *)item soql];
    if ([item isKindOfClass:[QBRecentLeaf class]]) return [(QBRecentLeaf *)item soql];
    return nil;
}

-(void)outlineViewItemDidExpand:(NSNotification *)n {
    QBNode *node = n.userInfo[@"NSObject"];
    if (node.key) [self.expandedKeys addObject:node.key];
}

-(void)outlineViewItemDidCollapse:(NSNotification *)n {
    QBNode *node = n.userInfo[@"NSObject"];
    if (node.key) [self.expandedKeys removeObject:node.key];
}

// MARK: Click

-(void)outlineClicked:(id)sender {
    // The second click of a double-click arrives here too; act once.
    if (NSApp.currentEvent.clickCount > 1) return;
    NSInteger row = self.outline.clickedRow;
    if (row < 0) return;
    id item = [self.outline itemAtRow:row];
    if ([item isKindOfClass:[QBSection class]] || [item isKindOfClass:[QBCategory class]]) {
        // A click on the disclosure triangle has already toggled it.
        NSPoint p = [self.outline convertPoint:NSApp.currentEvent.locationInWindow fromView:nil];
        if (NSPointInRect(p, [self.outline frameOfOutlineCellAtRow:row])) return;
        if ([self.outline isItemExpanded:item]) [self.outline collapseItem:item];
        else [self.outline expandItem:item];
        return;
    }
    id<QueryBuilderDelegate> d = self.delegate;
    if ([item isKindOfClass:[QBSnippetLeaf class]]) {
        [d queryBuilder:self insertSnippet:[(QBSnippetLeaf *)item snippet]];
    } else if ([item isKindOfClass:[QBSavedLeaf class]]) {
        [d queryBuilder:self loadQuery:[(QBSavedLeaf *)item soql]];
    } else if ([item isKindOfClass:[QBRecentLeaf class]]) {
        [d queryBuilder:self loadQuery:[(QBRecentLeaf *)item soql]];
    }
    [self.outline deselectAll:nil];
}

// MARK: Save, rename

// Shows a sheet with a name field. The handler runs only when Save is chosen.
-(void)askNameWithMessage:(NSString *)message info:(NSString *)info initial:(NSString *)initial
                   button:(NSString *)button handler:(void (^)(NSString *name))handler {
    NSWindow *window = self.window;
    if (!window) return;
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = message;
    alert.informativeText = info;
    [alert addButtonWithTitle:button];
    [alert addButtonWithTitle:@"Cancel"];
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 260, 24)];
    field.stringValue = initial ?: @"";
    alert.accessoryView = field;
    [alert layout];
    alert.window.initialFirstResponder = field;
    [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        if (response == NSAlertFirstButtonReturn) handler(field.stringValue);
    }];
    [alert.window makeFirstResponder:field];
}

-(void)saveSoql:(NSString *)soql {
    [self askNameWithMessage:@"Save query"
                        info:@"Name it so you can find it under Saved Queries."
                     initial:[SavedQueries suggestedNameForSoql:soql]
                      button:@"Save"
                     handler:^(NSString *name) {
        [SavedQueries addName:name soql:soql];
    }];
}

-(void)saveCurrentQuery:(id)sender {
    NSString *text = [self.delegate currentQueryForQueryBuilder:self];
    text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (text.length == 0) {
        NSBeep();
        return;
    }
    [self saveSoql:text];
}

// MARK: Context menu

-(void)menuNeedsUpdate:(NSMenu *)menu {
    [menu removeAllItems];
    NSInteger row = self.outline.clickedRow;
    if (row < 0) return;
    id item = [self.outline itemAtRow:row];
    if ([item isKindOfClass:[QBSavedLeaf class]]) {
        NSMenuItem *rename = [menu addItemWithTitle:@"Rename…" action:@selector(renameSaved:) keyEquivalent:@""];
        rename.target = self;
        rename.representedObject = item;
        NSMenuItem *del = [menu addItemWithTitle:@"Delete" action:@selector(deleteSaved:) keyEquivalent:@""];
        del.target = self;
        del.representedObject = item;
    } else if ([item isKindOfClass:[QBRecentLeaf class]]) {
        NSMenuItem *save = [menu addItemWithTitle:@"Save…" action:@selector(saveRecent:) keyEquivalent:@""];
        save.target = self;
        save.representedObject = item;
    }
}

// The list can change while a sheet is open (another window saves a query), so find the entry
// by its name and text rather than trusting the index captured when the menu opened.
static NSUInteger QBIndexOfSaved(NSString *name, NSString *soql) {
    NSArray<SavedQuery *> *all = [SavedQueries all];
    for (NSUInteger i = 0; i < all.count; i++) {
        if ([all[i].name isEqualToString:name] && [all[i].soql isEqualToString:soql]) return i;
    }
    return NSNotFound;
}

-(void)renameSaved:(NSMenuItem *)sender {
    QBSavedLeaf *leaf = sender.representedObject;
    NSString *oldName = leaf.title ?: @"";
    NSString *soql = leaf.soql ?: @"";
    [self askNameWithMessage:@"Rename query"
                        info:@"Enter a new name for this saved query."
                     initial:oldName
                      button:@"Rename"
                     handler:^(NSString *name) {
        NSUInteger i = QBIndexOfSaved(oldName, soql);
        if (i != NSNotFound) [SavedQueries renameAtIndex:i to:name];
    }];
}

-(void)deleteSaved:(NSMenuItem *)sender {
    QBSavedLeaf *leaf = sender.representedObject;
    NSUInteger i = QBIndexOfSaved(leaf.title ?: @"", leaf.soql ?: @"");
    if (i != NSNotFound) [SavedQueries removeAtIndex:i];
}

-(void)saveRecent:(NSMenuItem *)sender {
    QBRecentLeaf *leaf = sender.representedObject;
    NSString *text = [leaf.soql stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (text.length == 0) {
        NSBeep();
        return;
    }
    [self saveSoql:text];
}

@end
