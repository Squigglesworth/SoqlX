// Copyright (c) 2006,2014 Simon Fell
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

#import "SObjectBox.h"
#import "SchemaView.h"
#import <ZKSforce/ZKDescribeSObject.h>
#import "FieldImportance.h"
#import "PlusMinusWidget.h"
#import "DesignTokens.h"

static const float minimumWidth = 100.0;
static const float borderWidth = 2.0;
static const float radius = 6.0;   // SXRadiusMD
static const float plusMinusSize = 12.0;
static const float titleIconGap  = 6.0f;

@interface SObjectBox ()
-(void)updateColors;
-(void)recalcLayout;
-(void)recalcFieldsToDisplay;
-(void)drawFieldsToDisplay:(NSRect)rect;
-(void)clearTrackingRect;
-(void)setTrackingRect;
@property (readonly) float titleHeight;
@property (readonly) NSPoint positionForMinusWidget;
@property (readonly) NSPoint positionForPlusWidget;
-(void)positionPlusMinusWidgets;
@end

@implementation SObjectBox

@synthesize view=view;
@synthesize naturalWidth=naturalWidth;

-(instancetype)initWithFrame:(NSRect)frame andView:(SchemaView *)v {
    self = [super init];
    view = v;
    origin = frame.origin;
    size = frame.size;
    self.color = [NSColor orangeColor];
    // Set up text attributes for drawing
    NSMutableParagraphStyle *paragraphStyle = [[NSMutableParagraphStyle alloc] init];
    [paragraphStyle setParagraphStyle:[NSParagraphStyle defaultParagraphStyle]];
    paragraphStyle.alignment = NSTextAlignmentLeft;
    paragraphStyle.lineBreakMode = NSLineBreakByTruncatingTail;
    // Fields in the mono data face, the title in semibold sans, both in ink; dynamic colours
    // resolve for the view's appearance when drawn.
    fieldAttributes = @{ NSFontAttributeName:            [SXTokens data],
                         NSForegroundColorAttributeName: [SXTokens ink],
                         NSParagraphStyleAttributeName:  paragraphStyle};
    fieldKeyAttributes = @{ NSFontAttributeName:            [SXTokens dataStrong],
                            NSForegroundColorAttributeName: [SXTokens ink],
                            NSParagraphStyleAttributeName:  paragraphStyle};
    fieldRefAttributes = @{ NSFontAttributeName:            [SXTokens data],
                            NSForegroundColorAttributeName: [SXTokens link],
                            NSParagraphStyleAttributeName:  paragraphStyle};
    titleAttributes = @{ NSFontAttributeName:            [SXTokens sans:13 weight:600],
                         NSForegroundColorAttributeName: [SXTokens ink],
                         NSParagraphStyleAttributeName:  paragraphStyle};
    highlight = NO;
    NSPoint ppos = [self positionForPlusWidget];
    NSPoint mpos = [self positionForMinusWidget];
    plusWidget = [[PlusMinusWidget alloc] initWithFrame:NSMakeRect(ppos.x, ppos.y, plusMinusSize, plusMinusSize) view:view andStyle:pmPlusButton];
    __weak SObjectBox *selfWeak = self;
    plusWidget.clickedBlock = ^() {
        selfWeak.viewMode = selfWeak.viewMode+1;   // the view refits itself in boxDidChangeLayout:
    };
    minusWidget = [[PlusMinusWidget alloc] initWithFrame:NSMakeRect(mpos.x, mpos.y, plusMinusSize, plusMinusSize) view:view andStyle:pmMinusButton];
    minusWidget.clickedBlock = ^() {
        selfWeak.viewMode = selfWeak.viewMode-1;
    };
    [self setTrackingRect];
    self.viewMode = vmImportantFields;
    return self;
}

- (void)dealloc {
    [self clearTrackingRect];
}

// SObjectBox
- (ZKDescribeSObject *)sobject {
    return sobject;
}

- (void)setSobject:(ZKDescribeSObject *)newSobject {
    if (newSobject == sobject) return;
    sobject = newSobject;
    [self recalcLayout];
}

-(NSObject<IconProvider> *)iconProvider {
    return iconProvider;
}

-(void)setIconProvider:(NSObject<IconProvider> *)ip {
    if (ip == iconProvider) return;
    BOOL needsLayout = ip != nil && iconProvider == nil;
    iconProvider = ip;
    if (needsLayout)
        [self recalcLayout];
}

-(ZKDescribeSObject *)includeFksTo {
    return includeFksTo;
}

-(void)setIncludeFksTo:(ZKDescribeSObject *)o {
    if (o == includeFksTo) return;
    includeFksTo = o;
    [self recalcLayout];
}

- (SObjectBoxViewMode)viewMode {
    return viewMode;
}



- (void)setViewMode:(SObjectBoxViewMode)newMode {
    if ((newMode < vmTitleOnly) || (newMode > vmAllFields)) return;
    if (viewMode == newMode) return;
    viewMode = newMode;
    plusWidget.visible = viewMode != vmAllFields;
    minusWidget.visible = viewMode != vmTitleOnly;
    [self recalcLayout];
    [view boxDidChangeLayout:self];
}

-(void)setSharedWidth:(float)w {
    if (_sharedWidth == w) return;
    _sharedWidth = w;
    [self recalcLayout];
}

-(BOOL)isPointerOnWidget {
    return (plusWidget.visible && [plusWidget state] != pmOutside) ||
           (minusWidget.visible && [minusWidget state] != pmOutside);
}

- (NSColor *)color {
    return borderColor;
}

- (void)setColor:(NSColor *)newColor {
    if (newColor == borderColor) return;
    borderColor = newColor;
    [self updateColors];
}

- (void)updateColors {
    NSColor *c = highlight ? [borderColor highlightWithLevel:0.25] : borderColor;
    gradientStartColor = [c blendedColorWithFraction:0.4 ofColor:[NSColor whiteColor]];
    gradientEndColor   = [c blendedColorWithFraction:0.2 ofColor:[NSColor whiteColor]];
}

- (void)setOrigin:(NSPoint)point {
    origin = NSMakePoint(round(point.x), round(point.y));
    [self resetTrackingRect];
    [self positionPlusMinusWidgets];
    [view setNeedsDisplay:YES];
}

- (NSPoint)origin {
    return origin;
}

- (NSSize)size {
    return size;
}

- (NSPoint)centerPoint {
    return NSMakePoint(origin.x + size.width/2, origin.y + size.height/2);
}

- (NSRect)bounds {
    return NSMakeRect(origin.x, origin.y, size.width, size.height);
}

- (BOOL)isHighlighted {
    return highlight;
}

-(NSString *)title {
    return sobject == nil ? @"Select an SObject" : sobject.name;
}

- (NSArray *)fieldsToDisplay {
    return fieldsToDisplay;
}

- (NSRect)rectToDrawField:(NSString *)fieldName {
    NSValue *vRect = fieldRects[fieldName];
    if (vRect == nil) return NSZeroRect;
    return NSOffsetRect(vRect.rectValue, origin.x, origin.y);
}

- (NSRect)rectOfFieldPaddedToEdges:(NSString *)fieldName {
    NSRect r = [self rectToDrawField:fieldName];
    if (NSIsEmptyRect(r)) return r;
    return NSMakeRect(origin.x, r.origin.y, size.width, r.size.height);
}

-(float)titleHeight {
    NSSize sz = [[self title] sizeWithAttributes:titleAttributes];
    return sz.height;
}

-(NSRect)titleRect {
    NSRect b = [self bounds];
    float th = [self titleHeight] + borderWidth * 6;
    return NSMakeRect(b.origin.x, NSMaxY(b) - th, b.size.width, th);
}

-(NSPoint)positionForMinusWidget {
    NSPoint plus = [self positionForPlusWidget];
    return NSMakePoint(plus.x - plusMinusSize - 2, plus.y);
}

// Both controls sit at the right of the title bar, centred in it.
-(NSPoint)positionForPlusWidget {
    NSRect head = [self titleRect];
    return NSMakePoint(NSMaxX(head) - plusMinusSize - borderWidth*3, round(NSMidY(head) - plusMinusSize/2));
}

-(void)positionPlusMinusWidgets {
    plusWidget.origin = [self positionForPlusWidget];
    minusWidget.origin = [self positionForMinusWidget];
}

- (void)recalcLayout {
    [self recalcFieldsToDisplay];
    NSMutableDictionary *positions = [NSMutableDictionary dictionary];
    NSSize titleTextSz = [[self title] sizeWithAttributes:titleAttributes];
    NSSize titleIconSz = [iconProvider iconForType:sobject.name].size;
    // The icon always draws at 16pt (drawBoxAndTitle), whatever the image's own size.
    float iconPlusGap = titleIconSz.width > 0 ? 16 + titleIconGap : 0;
    // Same parts as drawBoxAndTitle: inset, icon, title, a 4pt gap, the - and +, inset.
    float newWidth = MAX(minimumWidth, borderWidth*3 + iconPlusGap + ceil(titleTextSz.width) + 1 + 4 + plusMinusSize*2 + 2 + borderWidth*3);
    // Title-only boxes are all title bar; boxes with fields get 4pt below the last field.
    float newHeight = fieldsToDisplay.count ? borderWidth*2 : 0;
    for (ZKDescribeField *field in fieldsToDisplay) {
        NSSize fieldSz = [field.name sizeWithAttributes:fieldAttributes];
        newWidth = MAX(newWidth, fieldSz.width + borderWidth*6);
        NSRect fieldRect = NSMakeRect(borderWidth*3, newHeight, fieldSz.width, fieldSz.height);
        positions[field.name] = [NSValue valueWithRect:fieldRect];
        newHeight += fieldSz.height;
    }
    if (fieldsToDisplay.count) newHeight += borderWidth*2;   // a 4pt gap under the title bar's hairline
    newHeight += titleTextSz.height + borderWidth *6;   // the title bar: text plus 6pt above and below
    newWidth = ceil(newWidth);
    newHeight = ceil(newHeight);
    naturalWidth = newWidth;
    newWidth = MAX(newWidth, self.sharedWidth);
    // recalc frame posn, leaving it centered where it used to be (on whole points, so lines stay sharp).
    origin.x = round(origin.x - (newWidth - size.width) /2);
    origin.y = round(origin.y - (newHeight - size.height) /2);
    size.width = newWidth;
    size.height = newHeight;
    fieldRects = positions;
    [self positionPlusMinusWidgets];
    [self resetTrackingRect];    
    [view scheduleFieldToolTipUpdate];
    [view setNeedsDisplay:YES];
}

-(BOOL)shouldDisplayField:(ZKDescribeField *)f {
    if ([f shouldDisplayInMode:viewMode]) return YES;
    if (includeFksTo == nil) return NO;
    if ([f.type caseInsensitiveCompare:@"reference"] != NSOrderedSame) return NO;
    return [f.referenceTo containsObject:includeFksTo.name];
}

-(void)recalcFieldsToDisplay {
    NSMutableArray *fields = [[NSMutableArray alloc] init];
    for (ZKDescribeField *f in sobject.fields) {
        if ([self shouldDisplayField:f])
            [fields addObject:f];
    }
    NSSortDescriptor *sortImportance = [[NSSortDescriptor alloc] initWithKey:@"importance" ascending:NO];
    NSSortDescriptor *sortName = [[NSSortDescriptor alloc] initWithKey:@"name" ascending:NO];
    [fields sortUsingDescriptors:@[sortImportance, sortName]];
    fieldsToDisplay = fields;
}

-(void)drawFieldsToDisplay:(NSRect)rect {
    for (ZKDescribeField *field in fieldsToDisplay) {
        NSDictionary *a = [field.name isEqualToString:@"Id"] ? fieldKeyAttributes
                        : [field.type isEqualToString:@"reference"] ? fieldRefAttributes
                        : fieldAttributes;
        [field.name drawInRect:[self rectToDrawField:field.name] withAttributes:a];
    }
}

- (NSBezierPath *)titlePathWithinRect:(NSRect)rect cornerRadius:(float)cRadius titleRect:(NSRect)titleRect {
    // Construct rounded rect path
    NSRect bgRect = rect;
    int minX = NSMinX(bgRect);
    int maxY = NSMaxY(bgRect);
    int minY = NSMinY(titleRect) - (maxY - (titleRect.origin.y + titleRect.size.height));
    
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint:NSMakePoint(minX, minY)];
    
    // Draw full titlebar, since we're either set to always do so, or we don't have room for a short one.
    [path lineToPoint:NSMakePoint(NSMaxX(bgRect), minY)];
    [path appendBezierPathWithArcFromPoint:NSMakePoint(NSMaxX(bgRect), maxY) 
                                       toPoint:NSMakePoint(NSMaxX(bgRect) - (bgRect.size.width / 2.0), maxY) 
                                       radius:radius];
    [path appendBezierPathWithArcFromPoint:NSMakePoint(minX, maxY) 
                                   toPoint:NSMakePoint(minX, minY) 
                                    radius:cRadius];
    [path closePath];
    return path;
}

// Design system node: surface fill, 1pt line-strong border, SXRadiusMD corners, a title bar with
// a hairline under it. The main (focus) object has an accent-ink border and an accent-soft title
// bar; the box under the pointer gets the accent-ink border too.
-(void)drawBoxAndTitle:(NSRect)rect {
    NSRect boxRect = [self bounds];
    NSRect bgRect = NSInsetRect(NSIntegralRect(boxRect), 0.5, 0.5);
    NSBezierPath *bgPath = [NSBezierPath bezierPathWithRoundedRect:bgRect xRadius:radius yRadius:radius];
    BOOL focus = (view.centralBox == self);

    [[SXTokens surface] setFill];
    [bgPath fill];

    NSRect head = [self titleRect];
    if (focus) {
        NSGraphicsContext *ctx = [NSGraphicsContext currentContext];
        [ctx saveGraphicsState];
        [bgPath addClip];
        [[SXTokens accentSoft] setFill];
        NSRectFill(head);
        [ctx restoreGraphicsState];
    }
    if (fieldsToDisplay.count > 0) {
        [[SXTokens line] setFill];
        NSRectFill(NSMakeRect(NSMinX(bgRect), NSMinY(head), NSWidth(bgRect), 1.0));
    }
    bgPath.lineWidth = 1.0;
    [((focus || highlight) ? [SXTokens accentInk] : [SXTokens lineStrong]) setStroke];
    [bgPath stroke];

    // Icon (16pt) then the title, both centred in the title bar.
    NSImage *titleIcon = [iconProvider iconForType:sobject.name];
    static const CGFloat iconSize = 16.0;
    CGFloat x = NSMinX(boxRect) + borderWidth * 3;
    if (titleIcon != nil) {
        NSRect iconRect = NSMakeRect(x, round(NSMidY(head) - iconSize / 2), iconSize, iconSize);
        [titleIcon drawInRect:iconRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
        x += iconSize + titleIconGap;
    }
    NSString *title = [self title];
    NSSize titleSize = [title sizeWithAttributes:titleAttributes];
    CGFloat maxTitleWidth = NSMaxX(boxRect) - x - (4 + plusMinusSize * 2 + 2 + borderWidth * 3);
    NSRect titleRect = NSMakeRect(x, round(NSMidY(head) - titleSize.height / 2), MAX(0, MIN(titleSize.width + 1, maxTitleWidth)), titleSize.height);
    [title drawInRect:titleRect withAttributes:titleAttributes];
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect b = [self bounds];
    // only do drawing if we're inside the dirtyBounds
    if (!NSIntersectsRect(b, dirtyRect)) return;
    [self drawBoxAndTitle:dirtyRect];
    [plusWidget drawRect:dirtyRect];
    [minusWidget drawRect:dirtyRect];
    [self drawFieldsToDisplay:dirtyRect];
}

- (void)resetTrackingRect {
    [self clearTrackingRect];
    [self setTrackingRect];
    [plusWidget resetTrackingRect];
    [minusWidget resetTrackingRect];
}

-(void)clearTrackingRect {
    [view removeTrackingRect:tagMainRect];
    tagMainRect = 0;    
}

-(void)setHighlight:(BOOL)newValue {
    if (highlight == newValue) return;
    highlight = newValue;
    [self updateColors];
    // The box's edges run across the canvas and change colour with it.
    [view setNeedsDisplay:YES];
}

-(void)setTrackingRect {
    NSRect rect = [self bounds];
    tagMainRect = [view addTrackingRect:rect owner:self];
    [self setHighlight:[view mousePointerIsInsideRect:rect]];
}

- (void)mouseEntered:(NSEvent *)event {
    [self setHighlight:YES];
}

- (void)mouseExited:(NSEvent *)event {
    [self setHighlight:NO];
}

-(void)mouseUp:(NSEvent *)event {
    if (plusWidget.visible && [plusWidget state] == pmDown)
        [plusWidget mouseUp:event];
    else if (minusWidget.visible && [minusWidget state] == pmDown)
        [minusWidget mouseUp:event];
}

-(void)mouseDown:(NSEvent *)event {
    // Hidden controls still sit in the title bar; only visible ones take the press.
    if (plusWidget.visible && [plusWidget state] == pmInside)
        [plusWidget mouseDown:event];
    else if (minusWidget.visible && [minusWidget state] == pmInside)
        [minusWidget mouseDown:event];
    else if (event.clickCount == 2)
        [view setCentralSObject:sobject withRipplePoint:[self centerPoint]];
}

@end
