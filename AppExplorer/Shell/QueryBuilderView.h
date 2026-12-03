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

@class QueryBuilderView, SoqlSnippet;

@protocol QueryBuilderDelegate <NSObject>
-(void)queryBuilder:(QueryBuilderView *)builder insertSnippet:(SoqlSnippet *)snippet;
-(void)queryBuilder:(QueryBuilderView *)builder loadQuery:(NSString *)soql;
-(NSString *)currentQueryForQueryBuilder:(QueryBuilderView *)builder;
-(NSArray<NSString *> *)recentQueriesForQueryBuilder:(QueryBuilderView *)builder;
@end

// The Query Builder panel: snippets, saved queries and recent queries in one collapsible list.
@interface QueryBuilderView : NSView

@property (weak, nullable) id<QueryBuilderDelegate> delegate;

// Re-reads snippets, saved and recent queries. Keeps expansion state.
-(void)reload;

@end

NS_ASSUME_NONNULL_END
