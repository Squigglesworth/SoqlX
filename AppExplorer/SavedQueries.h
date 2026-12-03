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
#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

// Posted (object nil) after any change to the saved queries.
extern NSString *const SavedQueriesDidChangeNotification;
// NSUserDefaults key: an array of {name, soql} dictionaries, newest first.
extern NSString *const SavedQueriesDefaultsKey;

@interface SavedQuery : NSObject
@property (copy) NSString *name;
@property (copy) NSString *soql;
@end

@interface SavedQueries : NSObject
// For tests. nil restores standardUserDefaults.
+(void)useDefaults:(nullable NSUserDefaults *)defaults;
// In saved order, newest first. Malformed stored entries are skipped.
+(NSArray<SavedQuery *> *)all;
// Trims both; empty soql ignored; empty name becomes "Untitled query"; inserts at index 0.
+(void)addName:(NSString *)name soql:(NSString *)soql;
// Trims; an empty name or out-of-range index is ignored.
+(void)renameAtIndex:(NSUInteger)index to:(NSString *)name;
+(void)removeAtIndex:(NSUInteger)index;
// "<Object> query" from the primary FROM object, else "Untitled query".
+(NSString *)suggestedNameForSoql:(NSString *)soql;
@end

NS_ASSUME_NONNULL_END
