#import "SIBabboClaudeGreeting.h"

#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#import <math.h>

// The title is drawn once, in view coordinates (y up), into a bitmap that covers only the top of the view.

static NSFont *SIBabboClaudeTitleFont(CGFloat size) {
    NSFont *base = [NSFont systemFontOfSize:size weight:NSFontWeightBlack];
    NSFontDescriptor *rounded = [base.fontDescriptor fontDescriptorWithDesign:NSFontDescriptorSystemDesignRounded];
    NSFont *font = rounded != nil ? [NSFont fontWithDescriptor:rounded size:size] : nil;
    return font != nil ? font : base;
}

// Snell Roundhand ships with every macOS; the rounded system font stands in if it is ever missing.
static NSFont *SIBabboClaudeScriptFont(CGFloat size) {
    NSFont *script = [NSFont fontWithName:@"SnellRoundhand-Black" size:size];
    return script != nil ? script : SIBabboClaudeTitleFont(size * 0.7);
}

// A line whose colour comes from the context, so the same line can be stroked, filled and used as a clip.
static CTLineRef SIBabboClaudeCreateLine(NSString *text, NSFont *font) {
    NSDictionary *attributes = @{
        NSFontAttributeName : font,
        (__bridge NSString *)kCTForegroundColorFromContextAttributeName : @YES,
    };
    NSAttributedString *string = [[NSAttributedString alloc] initWithString:text attributes:attributes];
    return CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)string);
}

static void SIBabboClaudeDrawLine(CGContextRef context, CTLineRef line, CGPoint origin, CGTextDrawingMode mode) {
    CGContextSetTextDrawingMode(context, mode);
    CGContextSetTextPosition(context, origin.x, origin.y);
    CTLineDraw(line, context);
}

static CGFloat SIBabboClaudeLineWidth(CTLineRef line) {
    return (CGFloat)CTLineGetTypographicBounds(line, NULL, NULL, NULL);
}

// Red and white diagonal stripes over `rect`, like a candy cane.
static void SIBabboClaudeFillStripes(CGContextRef context, CGRect rect, CGFloat stripe) {
    CGContextSetRGBFillColor(context, 214.0 / 255.0, 32.0 / 255.0, 48.0 / 255.0, 1.0);
    CGContextFillRect(context, rect);
    CGContextSetRGBFillColor(context, 252.0 / 255.0, 247.0 / 255.0, 240.0 / 255.0, 1.0);
    CGFloat height = CGRectGetHeight(rect);
    for (CGFloat x = CGRectGetMinX(rect) - height; x < CGRectGetMaxX(rect); x += stripe * 2.0) {
        CGContextMoveToPoint(context, x, CGRectGetMinY(rect));
        CGContextAddLineToPoint(context, x + stripe, CGRectGetMinY(rect));
        CGContextAddLineToPoint(context, x + stripe + height, CGRectGetMaxY(rect));
        CGContextAddLineToPoint(context, x + height, CGRectGetMaxY(rect));
        CGContextClosePath(context);
    }
    CGContextFillPath(context);
}

// "Ho Ho Ho!": dark red outline with a soft shadow, candy-cane fill, and a cap of snow on top of every letter.
static void SIBabboClaudeDrawCandyTitle(CGContextRef context, CTLineRef line, CGPoint origin, CGFloat size) {
    CGFloat width = SIBabboClaudeLineWidth(line);
    CGRect box = CGRectMake(origin.x - size * 0.2, origin.y - size * 0.4, width + size * 0.4, size * 1.4);

    CGContextSaveGState(context);
    CGColorRef shadow = CGColorCreateSRGB(0.0, 0.0, 0.0, 0.55);
    CGContextSetShadowWithColor(context, CGSizeMake(0.0, -size * 0.04), size * 0.12, shadow);
    CGColorRelease(shadow);
    CGContextSetRGBStrokeColor(context, 105.0 / 255.0, 10.0 / 255.0, 22.0 / 255.0, 1.0);
    CGContextSetRGBFillColor(context, 105.0 / 255.0, 10.0 / 255.0, 22.0 / 255.0, 1.0);
    CGContextSetLineWidth(context, size * 0.1);
    CGContextSetLineJoin(context, kCGLineJoinRound);
    SIBabboClaudeDrawLine(context, line, origin, kCGTextFillStroke);
    CGContextRestoreGState(context);

    CGContextSaveGState(context);
    SIBabboClaudeDrawLine(context, line, origin, kCGTextClip);
    SIBabboClaudeFillStripes(context, box, size * 0.11);
    CGContextRestoreGState(context);

    // Snow: the letters minus the same letters moved down, which leaves a band along every top edge.
    CGContextSaveGState(context);
    CGContextBeginTransparencyLayer(context, NULL);
    CGContextSetRGBFillColor(context, 1.0, 1.0, 1.0, 1.0);
    CGContextSetRGBStrokeColor(context, 1.0, 1.0, 1.0, 1.0);
    CGContextSetLineWidth(context, size * 0.07);
    CGContextSetLineJoin(context, kCGLineJoinRound);
    SIBabboClaudeDrawLine(context, line, CGPointMake(origin.x, origin.y + size * 0.015), kCGTextFillStroke);
    CGContextSetBlendMode(context, kCGBlendModeDestinationOut);
    SIBabboClaudeDrawLine(context, line, CGPointMake(origin.x, origin.y - size * 0.1), kCGTextFill);
    CGContextEndTransparencyLayer(context);
    CGContextRestoreGState(context);
}

// "Buon Natale": gold script with a warm glow, darker at the bottom like polished metal.
static void SIBabboClaudeDrawGoldScript(CGContextRef context, CTLineRef line, CGPoint origin, CGFloat size) {
    CGContextSaveGState(context);
    CGColorRef glow = CGColorCreateSRGB(1.0, 0.72, 0.25, 0.55);
    CGContextSetShadowWithColor(context, CGSizeZero, size * 0.22, glow);
    CGColorRelease(glow);
    CGContextSetRGBFillColor(context, 214.0 / 255.0, 160.0 / 255.0, 50.0 / 255.0, 1.0);
    SIBabboClaudeDrawLine(context, line, origin, kCGTextFill);
    CGContextRestoreGState(context);

    CGContextSaveGState(context);
    SIBabboClaudeDrawLine(context, line, origin, kCGTextClip);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    const CGFloat components[] = {1.0, 0.93, 0.66, 1.0, 0.96, 0.78, 0.36, 1.0, 0.78, 0.55, 0.16, 1.0};
    const CGFloat locations[] = {0.0, 0.5, 1.0};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, 3);
    CGContextDrawLinearGradient(context, gradient, CGPointMake(origin.x, origin.y + size * 0.75),
                                CGPointMake(origin.x, origin.y - size * 0.25),
                                kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
    CGContextRestoreGState(context);
}

CGImageRef SIBabboClaudeCreateGreeting(CGSize viewSize, CGFloat scale, CGFloat *bandHeight) {
    *bandHeight = 0.0;
    if (viewSize.width < 1.0 || viewSize.height < 1.0 || scale <= 0.0) {
        return NULL;
    }
    CGFloat hoSize = floor(MIN(viewSize.height * 0.13, viewSize.width * 0.12));
    CGFloat nataleSize = floor(hoSize * 0.8);
    NSFont *hoFont = SIBabboClaudeTitleFont(hoSize);
    NSFont *nataleFont = SIBabboClaudeScriptFont(nataleSize);
    CTLineRef ho = SIBabboClaudeCreateLine(@"Ho Ho Ho!", hoFont);
    CTLineRef natale = SIBabboClaudeCreateLine(@"Buon Natale", nataleFont);

    CGFloat hoCentre = viewSize.height * 0.95 - hoSize * 0.65;
    CGPoint hoOrigin = CGPointMake((viewSize.width - SIBabboClaudeLineWidth(ho)) / 2.0, hoCentre - hoFont.capHeight / 2.0);
    CGFloat nataleCentre = hoCentre - hoSize * 0.62 - nataleSize * 0.5;
    CGPoint nataleOrigin = CGPointMake((viewSize.width - SIBabboClaudeLineWidth(natale)) / 2.0,
                                       nataleCentre - nataleFont.capHeight / 2.0);
    CGFloat bottom = MAX(0.0, floor(nataleOrigin.y - nataleSize * 0.6));
    CGFloat band = viewSize.height - bottom;

    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, (size_t)ceil(viewSize.width * scale), (size_t)ceil(band * scale), 8,
                                                 0, space,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    CGImageRef image = NULL;
    if (context != NULL) {
        CGContextScaleCTM(context, scale, scale);
        CGContextTranslateCTM(context, 0.0, -bottom);
        CGContextSetTextMatrix(context, CGAffineTransformIdentity);
        SIBabboClaudeDrawGoldScript(context, natale, nataleOrigin, nataleSize);
        SIBabboClaudeDrawCandyTitle(context, ho, hoOrigin, hoSize);
        image = CGBitmapContextCreateImage(context);
        CGContextRelease(context);
        *bandHeight = band;
    }
    CFRelease(ho);
    CFRelease(natale);
    return image;
}
