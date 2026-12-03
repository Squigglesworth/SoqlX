# Query Builder panel (shares the inspector slot with Details)

Status: in progress. Verified only when built and screenshotted on a Mac.

## Behaviour
- The title bar's "Recent" toggle becomes "Query Builder". Query Builder and Details share the right
  column: turning one on turns the other off; turning the active one off closes the column.
- The floating Recent Queries panel is retired. Recent queries still record exactly as before.
- The panel lists three collapsible sections:
  1. **Insert Snippet**: categories, then snippets; a click inserts the snippet like the menu item.
  2. **Saved Queries**: named queries, shared by every org; a click loads it into the editor.
     "Save Current Query…" at the top of the panel names and saves the editor's text. Right-click a
     saved query: Rename…, Delete. Right-click a recent query: Save…
  3. **Recent Queries**: newest first, one line each (tooltip shows the whole query); a click loads it.
- Loading a query or inserting a snippet leaves Settings and switches to the Query view.

## Files and interfaces

### `AppExplorer/SavedQueries.h/.m` (new; app + test targets) — delegated
```objc
extern NSString *const SavedQueriesDidChangeNotification;
extern NSString *const SavedQueriesDefaultsKey;          // @"SavedQueries": [{name, soql}]
@interface SavedQuery : NSObject
@property (copy) NSString *name;  @property (copy) NSString *soql;
@end
@interface SavedQueries : NSObject
+(void)useDefaults:(nullable NSUserDefaults *)defaults;   // tests
+(NSArray<SavedQuery *> *)all;                           // in saved order, newest first
+(void)addName:(NSString *)name soql:(NSString *)soql;   // trims; empty soql ignored; empty name -> "Untitled query"; inserts at 0
+(void)renameAtIndex:(NSUInteger)index to:(NSString *)name;
+(void)removeAtIndex:(NSUInteger)index;
+(NSString *)suggestedNameForSoql:(NSString *)soql;      // "Account query" from the FROM object, else "Untitled query"
@end
```
Every change posts the notification.

### `AppExplorer/Shell/QueryBuilderView.h/.m` (new; app target) — delegated
```objc
@class QueryBuilderView, SoqlSnippet;
@protocol QueryBuilderDelegate <NSObject>
-(void)queryBuilder:(QueryBuilderView *)builder insertSnippet:(SoqlSnippet *)snippet;
-(void)queryBuilder:(QueryBuilderView *)builder loadQuery:(NSString *)soql;
-(NSString *)currentQueryForQueryBuilder:(QueryBuilderView *)builder;
-(NSArray<NSString *> *)recentQueriesForQueryBuilder:(QueryBuilderView *)builder;
@end
@interface QueryBuilderView : NSView
@property (weak) id<QueryBuilderDelegate> delegate;
-(void)reload;   // snippets (SnippetLibrary reload), saved and recent; keeps expansion and scroll
@end
```
A cell-based `SidebarOutlineView` (same rows, hover and selection as the object tree) using
`HighlightTextFieldCell`: section rows in the group style, snippet categories in the object style,
leaves in the field style. Sections start expanded.

### Orchestrator edits
- `SidebarOutlineView`: `-(void)applySidebarStyle` (what awakeFromNib does) for programmatic use.
- `QueryListController`: `@property BOOL docked` (no floating panel when YES);
  `-(NSArray<NSString *> *)recentQueries`; posts `QueryListDidChangeNotification` when the list changes.
- `DetailsController`: when docked, visibility is driven by the Explorer (KVO on windowVisible),
  and it only sets the column title while it is the visible panel.
- `ShellView`: the Recent toggle becomes "Query Builder" with an SF Symbol.
- `Explorer`: hosts both panels in `inspectorContainer`, keeps them exclusive, implements the delegate.
