// Copyright (c) 2006,2012,2014,2018 Simon Fell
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
//

#import "SchemaView.h"
#import "SObjectBox.h"
#import "DataSources.h"
#import "Explorer.h"
#import "WeightedSObject.h"
#import <ZKSforce/ZKChildRelationship.h>
#import <ZKSforce/ZKDescribeSObject.h>
#import "ZKDescribe_Reporting.h"
#import "DescribeExtras.h"
#import "DesignTokens.h"

@interface SchemaView ()
- (NSArray *)childSObjectsSkipping:(NSArray *)toSkip;
@property (readonly, copy) NSArray *foreignKeySObjects;
- (NSArray *)createSObjectBoxes:(NSArray *)sobjects withColor:(NSColor *)aColor;
@property (strong) SObjectBox *dragBox;       // box under the pointer at mouse down
@property (assign) NSPoint dragStart;
@property (assign) NSPoint dragBoxOrigin;
@property (assign) BOOL dragging;
@property (assign) BOOL settingUpBoxes;       // suppresses per-box relayout while a graph is built
@end


@interface NSBezierPath (Intersections)
- (float)xIntersectionForY:(float)y;
@end

@implementation NSBezierPath (Intersections)
- (float)xIntersectionForY:(float)y {
    NSPoint point[3];
    NSPoint startPos;
    [self elementAtIndex:0 associatedPoints:point];
    startPos = point[0];
    int idx;
    for (idx = 1; idx < self.elementCount; idx++) {
        [self elementAtIndex:idx associatedPoints:point];
        if ((y >= startPos.y) && (y <= point[0].y)) {
            return startPos.x + (((y - startPos.y) / (point[0].y - startPos.y)) * (point[0].x - startPos.x));
        }
        startPos = point[0];
    }
    return startPos.x;
}
@end


@implementation SchemaView

@synthesize describesDataSource=describes, isPrinting;

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

// Printing
- (void)print:(id)sender {
    self.isPrinting = YES;
    NSPrintOperation *pop = [NSPrintOperation printOperationWithView:self];
    pop.printInfo.verticalPagination = NSFitPagination;
    pop.printInfo.horizontalPagination = NSFitPagination;
    // Print in the light appearance so the tokens give dark text on light boxes, whatever the screen uses.
    NSAppearance *saved = self.appearance;
    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    [pop runOperation];
    self.appearance = saved;
    self.isPrinting = NO;
}

// NSView
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        primaryColor = [NSColor colorNamed:@"schema.primary"];
        foreignKeyColor = [NSColor colorNamed:@"schema.parent"];
        childRelColor = [NSColor colorNamed:@"schema.child"];
        self.isPrinting = NO;
        
        NSSize sz = NSMakeSize(200, 100);
        NSPoint pt = NSMakePoint(NSMidX(frame) - sz.width/2, NSMidY(frame) - sz.height/2);
        NSRect rect = NSMakeRect(pt.x, pt.y, sz.width,sz.height);
        centralBox = [[SObjectBox alloc] initWithFrame:rect andView:self];
        centralBox.color = primaryColor;
        [self.superview setPostsBoundsChangedNotifications: YES];
        [[NSNotificationCenter defaultCenter] addObserver:self
                    selector: @selector(boundsDidChangeNotification:)
                    name: NSViewBoundsDidChangeNotification
                    object: self.superview];
    }
    return self;
}

- (void) boundsDidChangeNotification:(NSNotification *)notification {
    [centralBox resetTrackingRect];
    [foreignKeys makeObjectsPerformSelector:@selector(resetTrackingRect)];
    [children makeObjectsPerformSelector:@selector(resetTrackingRect)];
} 

// Edges are neutral line-strong at 1pt, master-detail at 2pt (thickness, not hue, tells them
// apart). The edges of the box under the pointer turn accent-ink and thicken to 2pt.
- (void)drawRelationshipLine:(SObjectBox *)relBox fieldNameOnPrimarySObject:(NSString *)primaryField fieldNameOnRelatedSObject:(NSString *)secondaryField masterDetail:(BOOL)masterDetail {
    if (relBox == nil) return;
    NSBezierPath *path = [NSBezierPath bezierPath];
    NSRect primary   = [centralBox rectOfFieldPaddedToEdges:primaryField];
    if (NSIsEmptyRect(primary)) primary = [centralBox rectOfFieldPaddedToEdges:@"Id"];
    if (NSIsEmptyRect(primary)) primary = centralBox.titleRect;
    NSRect secondary = [relBox rectOfFieldPaddedToEdges:secondaryField];
    if (NSIsEmptyRect(secondary)) secondary = [relBox rectOfFieldPaddedToEdges:@"Id"];
    if (NSIsEmptyRect(secondary)) secondary = relBox.titleRect;
    CGFloat offset1, offset2;
    NSPoint startPoint, endPoint;
    if (relBox == centralBox) {
        startPoint = NSMakePoint(NSMinX(primary), NSMidY(primary));
        endPoint = NSMakePoint(NSMinX(secondary), NSMidY(secondary));
        offset1 = -75;
        offset2 = -75;
    } else if (NSMaxX(primary) < NSMinX(secondary)) {
        startPoint = NSMakePoint(NSMaxX(primary), NSMidY(primary));
        endPoint = NSMakePoint(NSMinX(secondary), NSMidY(secondary));
        offset1 = 50;
        offset2 = -50;
    } else {
        startPoint = NSMakePoint(NSMinX(primary), NSMidY(primary));
        endPoint = NSMakePoint(NSMaxX(secondary), NSMidY(secondary));
        offset1 = -50;
        offset2 = 50;
    }
    BOOL active = relBox != centralBox && [relBox isHighlighted];
    if (self.isPrinting) {
        [[NSColor darkGrayColor] setStroke];
    } else {
        [(active ? [SXTokens accentInk] : [SXTokens lineStrong]) setStroke];
    }
    path.lineWidth = (active || masterDetail) ? 2.0 : 1.0;
    [path moveToPoint:startPoint];
    [path curveToPoint:endPoint controlPoint1:NSMakePoint(startPoint.x+offset1, startPoint.y) controlPoint2:NSMakePoint(endPoint.x+offset2, endPoint.y)];
    [path stroke];
}

-(void)drawRect:(NSRect)dirtyRect {
    [self drawBackground:dirtyRect];
    [self drawForeground:dirtyRect];
}

// The canvas is ground with a 16pt dot grid in line, anchored to the view so it scrolls with it.
- (void)drawBackground:(NSRect)rect {
    if (self.isPrinting) return;
    [[SXTokens ground] setFill];
    NSRectFill(rect);
    static const CGFloat grid = 16.0, dot = 2.0;
    [[SXTokens line] setFill];
    CGFloat x0 = floor(NSMinX(rect) / grid) * grid, y0 = floor(NSMinY(rect) / grid) * grid;
    NSInteger perRow = (NSInteger)ceil((NSMaxX(rect) - x0) / grid) + 1;
    NSRect *dots = malloc(sizeof(NSRect) * (size_t)MAX(perRow, 1));
    if (dots == NULL) return;
    // One fill call per row; whole-point dots stay crisp.
    for (CGFloat y = y0; y <= NSMaxY(rect); y += grid) {
        NSInteger n = 0;
        for (CGFloat x = x0; x <= NSMaxX(rect) && n < perRow; x += grid) {
            dots[n++] = NSMakeRect(x - dot / 2, y - dot / 2, dot, dot);
        }
        NSRectFillList(dots, n);
    }
    free(dots);
}

// Before an object is chosen: a quiet title and one sentence, centred on the canvas.
-(void)drawSelectAnSObject {
    NSMutableParagraphStyle *st = [[NSMutableParagraphStyle alloc] init];
    st.alignment = NSTextAlignmentCenter;
    NSDictionary *titleAttrs = @{ NSFontAttributeName: [SXTokens title], NSForegroundColorAttributeName: [SXTokens ink],
                                  NSParagraphStyleAttributeName: st };
    NSDictionary *bodyAttrs = @{ NSFontAttributeName: [SXTokens body], NSForegroundColorAttributeName: [SXTokens inkMuted],
                                 NSParagraphStyleAttributeName: st };
    NSString *title = @"Pick an object";
    NSString *body = @"Select an object in the sidebar to see the objects it looks up to and the ones that look up to it.";
    NSRect b = self.visibleRect;
    CGFloat w = MAX(120, MIN(420, NSWidth(b) - 32));
    NSRect bodyBounds = [body boundingRectWithSize:NSMakeSize(w, 200) options:NSStringDrawingUsesLineFragmentOrigin attributes:bodyAttrs];
    NSSize titleSize = [title sizeWithAttributes:titleAttrs];
    CGFloat total = titleSize.height + 8 + NSHeight(bodyBounds);
    CGFloat top = NSMidY(b) + total / 2;
    [title drawInRect:NSMakeRect(NSMidX(b) - w / 2, top - titleSize.height, w, titleSize.height) withAttributes:titleAttrs];
    [body drawInRect:NSMakeRect(NSMidX(b) - w / 2, top - titleSize.height - 8 - ceil(NSHeight(bodyBounds)), w, ceil(NSHeight(bodyBounds)))
      withAttributes:bodyAttrs];
}

- (void)drawForeground:(NSRect)rect {
    if (centralBox.sobject == nil) {
        [self drawSelectAnSObject];
        return;
    }
    for (ZKDescribeField *field in [centralBox fieldsToDisplay]) {
        NSArray *refs = field.referenceTo;
        for (NSString *refSObjectName in refs) {
            SObjectBox *refBox = relatedBoxes[refSObjectName];
            if ((refBox == nil) && [refSObjectName isEqualTo:centralBox.sobject.name])
                refBox = centralBox;
            [self drawRelationshipLine:refBox fieldNameOnPrimarySObject:field.name fieldNameOnRelatedSObject:@"Id" masterDetail:field.cascadeDelete];
        }
    }
    for (ZKChildRelationship *cr in centralBox.sobject.childRelationships) {
        SObjectBox *refBox = relatedBoxes[cr.childSObject];
        if (refBox == nil) continue;
        [self drawRelationshipLine:refBox fieldNameOnPrimarySObject:@"Id" fieldNameOnRelatedSObject:cr.field masterDetail:cr.cascadeDelete];
    }

    [centralBox drawRect:rect];
    for (SObjectBox *box in foreignKeys)
        [box drawRect:rect];
    for (SObjectBox *box in children)  
        [box drawRect:rect];
}

// NSView
// Resizing the window or the sidebar keeps the arrangement (including boxes the user dragged) and
// slides it so it stays centred; the arcs are only laid out when a new object is shown.
- (void)resizeWithOldSuperviewSize:(NSSize)oldBoundsSize {
    NSSize visible = self.superview.frame.size;
    if (centralBox.sobject == nil) {
        [self setFrameSize:visible];
        return;
    }
    // Slide by half of what the visible area changed by; fitFrameToBoxes then sizes the canvas.
    CGFloat dx = (visible.width - oldBoundsSize.width) / 2;
    CGFloat dy = (visible.height - oldBoundsSize.height) / 2;
    if (dx != 0 || dy != 0) {
        for (SObjectBox *b in [self allBoxes]) {
            b.origin = NSMakePoint(b.origin.x + dx, b.origin.y + dy);
        }
    }
    [self fitFrameToBoxes];
}

- (NSArray<SObjectBox *> *)allBoxes {
    NSMutableArray *all = [NSMutableArray arrayWithObject:centralBox];
    if (foreignKeys) [all addObjectsFromArray:foreignKeys];
    if (children) [all addObjectsFromArray:children];
    return all;
}

// Every box as wide as the widest one needs (titles and any fields showing).
- (void)equalizeBoxWidths {
    float widest = 0;
    for (SObjectBox *b in [self allBoxes]) widest = MAX(widest, b.naturalWidth);
    for (SObjectBox *b in [self allBoxes]) b.sharedWidth = widest;
}

// Grows the view (and, when a box went below or left of zero, slides everything back) so every
// box can be scrolled to.
- (void)fitFrameToBoxes {
    static const CGFloat margin = 12;
    NSRect all = NSZeroRect;
    for (SObjectBox *b in [self allBoxes]) all = NSIsEmptyRect(all) ? b.bounds : NSUnionRect(all, b.bounds);
    if (NSIsEmptyRect(all)) return;
    CGFloat shiftX = NSMinX(all) < margin ? margin - NSMinX(all) : 0;
    CGFloat shiftY = NSMinY(all) < margin ? margin - NSMinY(all) : 0;
    if (shiftX != 0 || shiftY != 0) {
        for (SObjectBox *b in [self allBoxes]) b.origin = NSMakePoint(b.origin.x + shiftX, b.origin.y + shiftY);
        all = NSOffsetRect(all, shiftX, shiftY);
    }
    NSSize visible = self.superview.frame.size;
    NSSize want = NSMakeSize(MAX(visible.width, NSMaxX(all) + margin), MAX(visible.height, NSMaxY(all) + margin));
    if (!NSEqualSizes(want, self.frame.size)) [self setFrameSize:want];
    [self scheduleFieldToolTipUpdate];
    [self setNeedsDisplay:YES];
}

- (void)boxDidChangeLayout:(SObjectBox *)box {
    if (self.settingUpBoxes || centralBox == nil) return;
    [self equalizeBoxWidths];
    [self fitFrameToBoxes];
    // The main box grows around its centre; keep its title bar (and its + and -) on screen.
    if (box == centralBox) [self scrollRectToVisible:NSInsetRect(centralBox.titleRect, -8, -8)];
}

typedef enum ArcPositionStyle {
    leftHandSide,
    rightHandSide
} ArcPositionStyle;

static const float minSpacerSize = 5.0f;

- (void)getHeightOfboxes:(NSArray *)boxes totalHeight:(float *)totalHeight heightWithSpacers:(float *)withSpacers {
    float height = 0;
    for (SObjectBox *box in boxes) {
        height += [box size].height;
    }
    *totalHeight = height;
    *withSpacers = height + (minSpacerSize * (boxes.count+2)) + 75; 
}

- (float)layoutBoxesOnArc:(NSArray *)boxes position:(ArcPositionStyle)positionStyle {
    float totalSize, totalSizeWithSpacers;
    [self getHeightOfboxes:boxes totalHeight:&totalSize heightWithSpacers:&totalSizeWithSpacers];
    NSSize visibleSize = self.superview.frame.size;
    if (totalSizeWithSpacers >= visibleSize.height) {
        visibleSize.height = totalSizeWithSpacers;
    } 
    NSRect bounds = self.bounds;
    bounds.size.height = visibleSize.height;
    float arcStartX = NSMidX(bounds) /2 * (positionStyle == leftHandSide ? 1 : 3);
    float arcOuterX = NSMidX(bounds) /6 * (positionStyle == leftHandSide ? 1 : 11);
    float spacerSize = MAX(minSpacerSize, (bounds.size.height - totalSize) / (1+[boxes count]));
    NSPoint startingPos = NSMakePoint(arcStartX, spacerSize);
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint:startingPos];
    NSPoint controlPoint = NSMakePoint(arcOuterX, NSMidY(bounds));
    [path curveToPoint:NSMakePoint(arcStartX, bounds.size.height - spacerSize) controlPoint1:controlPoint controlPoint2:controlPoint];
    NSBezierPath *flatPath = path.bezierPathByFlatteningPath;
    for (SObjectBox *box in boxes) {
        NSSize boxSize = [box size];
        box.origin = NSMakePoint(startingPos.x - (boxSize.width/2), startingPos.y);
        startingPos.y += boxSize.height + spacerSize; 
        startingPos.x = [flatPath xIntersectionForY:startingPos.y+(boxSize.height/2)];
    }
    return visibleSize.height;
}

- (void)layoutBoxes {
    NSSize cb = [centralBox size];
    NSSize visibleSize = self.superview.frame.size;
    if (cb.height + (minSpacerSize*2) > visibleSize.height) {
        visibleSize.height = cb.height + (minSpacerSize*2);
    } 
    visibleSize.height = MAX(visibleSize.height, [self layoutBoxesOnArc:foreignKeys position:leftHandSide]);
    visibleSize.height = MAX(visibleSize.height, [self layoutBoxesOnArc:children position:rightHandSide]);
    [self setFrameSize:visibleSize];
    NSRect bounds = self.bounds;
    centralBox.origin = NSMakePoint(NSMidX(bounds) - (cb.width/2), NSMidY(bounds) - (cb.height/2));
    [self scheduleFieldToolTipUpdate];
    [self setNeedsDisplay:YES];
}

// MARK: - Hover documentation

- (void)scheduleFieldToolTipUpdate {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(updateFieldToolTips) object:nil];
    [self performSelector:@selector(updateFieldToolTips) withObject:nil afterDelay:0];
}

- (void)addToolTipsForBox:(SObjectBox *)box {
    if (box == nil || box.sobject == nil) return;
    [self addToolTipRect:[box titleRect] owner:self userData:NULL];
    for (ZKDescribeField *f in [box fieldsToDisplay]) {
        NSRect r = [box rectOfFieldPaddedToEdges:f.name];
        if (NSIsEmptyRect(r)) continue;
        [self addToolTipRect:r owner:self userData:NULL];
    }
}

- (void)updateFieldToolTips {
    [self removeAllToolTips];
    if (self.isPrinting) return;
    [self addToolTipsForBox:centralBox];
    for (SObjectBox *b in foreignKeys) {
        [self addToolTipsForBox:b];
    }
    for (SObjectBox *b in children) {
        [self addToolTipsForBox:b];
    }
}

- (SObjectBox *)boxContainingPoint:(NSPoint)p {
    if (NSPointInRect(p, [centralBox bounds])) return centralBox;
    for (SObjectBox *b in foreignKeys) {
        if (NSPointInRect(p, [b bounds])) return b;
    }
    for (SObjectBox *b in children) {
        if (NSPointInRect(p, [b bounds])) return b;
    }
    return nil;
}

// NSView tooltip owner callback, the point is in our coordinate space.
- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag point:(NSPoint)point userData:(void *)data {
    SObjectBox *box = [self boxContainingPoint:point];
    if (box == nil) return nil;
    for (ZKDescribeField *f in [box fieldsToDisplay]) {
        if (NSPointInRect(point, [box rectOfFieldPaddedToEdges:f.name])) {
            return [f hoverText];
        }
    }
    if (NSPointInRect(point, [box titleRect])) {
        return [box.sobject hoverTextWithDescribe:box.sobject];
    }
    return nil;
}

// SchemaView
- (ZKDescribeSObject *)centralSObject {
    return centralBox.sobject;
}

- (void)addReferencedSObjectsFromArray:(NSArray *)fields results:(NSMutableDictionary *)results trackWeights:(BOOL)trackWeights {
    uint weightIndex = 0;
    for (ZKDescribeField *field in fields) {
        if (field.referenceTo.count == 0) continue;
        for (NSString *refSObject in field.referenceTo) {
            if ([refSObject isEqualTo:centralBox.sobject.name]) continue;
            WeightedSObject *weight = results[refSObject];
            if (weight == nil) {
                weight = [WeightedSObject weightedSObjectForSObject:refSObject];
                results[refSObject] = weight;
            }
            if (trackWeights)
                [weight addWeight:weightIndex];
        }
        ++weightIndex;
    }
}

- (NSArray *)foreignKeySObjects {
    NSMutableDictionary *orderedWeights = [NSMutableDictionary dictionary];
    [self addReferencedSObjectsFromArray:[centralBox fieldsToDisplay] results:orderedWeights trackWeights:YES];
    [self addReferencedSObjectsFromArray:centralBox.sobject.fields results:orderedWeights trackWeights:NO];
    return [orderedWeights keysSortedByValueUsingSelector:@selector(compare:)];
}

// all SObjects that have a FK to the central sobject, except those in the toSkip array
- (NSArray *)childSObjectsSkipping:(NSArray *)toSkip {
    NSMutableArray *orderedRefs = [NSMutableArray array];
    NSMutableSet * refs = [NSMutableSet setWithArray:toSkip];
    for (ZKChildRelationship *cr in centralBox.sobject.childRelationships) {
        if ([refs containsObject:cr.childSObject]) continue;
        if ([cr.childSObject isEqualTo:centralBox.sobject.name]) continue;
        [refs addObject:cr.childSObject];
        [orderedRefs addObject:cr.childSObject];
    }
    return orderedRefs;
}

- (NSArray *)createSObjectBoxes:(NSArray *)sobjects withColor:(NSColor *)aColor {
    NSRect frame = self.frame;
    NSSize sz = NSMakeSize(100,100);
    NSRect relRect = NSMakeRect(frame.origin.x, frame.origin.y, sz.width, sz.height);
    NSMutableArray *createdBoxes = [NSMutableArray array];
    for (NSString *objName in sobjects) {
        ZKDescribeSObject *desc = [describes cachedDescribe:objName];
        SObjectBox *b = [[SObjectBox alloc] initWithFrame:relRect andView:self];
        b.sobject = desc;
        b.includeFksTo = centralBox.sobject;
        b.viewMode = vmTitleOnly;
        b.color = aColor;
        b.iconProvider = describes;
        relRect.origin.y += sz.height;
        relatedBoxes[objName] = b;
        [createdBoxes addObject:b];
    }    
    return createdBoxes;
}

-(void)setCentralSObjectImpl:(ZKDescribeSObject *)s {
    self.settingUpBoxes = YES;
    centralBox.sobject = s;
    centralBox.iconProvider = describes;
    relatedBoxes = [[NSMutableDictionary alloc] init];
    NSArray *fkSObjects = [self foreignKeySObjects];
    foreignKeys = [self createSObjectBoxes:fkSObjects withColor:foreignKeyColor];
    children = [self createSObjectBoxes:[self childSObjectsSkipping:fkSObjects] withColor:childRelColor];
    self.settingUpBoxes = NO;
    [self equalizeBoxWidths];
    [self layoutBoxes];
    [self fitFrameToBoxes];
}

- (void)setCentralSObject:(ZKDescribeSObject *)s {
    NSRect f = self.visibleRect;
    NSPoint center = NSMakePoint(NSMidX(f), NSMidY(f));
    [self setCentralSObject:s withRipplePoint:center];
}

-(void)asyncLoadDescribes:(ZKDescribeSObject *)type withRipplePoint:(NSPoint)ripple {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [self->describes enumerateDescribes:[[type namesOfAllReferencedObjects] allObjects]
              failBlock:^(NSError *result) {
                  [[NSAlert alertWithError:result] runModal];
              }
              describeBlock:^(ZKDescribeSObject *desc, BOOL isLast, BOOL *stop) {
                if (isLast) {
                    [self setCentralSObject:type withRipplePoint:ripple];
                }
              }];
    });
}

- (void)setCentralSObject:(ZKDescribeSObject *)s withRipplePoint:(NSPoint)ripple {
    if (![describes hasAllDescribesRelatedTo:s.name]) {
        [primaryController updateProgress:YES];
        primaryController.statusText = [NSString stringWithFormat:@"describing schema for %@", s.name];
        [self asyncLoadDescribes:s withRipplePoint:ripple];
        return;
    }

    [primaryController updateProgress:NO];
    primaryController.statusText = s.name;
    [self setCentralSObjectImpl:s];
    [self setNeedsDisplay:YES];
}

-(BOOL)delegateMouseDown:(NSArray *)boxes withEvent:(NSEvent *)event{
    for (SObjectBox *box in boxes) {
        if ([box isHighlighted]) {
            [box mouseDown:event];
            return YES;
        }
    }
    return NO;
}

-(BOOL)delegateMouseUp:(NSArray *)boxes withEvent:(NSEvent *)event{
    for (SObjectBox *box in boxes) {
        if ([box isHighlighted]) {
            [box mouseUp:event];
            return YES;
        }
    }
    return NO;
}

// The topmost box under a point (children are drawn last, the main box first).
- (SObjectBox *)topBoxAtPoint:(NSPoint)p {
    if (centralBox.sobject == nil) return nil;   // nothing is drawn yet
    for (SObjectBox *b in [[self allBoxes] reverseObjectEnumerator]) {
        if (NSPointInRect(p, b.bounds)) return b;
    }
    return nil;
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    SObjectBox *hit = [self topBoxAtPoint:p];
    self.dragging = NO;
    self.dragBox = (event.clickCount == 1 && hit != nil && !hit.isPointerOnWidget) ? hit : nil;
    self.dragStart = p;
    self.dragBoxOrigin = hit.origin;
    if ([centralBox isHighlighted])
        [centralBox mouseDown:event];
    else if (![self delegateMouseDown:children withEvent:event])
        [self delegateMouseDown:foreignKeys withEvent:event];
}

// Boxes move only when dragged; a press without movement is still a click.
- (void)mouseDragged:(NSEvent *)event {
    SObjectBox *box = self.dragBox;
    if (box == nil) return;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    CGFloat dx = p.x - self.dragStart.x, dy = p.y - self.dragStart.y;
    if (!self.dragging && hypot(dx, dy) < 3) return;
    if (!self.dragging) [[NSCursor closedHandCursor] push];
    self.dragging = YES;
    box.origin = NSMakePoint(self.dragBoxOrigin.x + dx, self.dragBoxOrigin.y + dy);
    [self autoscroll:event];
    [self setNeedsDisplay:YES];
}

-(void)mouseUp:(NSEvent *)event {
    if (self.dragging) {
        [NSCursor pop];
        self.dragging = NO;
        self.dragBox = nil;
        [self fitFrameToBoxes];
        return;
    }
    self.dragBox = nil;
    if ([centralBox isHighlighted])
        [centralBox mouseUp:event];
    else if (![self delegateMouseUp:children withEvent:event])
        [self delegateMouseUp:foreignKeys withEvent:event];
}

- (BOOL)mousePointerIsInsideRect:(NSRect)rect {
    NSPoint loc = [self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
    return NSPointInRect(loc, rect);
}

// addTrackingRect helper that calculates whether we're inside the rect or not
- (NSTrackingRectTag)addTrackingRect:(NSRect)rect owner:(id)owner {
    return [self addTrackingRect:rect owner:owner userData:nil assumeInside:[self mousePointerIsInsideRect:rect]];
}

-(BOOL)isOpaque {
    return YES;
}

- (SObjectBox *)centralBox {
    return centralBox;
}

@end
