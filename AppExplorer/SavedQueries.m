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
#import "SavedQueries.h"
#import "RecentObjects.h"

NSString *const SavedQueriesDidChangeNotification = @"SavedQueriesDidChangeNotification";
NSString *const SavedQueriesDefaultsKey = @"SavedQueries";
static NSString *const kNameKey = @"name";
static NSString *const kSoqlKey = @"soql";
static NSString *const kUntitled = @"Untitled query";

static NSUserDefaults *sSavedQueriesDefaultsOverride = nil;

static NSUserDefaults *SavedQueriesDefaults(void) {
    return sSavedQueriesDefaultsOverride ? sSavedQueriesDefaultsOverride : [NSUserDefaults standardUserDefaults];
}

static NSString *SQTrim(NSString *s) {
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

// Valid stored entries only (dictionaries with string name and string soql).
static NSArray<NSDictionary *> *SQStoredEntries(void) {
    id raw = [SavedQueriesDefaults() objectForKey:SavedQueriesDefaultsKey];
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    if (![raw isKindOfClass:[NSArray class]]) return out;
    for (id item in (NSArray *)raw) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        id name = [(NSDictionary *)item objectForKey:kNameKey];
        id soql = [(NSDictionary *)item objectForKey:kSoqlKey];
        if (![name isKindOfClass:[NSString class]] || ![soql isKindOfClass:[NSString class]]) continue;
        [out addObject:(NSDictionary *)item];
    }
    return out;
}

static void SQSave(NSArray<NSDictionary *> *entries) {
    [SavedQueriesDefaults() setObject:entries forKey:SavedQueriesDefaultsKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:SavedQueriesDidChangeNotification object:nil];
}

@implementation SavedQuery
@end

@implementation SavedQueries

+(void)useDefaults:(NSUserDefaults *)defaults {
    sSavedQueriesDefaultsOverride = defaults;
}

+(NSArray<SavedQuery *> *)all {
    NSMutableArray<SavedQuery *> *result = [NSMutableArray array];
    for (NSDictionary *entry in SQStoredEntries()) {
        SavedQuery *q = [[SavedQuery alloc] init];
        q.name = entry[kNameKey];
        q.soql = entry[kSoqlKey];
        [result addObject:q];
    }
    return result;
}

+(void)addName:(NSString *)name soql:(NSString *)soql {
    NSString *trimmedSoql = SQTrim(soql ? soql : @"");
    if (trimmedSoql.length == 0) return;
    NSString *trimmedName = SQTrim(name ? name : @"");
    if (trimmedName.length == 0) trimmedName = kUntitled;
    NSMutableArray<NSDictionary *> *entries = [SQStoredEntries() mutableCopy];
    [entries insertObject:@{kNameKey: trimmedName, kSoqlKey: trimmedSoql} atIndex:0];
    SQSave(entries);
}

+(void)renameAtIndex:(NSUInteger)index to:(NSString *)name {
    NSString *trimmedName = SQTrim(name ? name : @"");
    if (trimmedName.length == 0) return;
    NSMutableArray<NSDictionary *> *entries = [SQStoredEntries() mutableCopy];
    if (index >= entries.count) return;
    NSDictionary *old = entries[index];
    entries[index] = @{kNameKey: trimmedName, kSoqlKey: old[kSoqlKey]};
    SQSave(entries);
}

+(void)removeAtIndex:(NSUInteger)index {
    NSMutableArray<NSDictionary *> *entries = [SQStoredEntries() mutableCopy];
    if (index >= entries.count) return;
    [entries removeObjectAtIndex:index];
    SQSave(entries);
}

+(NSString *)suggestedNameForSoql:(NSString *)soql {
    NSString *object = [RecentObjects primaryObjectInQuery:soql ? soql : @""];
    if (object.length == 0) return kUntitled;
    return [NSString stringWithFormat:@"%@ query", object];
}

@end
