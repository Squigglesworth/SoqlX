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
#import <XCTest/XCTest.h>
#import <Cocoa/Cocoa.h>
#import "SavedQueries.h"

@interface SavedQueriesTests : XCTestCase
@property (strong) NSUserDefaults *suite;
@end

@implementation SavedQueriesTests

static NSString *const kSavedQueriesSuiteName = @"SoqlXSavedQueriesTests";

-(void)setUp {
    [super setUp];
    self.suite = [[NSUserDefaults alloc] initWithSuiteName:kSavedQueriesSuiteName];
    [self.suite removePersistentDomainForName:kSavedQueriesSuiteName];
    [SavedQueries useDefaults:self.suite];
}

-(void)tearDown {
    [self.suite removePersistentDomainForName:kSavedQueriesSuiteName];
    [SavedQueries useDefaults:nil];
    self.suite = nil;
    [super tearDown];
}

-(void)testAddAndAllNewestFirst {
    [SavedQueries addName:@"First" soql:@"select id from Account"];
    [SavedQueries addName:@"Second" soql:@"select id from Contact"];
    NSArray<SavedQuery *> *all = [SavedQueries all];
    XCTAssertEqual(all.count, (NSUInteger)2);
    XCTAssertEqualObjects(all[0].name, @"Second");
    XCTAssertEqualObjects(all[0].soql, @"select id from Contact");
    XCTAssertEqualObjects(all[1].name, @"First");
}

-(void)testAddTrims {
    [SavedQueries addName:@"  My query \n" soql:@"\n select id from Account  "];
    SavedQuery *q = [SavedQueries all].firstObject;
    XCTAssertEqualObjects(q.name, @"My query");
    XCTAssertEqualObjects(q.soql, @"select id from Account");
}

-(void)testEmptySoqlIgnored {
    [SavedQueries addName:@"Name" soql:@"   "];
    XCTAssertEqual([SavedQueries all].count, (NSUInteger)0);
}

-(void)testEmptyNameDefaultsToUntitled {
    [SavedQueries addName:@"  " soql:@"select id from Account"];
    XCTAssertEqualObjects([SavedQueries all].firstObject.name, @"Untitled query");
}

-(void)testRenameValid {
    [SavedQueries addName:@"A" soql:@"select id from Account"];
    [SavedQueries renameAtIndex:0 to:@"  Renamed "];
    SavedQuery *q = [SavedQueries all].firstObject;
    XCTAssertEqualObjects(q.name, @"Renamed");
    XCTAssertEqualObjects(q.soql, @"select id from Account");
}

-(void)testRenameEmptyIgnored {
    [SavedQueries addName:@"A" soql:@"select id from Account"];
    [SavedQueries renameAtIndex:0 to:@"   "];
    XCTAssertEqualObjects([SavedQueries all].firstObject.name, @"A");
}

-(void)testRenameOutOfRangeIgnored {
    [SavedQueries addName:@"A" soql:@"select id from Account"];
    [SavedQueries renameAtIndex:5 to:@"B"];
    XCTAssertEqual([SavedQueries all].count, (NSUInteger)1);
    XCTAssertEqualObjects([SavedQueries all].firstObject.name, @"A");
}

-(void)testRemoveValid {
    [SavedQueries addName:@"A" soql:@"select id from Account"];
    [SavedQueries addName:@"B" soql:@"select id from Contact"];
    [SavedQueries removeAtIndex:0];
    NSArray<SavedQuery *> *all = [SavedQueries all];
    XCTAssertEqual(all.count, (NSUInteger)1);
    XCTAssertEqualObjects(all[0].name, @"A");
}

-(void)testRemoveOutOfRangeIgnored {
    [SavedQueries addName:@"A" soql:@"select id from Account"];
    [SavedQueries removeAtIndex:3];
    XCTAssertEqual([SavedQueries all].count, (NSUInteger)1);
}

-(void)testMalformedStoredEntriesSkipped {
    NSArray *stored = @[
        @{@"name": @"Good", @"soql": @"select id from Account"},
        @"not a dictionary",
        @{@"name": @"No soql"},
        @{@"soql": @"select id from Contact"},
        @{@"name": @(5), @"soql": @"select id from Lead"},
        @{@"name": @"Also good", @"soql": @"select id from Lead"}
    ];
    [self.suite setObject:stored forKey:SavedQueriesDefaultsKey];
    NSArray<SavedQuery *> *all = [SavedQueries all];
    XCTAssertEqual(all.count, (NSUInteger)2);
    XCTAssertEqualObjects(all[0].name, @"Good");
    XCTAssertEqualObjects(all[1].name, @"Also good");
}

-(void)testNotificationPostedOnChanges {
    __block NSUInteger count = 0;
    id token = [[NSNotificationCenter defaultCenter] addObserverForName:SavedQueriesDidChangeNotification
                                                                 object:nil
                                                                  queue:nil
                                                             usingBlock:^(NSNotification *note) {
        count++;
    }];
    [SavedQueries addName:@"A" soql:@"select id from Account"];
    XCTAssertEqual(count, (NSUInteger)1);
    [SavedQueries renameAtIndex:0 to:@"B"];
    XCTAssertEqual(count, (NSUInteger)2);
    [SavedQueries removeAtIndex:0];
    XCTAssertEqual(count, (NSUInteger)3);
    [[NSNotificationCenter defaultCenter] removeObserver:token];
}

-(void)testSuggestedNameSimple {
    XCTAssertEqualObjects([SavedQueries suggestedNameForSoql:@"select id from Account"], @"Account query");
}

-(void)testSuggestedNameWithSubquery {
    NSString *soql = @"select Id, (select Id from Contacts) from Account where Name = 'x'";
    XCTAssertEqualObjects([SavedQueries suggestedNameForSoql:soql], @"Account query");
}

-(void)testSuggestedNameSoslIsUntitled {
    XCTAssertEqualObjects([SavedQueries suggestedNameForSoql:@"find {x}"], @"Untitled query");
}

@end
