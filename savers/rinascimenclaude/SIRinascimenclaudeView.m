#import "SIRinascimenclaudeView.h"

#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>

#import "SIRinascimenclaudeLogos.h"

// Frames come from our own timer: on macOS 26 legacyScreenSaver calls animateOneFrame at an unreliable pace.
static const NSTimeInterval kFrameInterval = 1.0 / 30.0;

// legacyScreenSaver often skips stopAnimation and keeps the view alive after the saver ends: this notification is the
// reliable signal to stop and drop the layers.
static NSString *const kWillStopNotification = @"com.apple.screensaver.willstop";

// Everything repeats every 12 seconds, the length of the preview video, so the screen and the video loop seamlessly.
static const CFTimeInterval kLoop = 12.0;

// The machine, in machine units: the Yellow Tech badge has radius 1. Claude's spark turns once per loop and drives the
// lantern pinion with a belt (pulleys 0.1 and 0.6, so 6:1); the pinion's six staves turn the badge's eight lobes. In
// one loop the spark makes a full turn, the pinion one stave and the badge one lobe, so each part looks the same again
// as long as the pinion and the badge are drawn with that symmetry.
static const CGFloat kSparkTurn = 2.0 * M_PI;
static const CGFloat kPinionTurn = M_PI / 3.0;
static const CGFloat kBadgeTurn = M_PI / 4.0;
enum { kLobes = 8, kStaves = 6 };
static const CGFloat kBadgePitch = 0.94;
static const CGFloat kPinionPitch = 0.705;
static const CGFloat kPinionRim = 0.84;
static const CGFloat kStaveRadius = 0.085;
static const CGFloat kPinionPulley = 0.6;
static const CGFloat kSparkPulley = 0.1;
static const CGFloat kSparkScale = 0.8;

// Each wheel has a thickness: its back face is drawn again behind it, moved towards the lower right.
static const CGPoint kBadgeDepth = {0.05, -0.06};
static const CGPoint kPinionDepth = {0.05, -0.06};
static const CGPoint kSparkDepth = {0.035, -0.045};

// The construction the compass and the ruler draw in red chalk on every loop, then let fade: two circles drawn with the
// compass (strokes 0 and 3), the line of centres with its ticks, the belt line and the angle between them.
enum { kStrokeCount = 6 };
static const CGFloat kStrokeStart[kStrokeCount] = {0.4, 2.7, 3.7, 4.8, 7.0, 8.1};
static const CGFloat kStrokeEnd[kStrokeCount] = {2.8, 3.8, 4.5, 7.0, 8.2, 9.0};
static const CGFloat kFadeStart = 9.4;
static const CGFloat kFadeEnd = 11.2;
static const CGFloat kCompassIn = 0.25;
static const CGFloat kCompassOut = 0.35;

static const CGFloat kInk[3] = {64.0, 38.0, 20.0};
static const CGFloat kSanguine[3] = {174.0, 72.0, 46.0};
static const CGFloat kPaper[3] = {232.0, 216.0, 182.0};
static const CGFloat kYellow[3] = {246.0, 204.0, 52.0};
static const CGFloat kClaude[3] = {217.0, 119.0, 87.0};

// Clawd, the Claude Code mascot, for the study in the corner: 18x5 cells, each twice as tall as wide.
enum { kClawdColumns = 18, kClawdRows = 5 };
static const char *const kClawdCells[kClawdRows] = {
    "...############...",
    "...##.######.##...",
    ".################.",
    "...############...",
    "....#.#....#.#....",
};

static NSString *const kTitle = @"Della macchina che pensa";
static NSString *const kNoteMachine =
    @"La stella di Claude volge sanza riposo, e per la cinghia move il rocchetto, e 'l rocchetto la rota gialla: "
    @"e cosí l'opera va inanzi mentre l'omo dorme.";
static NSString *const kNoteGears =
    @"Nota come la rota à otto denti e 'l rocchetto sei, e la cinghia rende sei volte: onde la stella fa un giro "
    @"intero mentre la rota passa un sol dente.";
static NSString *const kNoteStar = @"la stella gialla nasce da quattro cerchi";
static NSString *const kNoteClawd = @"il granchio che scrive";

typedef struct {
    CGPoint pinion;
    CGPoint spark;
    CGFloat ground;
    CGRect bounds;
    BOOL portrait;
} SIRinascimenclaudeLayout;

static CGColorRef CreateColor(const CGFloat rgb[3], CGFloat alpha) {
    return CGColorCreateSRGB(rgb[0] / 255.0, rgb[1] / 255.0, rgb[2] / 255.0, alpha);
}

// Deterministic, so the sketch looks the same on every Mac and on every rebuild.
static CGFloat Random(uint32_t *state) {
    *state = *state * 1664525u + 1013904223u;
    return (CGFloat)(*state >> 8) / (CGFloat)(1u << 24);
}

static CGFloat Uniform(uint32_t *state, CGFloat low, CGFloat high) {
    return low + (high - low) * Random(state);
}

static CGFloat Smooth(CGFloat value) {
    CGFloat x = fmin(fmax(value, 0.0), 1.0);
    return x * x * (3.0 - 2.0 * x);
}

static CGPoint Polar(CGPoint center, CGFloat radius, CGFloat angle) {
    return CGPointMake(center.x + radius * cos(angle), center.y + radius * sin(angle));
}

static CGPoint Along(CGPoint from, CGPoint direction, CGFloat distance) {
    return CGPointMake(from.x + direction.x * distance, from.y + direction.y * distance);
}

static CGPoint Direction(CGPoint from, CGPoint to) {
    CGFloat length = hypot(to.x - from.x, to.y - from.y);
    return length > 0.0 ? CGPointMake((to.x - from.x) / length, (to.y - from.y) / length) : CGPointMake(1.0, 0.0);
}

static CGContextRef CreateContext(size_t width, size_t height) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    return context;
}

static SIRinascimenclaudeLayout MakeLayout(BOOL portrait) {
    SIRinascimenclaudeLayout layout;
    layout.portrait = portrait;
    CGFloat angle = (portrait ? 62.0 : -25.0) * M_PI / 180.0;
    layout.pinion = Polar(CGPointZero, kBadgePitch + kPinionPitch, angle);
    layout.spark = portrait ? CGPointMake(-0.55, 2.7) : CGPointMake(2.95, 0.5);
    layout.ground = portrait ? -1.55 : -1.86;
    CGFloat minX = MIN(-1.25, layout.spark.x - 1.0);
    CGFloat maxX = MAX(layout.pinion.x + kPinionRim, layout.spark.x + 0.95) + 0.25;
    CGFloat minY = layout.ground - 0.15;
    CGFloat maxY = layout.spark.y + (portrait ? 0.95 : 1.25);
    layout.bounds = CGRectMake(minX, minY, maxX - minX, maxY - minY);
    return layout;
}

#pragma mark - Pen and ink

static void StrokePath(CGContextRef context, CGPathRef path, CGFloat width, CGColorRef color) {
    CGContextSaveGState(context);
    CGContextSetLineCap(context, kCGLineCapRound);
    CGContextSetLineJoin(context, kCGLineJoinRound);
    CGContextSetLineWidth(context, width);
    CGContextSetStrokeColorWithColor(context, color);
    CGContextAddPath(context, path);
    CGContextStrokePath(context);
    CGContextRestoreGState(context);
}

static void FillPath(CGContextRef context, CGPathRef path, CGColorRef color) {
    CGContextSaveGState(context);
    CGContextSetFillColorWithColor(context, color);
    CGContextAddPath(context, path);
    CGContextFillPath(context);
    CGContextRestoreGState(context);
}

// A line gone over twice, the second time lighter and a little off, like a pen sketch.
static void SketchPath(CGContextRef context, CGPathRef path, CGFloat width, CGColorRef color, CGFloat dx, CGFloat dy) {
    StrokePath(context, path, width, color);
    CGColorRef faint = CGColorCreateCopyWithAlpha(color, CGColorGetAlpha(color) * 0.45);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, dx, dy);
    StrokePath(context, path, width * 0.55, faint);
    CGContextRestoreGState(context);
    CGColorRelease(faint);
}

// The same, but the second line is scaled around the origin instead of moved: it keeps the symmetry of a turning part.
static void SketchSymmetric(CGContextRef context, CGPathRef path, CGFloat width, CGColorRef color, CGFloat spread) {
    StrokePath(context, path, width, color);
    CGColorRef faint = CGColorCreateCopyWithAlpha(color, CGColorGetAlpha(color) * 0.45);
    CGContextSaveGState(context);
    CGContextScaleCTM(context, 1.0 + spread, 1.0 + spread);
    StrokePath(context, path, width * 0.55, faint);
    CGContextRestoreGState(context);
    CGColorRelease(faint);
}

// Short parallel strokes over `rect`, the way Leonardo shaded: the caller clips them to the shape.
static void Hatch(CGContextRef context, CGRect rect, CGFloat degrees, CGFloat spacing, CGFloat width, CGColorRef color,
                  uint32_t *seed) {
    CGPoint mid = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
    CGFloat reach = hypot(rect.size.width, rect.size.height) / 2.0;
    CGFloat radians = degrees * M_PI / 180.0;
    CGFloat dx = cos(radians);
    CGFloat dy = sin(radians);
    CGFloat stroke = spacing * 7.0;
    CGMutablePathRef lines = CGPathCreateMutable();
    for (CGFloat across = -reach; across <= reach; across += spacing) {
        CGFloat along = -reach - Uniform(seed, 0.0, stroke);
        while (along < reach) {
            CGFloat length = stroke * Uniform(seed, 0.6, 1.4);
            CGFloat shift = across + spacing * Uniform(seed, -0.2, 0.2);
            CGFloat tilt = spacing * Uniform(seed, -0.3, 0.3);
            CGPathMoveToPoint(lines, NULL, mid.x + dx * along - dy * shift, mid.y + dy * along + dx * shift);
            CGPathAddLineToPoint(lines, NULL, mid.x + dx * (along + length) - dy * (shift + tilt),
                                 mid.y + dy * (along + length) + dx * (shift + tilt));
            along += length + spacing * Uniform(seed, 0.2, 1.2);
        }
    }
    StrokePath(context, lines, width, color);
    CGPathRelease(lines);
}

// A free-hand line: it overshoots its ends a little and bows slightly.
static void AddSketchLine(CGMutablePathRef path, CGPoint a, CGPoint b, CGFloat overshoot, uint32_t *seed) {
    CGPoint direction = Direction(a, b);
    CGFloat length = hypot(b.x - a.x, b.y - a.y);
    CGPoint start = Along(a, direction, -overshoot * Uniform(seed, 0.2, 1.0));
    CGPoint end = Along(b, direction, overshoot * Uniform(seed, 0.2, 1.0));
    CGFloat bow = length * Uniform(seed, -0.008, 0.008);
    CGPoint control = CGPointMake((start.x + end.x) / 2.0 - direction.y * bow, (start.y + end.y) / 2.0 + direction.x * bow);
    CGPathMoveToPoint(path, NULL, start.x, start.y);
    CGPathAddQuadCurveToPoint(path, NULL, control.x, control.y, end.x, end.y);
}

// A free-hand circle: slightly out of round, and its end runs past its start.
static void AddSketchCircle(CGMutablePathRef path, CGPoint center, CGFloat radius, uint32_t *seed) {
    CGFloat start = Uniform(seed, 0.0, 2.0 * M_PI);
    CGFloat sweep = 2.0 * M_PI + Uniform(seed, 0.15, 0.4);
    CGFloat wobble = Uniform(seed, 0.006, 0.014);
    CGFloat phase = Uniform(seed, 0.0, 2.0 * M_PI);
    NSInteger steps = 72;
    for (NSInteger i = 0; i <= steps; i++) {
        CGFloat t = (CGFloat)i / steps;
        CGFloat angle = start + sweep * t;
        CGFloat r = radius * (1.0 + wobble * sin(2.0 * angle + phase) + 0.01 * t);
        CGPoint point = Polar(center, r, angle);
        if (i == 0) {
            CGPathMoveToPoint(path, NULL, point.x, point.y);
        } else {
            CGPathAddLineToPoint(path, NULL, point.x, point.y);
        }
    }
}

static CGPathRef CreateWedge(CGFloat from, CGFloat to, CGFloat radius) CF_RETURNS_RETAINED;
static CGPathRef CreateWedge(CGFloat from, CGFloat to, CGFloat radius) {
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, 0.0, 0.0);
    CGPathAddArc(path, NULL, 0.0, 0.0, radius, from, to, false);
    CGPathCloseSubpath(path);
    return path;
}

static CGPathRef CreateCircle(CGPoint center, CGFloat radius) CF_RETURNS_RETAINED;
static CGPathRef CreateCircle(CGPoint center, CGFloat radius) {
    return CGPathCreateWithEllipseInRect(CGRectMake(center.x - radius, center.y - radius, radius * 2.0, radius * 2.0),
                                         NULL);
}

// The belt's straight runs touch both pulleys on the lines at angle phi + beta and phi - beta from each centre.
static void BeltAngles(CGPoint big, CGFloat bigRadius, CGPoint small, CGFloat smallRadius, CGFloat *phi, CGFloat *beta) {
    CGFloat distance = hypot(small.x - big.x, small.y - big.y);
    *phi = atan2(small.y - big.y, small.x - big.x);
    *beta = acos(fmin(fmax((bigRadius - smallRadius) / distance, -1.0), 1.0));
}

#pragma mark - Text

static NSFont *ScriptFont(CGFloat size) {
    NSArray<NSString *> *names = @[ @"Apple-Chancery", @"SnellRoundhand", @"Baskerville-Italic" ];
    for (NSString *name in names) {
        NSFont *font = [NSFont fontWithName:name size:size];
        if (font != nil) {
            return font;
        }
    }
    return [NSFont systemFontOfSize:size];
}

static NSAttributedString *Styled(NSString *text, NSFont *font, CGColorRef color, CGFloat lineHeight) {
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    attributes[(__bridge id)kCTFontAttributeName] = font;
    attributes[(__bridge id)kCTForegroundColorAttributeName] = (__bridge id)color;
    if (lineHeight > 0.0) {
        CTParagraphStyleSetting settings[2] = {
            {kCTParagraphStyleSpecifierMinimumLineHeight, sizeof(CGFloat), &lineHeight},
            {kCTParagraphStyleSpecifierMaximumLineHeight, sizeof(CGFloat), &lineHeight},
        };
        CTParagraphStyleRef style = CTParagraphStyleCreate(settings, 2);
        attributes[(__bridge id)kCTParagraphStyleAttributeName] = (__bridge id)style;
        CFRelease(style);
    }
    return [[NSAttributedString alloc] initWithString:text attributes:attributes];
}

// One line of text at `point`: `align` 0 puts its start there, 0.5 its middle. Mirrored, it reads right to left, the
// way Leonardo wrote his notes.
static void DrawLine(CGContextRef context, NSString *text, NSFont *font, CGColorRef color, CGPoint point, CGFloat align,
                     BOOL mirrored, CGFloat degrees) {
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)Styled(text, font, color, 0.0));
    CGFloat width = (CGFloat)CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, point.x, point.y);
    CGContextRotateCTM(context, degrees * M_PI / 180.0);
    if (mirrored) {
        CGContextScaleCTM(context, -1.0, 1.0);
    }
    CGContextSetTextMatrix(context, CGAffineTransformIdentity);
    CGContextSetTextPosition(context, -width * align, 0.0);
    CTLineDraw(line, context);
    CGContextRestoreGState(context);
    CFRelease(line);
}

static void DrawParagraph(CGContextRef context, NSString *text, NSFont *font, CGColorRef color, CGRect box,
                          BOOL mirrored, CGFloat degrees) {
    NSAttributedString *styled = Styled(text, font, color, ceil(font.pointSize * 1.3));
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)styled);
    CGPathRef path = CGPathCreateWithRect(CGRectMake(0.0, 0.0, box.size.width, box.size.height), NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, CGRectGetMidX(box), CGRectGetMidY(box));
    CGContextRotateCTM(context, degrees * M_PI / 180.0);
    if (mirrored) {
        CGContextScaleCTM(context, -1.0, 1.0);
    }
    CGContextTranslateCTM(context, -box.size.width / 2.0, -box.size.height / 2.0);
    CGContextSetTextMatrix(context, CGAffineTransformIdentity);
    CTFrameDraw(frame, context);
    CGContextRestoreGState(context);
    CFRelease(frame);
    CGPathRelease(path);
    CFRelease(setter);
}

#pragma mark - Paper

// Dark specks to tile over the paper, one pixel per pixel.
static CGImageRef CreateGrainTile(size_t side) CF_RETURNS_RETAINED;
static CGImageRef CreateGrainTile(size_t side) {
    CGContextRef context = CreateContext(side, side);
    if (context == NULL) {
        return NULL;
    }
    uint8_t *pixels = CGBitmapContextGetData(context);
    size_t bytesPerRow = CGBitmapContextGetBytesPerRow(context);
    uint32_t seed = 23u;
    for (size_t y = 0; y < side; y++) {
        for (size_t x = 0; x < side; x++) {
            CGFloat r = Random(&seed);
            CGFloat alpha = r * r * r * 0.11;
            uint8_t *pixel = pixels + y * bytesPerRow + x * 4;
            pixel[0] = (uint8_t)(20.0 * alpha);
            pixel[1] = (uint8_t)(42.0 * alpha);
            pixel[2] = (uint8_t)(70.0 * alpha);
            pixel[3] = (uint8_t)(255.0 * alpha);
        }
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

static void DrawSoftSpot(CGContextRef context, CGPoint center, CGFloat radius, CGFloat squash, CGFloat angle,
                         const CGFloat rgb[3], CGFloat alpha) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat components[12] = {
        rgb[0] / 255.0, rgb[1] / 255.0, rgb[2] / 255.0, alpha,
        rgb[0] / 255.0, rgb[1] / 255.0, rgb[2] / 255.0, alpha * 0.45,
        rgb[0] / 255.0, rgb[1] / 255.0, rgb[2] / 255.0, 0.0,
    };
    CGFloat locations[3] = {0.0, 0.55, 1.0};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, 3);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, center.x, center.y);
    CGContextRotateCTM(context, angle);
    CGContextScaleCTM(context, 1.0, squash);
    CGContextDrawRadialGradient(context, gradient, CGPointZero, 0.0, CGPointZero, radius, 0);
    CGContextRestoreGState(context);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
}

static void DrawParchment(CGContextRef context, CGSize size, CGFloat pixelScale) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat components[12] = {
        242.0 / 255.0, 230.0 / 255.0, 202.0 / 255.0, 1.0,
        229.0 / 255.0, 211.0 / 255.0, 173.0 / 255.0, 1.0,
        184.0 / 255.0, 146.0 / 255.0, 92.0 / 255.0, 1.0,
    };
    CGFloat locations[3] = {0.0, 0.62, 1.0};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, 3);
    CGPoint center = CGPointMake(size.width * 0.48, size.height * 0.54);
    CGContextDrawRadialGradient(context, gradient, center, 0.0, center, hypot(size.width, size.height) * 0.56,
                                kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);

    uint32_t seed = 41u;
    CGFloat side = MAX(size.width, size.height);
    static const CGFloat kStain[3] = {160.0, 112.0, 58.0};
    for (NSInteger i = 0; i < 16; i++) {
        CGPoint at = CGPointMake(Uniform(&seed, 0.0, size.width), Uniform(&seed, 0.0, size.height));
        DrawSoftSpot(context, at, side * Uniform(&seed, 0.05, 0.26), Uniform(&seed, 0.45, 1.0),
                     Uniform(&seed, 0.0, M_PI), kStain, Uniform(&seed, 0.05, 0.13));
    }
    static const CGFloat kFoxing[3] = {138.0, 92.0, 48.0};
    for (NSInteger i = 0; i < 60; i++) {
        CGPoint at = CGPointMake(Uniform(&seed, 0.0, size.width), Uniform(&seed, 0.0, size.height));
        DrawSoftSpot(context, at, side * Uniform(&seed, 0.001, 0.004), 1.0, 0.0, kFoxing, Uniform(&seed, 0.08, 0.22));
    }

    CGMutablePathRef fibres = CGPathCreateMutable();
    for (NSInteger i = 0; i < 140; i++) {
        CGPoint a = CGPointMake(Uniform(&seed, 0.0, size.width), Uniform(&seed, 0.0, size.height));
        CGFloat angle = Uniform(&seed, 0.0, M_PI);
        CGFloat length = side * Uniform(&seed, 0.006, 0.02);
        CGPoint b = Polar(a, length, angle);
        CGPoint control = Polar(Polar(a, length / 2.0, angle), length * 0.2, angle + M_PI_2);
        CGPathMoveToPoint(fibres, NULL, a.x, a.y);
        CGPathAddQuadCurveToPoint(fibres, NULL, control.x, control.y, b.x, b.y);
    }
    CGColorRef fibre = CGColorCreateSRGB(120.0 / 255.0, 84.0 / 255.0, 46.0 / 255.0, 0.07);
    StrokePath(context, fibres, 0.6, fibre);
    CGColorRelease(fibre);
    CGPathRelease(fibres);

    CGImageRef grain = CreateGrainTile(128);
    if (grain != NULL) {
        CGContextDrawTiledImage(context, CGRectMake(0.0, 0.0, 128.0 / pixelScale, 128.0 / pixelScale), grain);
        CGImageRelease(grain);
    }
}

#pragma mark - Parts

// A part drawn once into an image `extent` machine units on each side of its centre, y up.
static CGImageRef CreatePartImage(CGFloat extent, CGFloat pixelsPerUnit, void (^draw)(CGContextRef context))
    CF_RETURNS_RETAINED;
static CGImageRef CreatePartImage(CGFloat extent, CGFloat pixelsPerUnit, void (^draw)(CGContextRef context)) {
    size_t side = (size_t)MAX(4.0, ceil(extent * 2.0 * pixelsPerUnit));
    CGContextRef context = CreateContext(side, side);
    if (context == NULL) {
        return NULL;
    }
    CGContextTranslateCTM(context, side / 2.0, side / 2.0);
    CGContextScaleCTM(context, pixelsPerUnit, pixelsPerUnit);
    draw(context);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

// The Yellow Tech rosette as a toothed wheel, shaded lobe by lobe so that a turn of 45 degrees gives the same picture.
static void DrawRosette(CGContextRef context) {
    CGColorRef paper = CreateColor(kPaper, 0.95);
    CGColorRef ink = CreateColor(kInk, 0.9);
    CGColorRef shade = CreateColor(kInk, 0.68);
    CGColorRef cross = CreateColor(kInk, 0.42);
    CGColorRef ring = CreateColor(kInk, 0.5);
    CGMutablePathRef rosette = SIRinascimenclaudeCreateLogoPath(SIRinascimenclaudeLogoRosette, CGAffineTransformIdentity);
    FillPath(context, rosette, paper);

    CGFloat half = M_PI / kLobes;
    CGPathRef wedge = CreateWedge(-half, half, 1.2);
    CGPathRef rivet = CreateCircle(CGPointMake(0.8, 0.0), 0.04);
    for (NSInteger lobe = 0; lobe < kLobes; lobe++) {
        uint32_t seed = 11u;
        CGContextSaveGState(context);
        CGContextRotateCTM(context, lobe * 2.0 * half);
        CGContextSaveGState(context);
        CGContextAddPath(context, rosette);
        CGContextClip(context);
        CGContextAddPath(context, wedge);
        CGContextClip(context);
        CGRect box = CGRectMake(0.0, -0.5, 1.1, 1.0);
        Hatch(context, box, 62.0, 0.026, 0.009, shade, &seed);
        Hatch(context, box, -28.0, 0.042, 0.006, cross, &seed);
        CGContextRestoreGState(context);
        FillPath(context, rivet, paper);
        StrokePath(context, rivet, 0.008, ink);
        CGContextRestoreGState(context);
    }
    CGPathRelease(rivet);
    CGPathRelease(wedge);

    CGPathRef inner = CreateCircle(CGPointZero, 0.63);
    StrokePath(context, inner, 0.008, ring);
    CGPathRelease(inner);
    SketchSymmetric(context, rosette, 0.018, ink, 0.009);
    CGPathRelease(rosette);
    CGColorRelease(paper);
    CGColorRelease(ink);
    CGColorRelease(shade);
    CGColorRelease(cross);
    CGColorRelease(ring);
}

// The back face of the rosette, seen past its edge: darker, and with the same eightfold symmetry as the front.
static void DrawRosetteSide(CGContextRef context) {
    CGColorRef paper = CreateColor(kPaper, 0.95);
    CGColorRef shade = CreateColor(kInk, 0.6);
    CGColorRef ink = CreateColor(kInk, 0.85);
    CGMutablePathRef rosette = SIRinascimenclaudeCreateLogoPath(SIRinascimenclaudeLogoRosette, CGAffineTransformIdentity);
    FillPath(context, rosette, paper);
    CGFloat half = M_PI / kLobes;
    CGPathRef wedge = CreateWedge(-half, half, 1.2);
    for (NSInteger lobe = 0; lobe < kLobes; lobe++) {
        uint32_t seed = 29u;
        CGContextSaveGState(context);
        CGContextRotateCTM(context, lobe * 2.0 * half);
        CGContextAddPath(context, rosette);
        CGContextClip(context);
        CGContextAddPath(context, wedge);
        CGContextClip(context);
        Hatch(context, CGRectMake(0.0, -0.5, 1.1, 1.0), 80.0, 0.018, 0.007, shade, &seed);
        CGContextRestoreGState(context);
    }
    CGPathRelease(wedge);
    SketchSymmetric(context, rosette, 0.014, ink, 0.008);
    CGPathRelease(rosette);
    CGColorRelease(paper);
    CGColorRelease(shade);
    CGColorRelease(ink);
}

// The badge's star: it stays upright on the axle while the rosette turns around it.
static void DrawStar(CGContextRef context) {
    CGColorRef yellow = CreateColor(kYellow, 0.97);
    CGColorRef ochre = CGColorCreateSRGB(186.0 / 255.0, 124.0 / 255.0, 24.0 / 255.0, 0.42);
    CGColorRef ink = CreateColor(kInk, 0.9);
    CGMutablePathRef star = SIRinascimenclaudeCreateLogoPath(SIRinascimenclaudeLogoStar, CGAffineTransformIdentity);
    FillPath(context, star, yellow);

    // Light from the upper left: the lower right half of the star is shaded.
    uint32_t seed = 5u;
    CGContextSaveGState(context);
    CGContextAddPath(context, star);
    CGContextClip(context);
    CGMutablePathRef shadow = CGPathCreateMutable();
    CGPathMoveToPoint(shadow, NULL, -0.6, -0.6);
    CGPathAddLineToPoint(shadow, NULL, 0.6, 0.6);
    CGPathAddLineToPoint(shadow, NULL, 0.6, -0.6);
    CGPathCloseSubpath(shadow);
    CGContextAddPath(context, shadow);
    CGContextClip(context);
    Hatch(context, CGRectMake(-0.55, -0.55, 1.1, 1.1), -40.0, 0.026, 0.007, ochre, &seed);
    CGContextRestoreGState(context);
    CGPathRelease(shadow);

    SketchPath(context, star, 0.016, ink, 0.008, -0.006);
    CGPathRef pin = CreateCircle(CGPointZero, 0.03);
    FillPath(context, pin, ink);
    CGPathRelease(pin);
    CGPathRelease(star);
    CGColorRelease(yellow);
    CGColorRelease(ochre);
    CGColorRelease(ink);
}

// The lantern pinion: two discs held by six staves, drawn stave by stave so that a turn of 60 degrees looks the same.
static void DrawPinion(CGContextRef context) {
    CGColorRef paper = CreateColor(kPaper, 0.95);
    CGColorRef ink = CreateColor(kInk, 0.9);
    CGColorRef light = CreateColor(kInk, 0.3);
    CGColorRef dark = CreateColor(kInk, 0.7);
    CGColorRef line = CreateColor(kInk, 0.55);
    CGPathRef disc = CreateCircle(CGPointZero, kPinionRim);
    FillPath(context, disc, paper);

    CGFloat half = M_PI / kStaves;
    CGPathRef wedge = CreateWedge(-half, half, kPinionRim + 0.1);
    CGPathRef stave = CreateCircle(CGPointMake(kPinionPitch, 0.0), kStaveRadius);
    CGMutablePathRef plank = CGPathCreateMutable();
    CGPathAddRect(plank, NULL, CGRectMake(0.13, -0.05, 0.5, 0.1));
    for (NSInteger index = 0; index < kStaves; index++) {
        uint32_t seed = 17u;
        CGContextSaveGState(context);
        CGContextRotateCTM(context, index * 2.0 * half);
        CGContextSaveGState(context);
        CGContextAddPath(context, disc);
        CGContextClip(context);
        CGContextAddPath(context, wedge);
        CGContextClip(context);
        Hatch(context, CGRectMake(0.0, -0.5, 0.95, 1.0), 70.0, 0.05, 0.006, light, &seed);
        CGContextRestoreGState(context);
        StrokePath(context, plank, 0.008, line);
        CGContextSaveGState(context);
        CGContextAddPath(context, stave);
        CGContextClip(context);
        FillPath(context, stave, paper);
        Hatch(context, CGRectMake(kPinionPitch - 0.1, -0.1, 0.2, 0.2), -40.0, 0.016, 0.006, dark, &seed);
        CGContextRestoreGState(context);
        StrokePath(context, stave, 0.012, ink);
        CGContextRestoreGState(context);
    }
    CGPathRelease(plank);
    CGPathRelease(stave);
    CGPathRelease(wedge);

    CGPathRef inner = CreateCircle(CGPointZero, 0.62);
    StrokePath(context, inner, 0.008, line);
    CGPathRelease(inner);
    CGPathRef hub = CreateCircle(CGPointZero, 0.13);
    FillPath(context, hub, paper);
    StrokePath(context, hub, 0.01, ink);
    CGPathRelease(hub);
    CGMutablePathRef nut = CGPathCreateMutable();
    for (NSInteger i = 0; i < 6; i++) {
        CGPoint corner = Polar(CGPointZero, 0.06, i * M_PI / 3.0);
        if (i == 0) {
            CGPathMoveToPoint(nut, NULL, corner.x, corner.y);
        } else {
            CGPathAddLineToPoint(nut, NULL, corner.x, corner.y);
        }
    }
    CGPathCloseSubpath(nut);
    FillPath(context, nut, dark);
    CGPathRelease(nut);
    SketchSymmetric(context, disc, 0.016, ink, 0.01);
    CGPathRelease(disc);
    CGColorRelease(paper);
    CGColorRelease(ink);
    CGColorRelease(light);
    CGColorRelease(dark);
    CGColorRelease(line);
}

static void DrawSparkSide(CGContextRef context) {
    CGColorRef side = CGColorCreateSRGB(150.0 / 255.0, 72.0 / 255.0, 46.0 / 255.0, 0.95);
    CGColorRef shade = CreateColor(kInk, 0.4);
    CGColorRef ink = CreateColor(kInk, 0.85);
    CGMutablePathRef spark = SIRinascimenclaudeCreateLogoPath(SIRinascimenclaudeLogoSpark,
                                                               CGAffineTransformMakeScale(kSparkScale, kSparkScale));
    FillPath(context, spark, side);
    uint32_t seed = 37u;
    CGContextSaveGState(context);
    CGContextAddPath(context, spark);
    CGContextClip(context);
    Hatch(context, CGRectMake(-0.95, -0.95, 1.9, 1.9), 50.0, 0.02, 0.006, shade, &seed);
    CGContextRestoreGState(context);
    StrokePath(context, spark, 0.011, ink);
    CGPathRelease(spark);
    CGColorRelease(side);
    CGColorRelease(shade);
    CGColorRelease(ink);
}

static void DrawSpark(CGContextRef context) {
    CGColorRef claude = CreateColor(kClaude, 0.95);
    CGColorRef shade = CGColorCreateSRGB(150.0 / 255.0, 70.0 / 255.0, 44.0 / 255.0, 0.32);
    CGColorRef ink = CreateColor(kInk, 0.88);
    CGMutablePathRef spark = SIRinascimenclaudeCreateLogoPath(SIRinascimenclaudeLogoSpark,
                                                               CGAffineTransformMakeScale(kSparkScale, kSparkScale));
    FillPath(context, spark, claude);
    uint32_t seed = 31u;
    CGContextSaveGState(context);
    CGContextAddPath(context, spark);
    CGContextClip(context);
    Hatch(context, CGRectMake(-0.95, -0.95, 1.9, 1.9), -40.0, 0.03, 0.006, shade, &seed);
    CGContextRestoreGState(context);
    SketchPath(context, spark, 0.012, ink, 0.007, -0.005);
    CGPathRef pin = CreateCircle(CGPointZero, 0.035);
    FillPath(context, pin, ink);
    CGPathRelease(pin);
    CGPathRelease(spark);
    CGColorRelease(claude);
    CGColorRelease(shade);
    CGColorRelease(ink);
}

#pragma mark - Page

// A wooden beam from a to b: outlined, with grain along it and its lower side shaded.
static void DrawBeam(CGContextRef context, CGPoint a, CGPoint b, CGFloat width, CGColorRef ink, CGColorRef shade,
                     uint32_t *seed) {
    CGPoint direction = Direction(a, b);
    CGPoint normal = CGPointMake(-direction.y, direction.x);
    CGFloat h = width / 2.0;
    CGPoint corners[4] = {
        CGPointMake(a.x + normal.x * h, a.y + normal.y * h),
        CGPointMake(b.x + normal.x * h, b.y + normal.y * h),
        CGPointMake(b.x - normal.x * h, b.y - normal.y * h),
        CGPointMake(a.x - normal.x * h, a.y - normal.y * h),
    };
    CGMutablePathRef body = CGPathCreateMutable();
    CGPathAddLines(body, NULL, corners, 4);
    CGPathCloseSubpath(body);
    CGColorRef paper = CreateColor(kPaper, 0.9);
    FillPath(context, body, paper);
    CGColorRelease(paper);

    // The half away from the light gets the hatching.
    CGFloat side = (normal.x - normal.y) > 0.0 ? 1.0 : -1.0;
    CGMutablePathRef shaded = CGPathCreateMutable();
    CGPoint inner[4] = {
        a,
        b,
        CGPointMake(b.x + side * normal.x * h, b.y + side * normal.y * h),
        CGPointMake(a.x + side * normal.x * h, a.y + side * normal.y * h),
    };
    CGPathAddLines(shaded, NULL, inner, 4);
    CGPathCloseSubpath(shaded);
    CGContextSaveGState(context);
    CGContextAddPath(context, shaded);
    CGContextClip(context);
    Hatch(context, CGPathGetBoundingBox(shaded), -40.0, 0.028, 0.006, shade, seed);
    CGContextRestoreGState(context);
    CGPathRelease(shaded);

    CGMutablePathRef lines = CGPathCreateMutable();
    for (NSInteger i = 0; i < 4; i++) {
        AddSketchLine(lines, corners[i], corners[(i + 1) % 4], width * 0.35, seed);
    }
    CGFloat length = hypot(b.x - a.x, b.y - a.y);
    for (NSInteger i = 0; i < 2; i++) {
        CGFloat offset = h * Uniform(seed, -0.5, 0.5);
        CGFloat from = length * Uniform(seed, 0.05, 0.3);
        CGFloat to = length * Uniform(seed, 0.6, 0.95);
        AddSketchLine(lines, CGPointMake(a.x + direction.x * from + normal.x * offset, a.y + direction.y * from + normal.y * offset),
                      CGPointMake(a.x + direction.x * to + normal.x * offset, a.y + direction.y * to + normal.y * offset), 0.0,
                      seed);
    }
    StrokePath(context, lines, 0.01, ink);
    CGPathRelease(lines);
    CGPathRelease(body);
}

static void DrawFrame(CGContextRef context, SIRinascimenclaudeLayout layout) {
    CGColorRef ink = CreateColor(kInk, 0.8);
    CGColorRef shade = CreateColor(kInk, 0.42);
    uint32_t seed = 3u;
    CGFloat left = CGRectGetMinX(layout.bounds) + 0.15;
    CGFloat right = CGRectGetMaxX(layout.bounds) - 0.15;
    CGPoint axles[3] = {CGPointZero, layout.pinion, layout.spark};
    for (NSInteger i = 0; i < 3; i++) {
        CGPoint foot = CGPointMake(axles[i].x, layout.ground);
        CGFloat room = 10.0;
        for (NSInteger j = 0; j < 3; j++) {
            if (j != i) {
                room = MIN(room, fabs(axles[j].x - axles[i].x));
            }
        }
        CGFloat brace = MIN(MIN(0.45, (axles[i].y - layout.ground) * 0.4), room * 0.45);
        DrawBeam(context, CGPointMake(foot.x - brace, layout.ground), CGPointMake(foot.x, layout.ground + brace), 0.07, ink,
                 shade, &seed);
        DrawBeam(context, CGPointMake(foot.x + brace, layout.ground), CGPointMake(foot.x, layout.ground + brace), 0.07, ink,
                 shade, &seed);
        DrawBeam(context, foot, axles[i], 0.13, ink, shade, &seed);
    }
    DrawBeam(context, CGPointMake(left, layout.ground), CGPointMake(right, layout.ground), 0.16, ink, shade, &seed);
    // The shadow the frame casts on the ground, hatched under the base beam.
    CGColorRef ground = CreateColor(kInk, 0.28);
    CGContextSaveGState(context);
    CGMutablePathRef band = CGPathCreateMutable();
    CGPathMoveToPoint(band, NULL, left + 0.1, layout.ground - 0.1);
    CGPathAddLineToPoint(band, NULL, right + 0.05, layout.ground - 0.1);
    CGPathAddLineToPoint(band, NULL, right - 0.25, layout.ground - 0.34);
    CGPathAddLineToPoint(band, NULL, left + 0.3, layout.ground - 0.34);
    CGPathCloseSubpath(band);
    CGContextAddPath(context, band);
    CGContextClip(context);
    Hatch(context, CGPathGetBoundingBox(band), -40.0, 0.032, 0.006, ground, &seed);
    CGContextRestoreGState(context);
    CGPathRelease(band);
    CGColorRelease(ground);

    CGFloat feet[2] = {left + 0.2, right - 0.2};
    for (NSInteger i = 0; i < 2; i++) {
        DrawBeam(context, CGPointMake(feet[i] - 0.17, layout.ground - 0.13), CGPointMake(feet[i] + 0.17, layout.ground - 0.13),
                 0.1, ink, shade, &seed);
    }
    CGColorRelease(ink);
    CGColorRelease(shade);
}

// The pinion's back disc: a circle, so it does not need to turn and lives on the page.
static void DrawPinionSide(CGContextRef context, SIRinascimenclaudeLayout layout) {
    CGColorRef paper = CreateColor(kPaper, 0.95);
    CGColorRef shade = CreateColor(kInk, 0.55);
    CGColorRef ink = CreateColor(kInk, 0.85);
    CGPoint center = CGPointMake(layout.pinion.x + kPinionDepth.x, layout.pinion.y + kPinionDepth.y);
    CGPathRef disc = CreateCircle(center, kPinionRim);
    FillPath(context, disc, paper);
    uint32_t seed = 43u;
    CGContextSaveGState(context);
    CGContextAddPath(context, disc);
    CGContextClip(context);
    Hatch(context, CGPathGetBoundingBox(disc), -40.0, 0.02, 0.007, shade, &seed);
    CGContextRestoreGState(context);
    SketchPath(context, disc, 0.014, ink, 0.008, -0.006);
    CGPathRelease(disc);
    CGColorRelease(paper);
    CGColorRelease(shade);
    CGColorRelease(ink);
}

static void DrawBelt(CGContextRef context, SIRinascimenclaudeLayout layout) {
    CGColorRef ink = CreateColor(kInk, 0.78);
    CGColorRef paper = CreateColor(kPaper, 0.9);
    CGFloat phi = 0.0;
    CGFloat beta = 0.0;
    BeltAngles(layout.pinion, kPinionPulley, layout.spark, kSparkPulley, &phi, &beta);
    uint32_t seed = 9u;
    CGMutablePathRef edges = CGPathCreateMutable();
    for (NSInteger run = 0; run < 2; run++) {
        CGFloat angle = run == 0 ? phi + beta : phi - beta;
        CGPoint from = Polar(layout.pinion, kPinionPulley, angle);
        CGPoint to = Polar(layout.spark, kSparkPulley, angle);
        CGPoint normal = CGPointMake(cos(angle), sin(angle));
        CGMutablePathRef band = CGPathCreateMutable();
        CGPoint corners[4] = {
            Along(from, normal, 0.022), Along(to, normal, 0.022), Along(to, normal, -0.022), Along(from, normal, -0.022),
        };
        CGPathAddLines(band, NULL, corners, 4);
        CGPathCloseSubpath(band);
        FillPath(context, band, paper);
        CGPathRelease(band);
        AddSketchLine(edges, corners[0], corners[1], 0.0, &seed);
        AddSketchLine(edges, corners[3], corners[2], 0.0, &seed);
    }
    StrokePath(context, edges, 0.008, ink);
    CGPathRelease(edges);
    CGPathRef pulley = CreateCircle(layout.spark, kSparkPulley + 0.02);
    FillPath(context, pulley, paper);
    StrokePath(context, pulley, 0.01, ink);
    CGPathRelease(pulley);
    CGColorRelease(ink);
    CGColorRelease(paper);
}

// The badge's star built from four circles, in red chalk, with the star inked over it.
static void DrawStarStudy(CGContextRef context, CGPoint center, CGFloat radius, NSFont *font) {
    CGColorRef chalk = CreateColor(kSanguine, 0.5);
    CGColorRef ink = CreateColor(kInk, 0.8);
    CGColorRef wash = CreateColor(kYellow, 0.55);
    uint32_t seed = 13u;
    CGMutablePathRef construction = CGPathCreateMutable();
    CGFloat r = radius;
    CGPathAddRect(construction, NULL, CGRectMake(center.x - r, center.y - r, r * 2.0, r * 2.0));
    AddSketchLine(construction, CGPointMake(center.x - r * 1.3, center.y), CGPointMake(center.x + r * 1.3, center.y), 0.0,
                  &seed);
    AddSketchLine(construction, CGPointMake(center.x, center.y - r * 1.3), CGPointMake(center.x, center.y + r * 1.3), 0.0,
                  &seed);
    AddSketchLine(construction, CGPointMake(center.x - r, center.y - r), CGPointMake(center.x + r, center.y + r), 0.0, &seed);
    AddSketchLine(construction, CGPointMake(center.x - r, center.y + r), CGPointMake(center.x + r, center.y - r), 0.0, &seed);
    for (NSInteger i = 0; i < 4; i++) {
        CGFloat sx = (i % 2 == 0) ? 1.0 : -1.0;
        CGFloat sy = (i < 2) ? 1.0 : -1.0;
        AddSketchCircle(construction, CGPointMake(center.x + sx * r, center.y + sy * r), r, &seed);
    }
    CGContextSaveGState(context);
    CGContextClipToRect(context, CGRectMake(center.x - r * 1.45, center.y - r * 1.45, r * 2.9, r * 2.9));
    StrokePath(context, construction, MAX(0.5, r * 0.012), chalk);
    CGContextRestoreGState(context);
    CGPathRelease(construction);

    CGAffineTransform transform = CGAffineTransformMake(r * 2.0, 0.0, 0.0, r * 2.0, center.x, center.y);
    CGMutablePathRef star = SIRinascimenclaudeCreateLogoPath(SIRinascimenclaudeLogoStar, transform);
    FillPath(context, star, wash);
    SketchPath(context, star, MAX(0.6, r * 0.022), ink, r * 0.012, -r * 0.01);
    CGPathRelease(star);
    DrawLine(context, kNoteStar, font, ink, CGPointMake(center.x, center.y - r * 1.75), 0.5, YES, 0.0);
    CGColorRelease(chalk);
    CGColorRelease(ink);
    CGColorRelease(wash);
}

// Clawd drawn as a study: the cells shaded, the outline inked, a measure under it.
static void DrawClawdStudy(CGContextRef context, CGPoint center, CGFloat cell, NSFont *font) {
    CGColorRef ink = CreateColor(kInk, 0.82);
    CGColorRef shade = CreateColor(kInk, 0.4);
    CGColorRef wash = CreateColor(kClaude, 0.45);
    CGColorRef chalk = CreateColor(kSanguine, 0.6);
    CGFloat width = kClawdColumns * cell;
    CGFloat height = kClawdRows * cell * 2.0;
    CGPoint origin = CGPointMake(center.x - width / 2.0, center.y - height / 2.0);
    CGMutablePathRef body = CGPathCreateMutable();
    CGMutablePathRef eyes = CGPathCreateMutable();
    CGMutablePathRef outline = CGPathCreateMutable();
    uint32_t seed = 19u;
    for (NSInteger row = 0; row < kClawdRows; row++) {
        for (NSInteger column = 0; column < kClawdColumns; column++) {
            CGFloat x = origin.x + column * cell;
            CGFloat y = origin.y + (kClawdRows - 1 - row) * cell * 2.0;
            CGRect rect = CGRectMake(x, y, cell, cell * 2.0);
            if (kClawdCells[row][column] != '#') {
                if (row == 1 && (column == 5 || column == 12)) {
                    CGPathAddRect(eyes, NULL, rect);
                }
                continue;
            }
            CGPathAddRect(body, NULL, rect);
            BOOL up = row > 0 && kClawdCells[row - 1][column] == '#';
            BOOL down = row < kClawdRows - 1 && kClawdCells[row + 1][column] == '#';
            BOOL left = column > 0 && kClawdCells[row][column - 1] == '#';
            BOOL right = column < kClawdColumns - 1 && kClawdCells[row][column + 1] == '#';
            CGFloat over = cell * 0.25;
            if (!up) {
                AddSketchLine(outline, CGPointMake(x, y + cell * 2.0), CGPointMake(x + cell, y + cell * 2.0), over, &seed);
            }
            if (!down) {
                AddSketchLine(outline, CGPointMake(x, y), CGPointMake(x + cell, y), over, &seed);
            }
            if (!left) {
                AddSketchLine(outline, CGPointMake(x, y), CGPointMake(x, y + cell * 2.0), over, &seed);
            }
            if (!right) {
                AddSketchLine(outline, CGPointMake(x + cell, y), CGPointMake(x + cell, y + cell * 2.0), over, &seed);
            }
        }
    }
    FillPath(context, body, wash);
    CGContextSaveGState(context);
    CGContextAddPath(context, body);
    CGContextClip(context);
    Hatch(context, CGRectMake(origin.x, origin.y, width, height), -40.0, cell * 0.45, MAX(0.5, cell * 0.09), shade, &seed);
    CGContextRestoreGState(context);
    FillPath(context, eyes, ink);
    StrokePath(context, outline, MAX(0.6, cell * 0.14), ink);

    CGMutablePathRef measure = CGPathCreateMutable();
    CGFloat y = origin.y - cell * 1.6;
    AddSketchLine(measure, CGPointMake(origin.x, y), CGPointMake(origin.x + width, y), 0.0, &seed);
    for (NSInteger i = 0; i <= kClawdColumns; i += 3) {
        CGFloat x = origin.x + i * cell;
        CGFloat tick = (i % 6 == 0) ? cell * 0.7 : cell * 0.4;
        CGPathMoveToPoint(measure, NULL, x, y - tick);
        CGPathAddLineToPoint(measure, NULL, x, y + tick);
    }
    StrokePath(context, measure, MAX(0.5, cell * 0.08), chalk);
    DrawLine(context, kNoteClawd, font, ink, CGPointMake(center.x, y - cell * 3.2), 0.5, YES, 0.0);
    CGPathRelease(measure);
    CGPathRelease(body);
    CGPathRelease(eyes);
    CGPathRelease(outline);
    CGColorRelease(ink);
    CGColorRelease(shade);
    CGColorRelease(wash);
    CGColorRelease(chalk);
}

@interface SIRinascimenclaudeView ()
@property(nonatomic, strong, nullable) NSTimer *frameTimer;
@property(nonatomic, strong, nullable) id<NSObject> willStopObserver;
@property(nonatomic, strong, nullable) CALayer *page;
@property(nonatomic, strong, nullable) CAShapeLayer *stitches;
@property(nonatomic, strong, nullable) CALayer *pinion;
@property(nonatomic, strong, nullable) CALayer *badgeSide;
@property(nonatomic, strong, nullable) CALayer *badge;
@property(nonatomic, strong, nullable) CALayer *star;
@property(nonatomic, strong, nullable) CALayer *sparkSide;
@property(nonatomic, strong, nullable) CALayer *spark;
@property(nonatomic, copy) NSArray<CAShapeLayer *> *strokes;
@property(nonatomic, strong, nullable) CAShapeLayer *compass;
@property(nonatomic) CFTimeInterval timeOrigin;
@property(nonatomic) BOOL sceneReleased;
- (CGImageRef)createPageImage:(NSSize)size scale:(CGFloat)scale CF_RETURNS_RETAINED;
- (CGPathRef)createCompassPathFrom:(CGPoint)center to:(CGPoint)tip radius:(CGFloat)radius CF_RETURNS_RETAINED;
@end

@implementation SIRinascimenclaudeView {
    SIRinascimenclaudeLayout _layout;
    CGPoint _origin;
    CGFloat _unit;
    CGFloat _badgeAngle;
    CGFloat _pinionAngle;
    CGFloat _stitchPeriod;
    CGFloat _strokeAlpha;
    CGFloat _compassAlpha;
    CGPoint _compassCenter[2];
    CGFloat _compassRadius[2];
    CGFloat _compassStart[2];
}

- (instancetype)initWithFrame:(NSRect)frame isPreview:(BOOL)isPreview {
    self = [super initWithFrame:frame isPreview:isPreview];
    if (self == nil) {
        return nil;
    }
    self.wantsLayer = YES;
    self.animationTimeInterval = kFrameInterval;

    _strokes = @[];
    _timeOrigin = CACurrentMediaTime();

    __weak typeof(self) weakSelf = self;
    _willStopObserver = [[NSDistributedNotificationCenter defaultCenter]
        addObserverForName:kWillStopNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(__unused NSNotification *note) {
                    [weakSelf stopAnimation];
                    [weakSelf releaseScene];
                }];
    [self buildScene];
    return self;
}

- (void)dealloc {
    [_frameTimer invalidate];
    if (_willStopObserver != nil) {
        [[NSDistributedNotificationCenter defaultCenter] removeObserver:_willStopObserver];
    }
}

- (BOOL)isOpaque {
    return YES;
}

- (BOOL)hasConfigureSheet {
    return NO;
}

- (nullable NSWindow *)configureSheet {
    return nil;
}

#pragma mark - Lifecycle

- (void)startAnimation {
    if (self.sceneReleased) {
        self.sceneReleased = NO;
        [self buildScene];
    }
    [super startAnimation];
    [self.frameTimer invalidate];
    __weak typeof(self) weakSelf = self;
    NSTimer *timer = [NSTimer timerWithTimeInterval:kFrameInterval
                                            repeats:YES
                                              block:^(NSTimer *firedTimer) {
                                                  if (weakSelf == nil) {
                                                      [firedTimer invalidate];
                                                      return;
                                                  }
                                                  [weakSelf advanceFrame];
                                              }];
    timer.tolerance = kFrameInterval / 8.0;
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    self.frameTimer = timer;
    [self advanceFrame];
}

- (void)stopAnimation {
    [self.frameTimer invalidate];
    self.frameTimer = nil;
    [super stopAnimation];
}

- (void)animateOneFrame {
    // Driven by frameTimer instead, see kFrameInterval.
}

- (void)setFrameSize:(NSSize)newSize {
    [super setFrameSize:newSize];
    if (!self.sceneReleased) {
        [self buildScene];
    }
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    if (!self.sceneReleased) {
        [self buildScene];
    }
}

#pragma mark - Scene

- (CGFloat)backingScale {
    CGFloat scale = self.window.backingScaleFactor;
    if (scale <= 0.0) {
        scale = [NSScreen mainScreen].backingScaleFactor;
    }
    return scale > 0.0 ? scale : 2.0;
}

- (CGPoint)viewPoint:(CGPoint)machine {
    return CGPointMake(_origin.x + machine.x * _unit, _origin.y + machine.y * _unit);
}

- (CGAffineTransform)machineToView {
    return CGAffineTransformMake(_unit, 0.0, 0.0, _unit, _origin.x, _origin.y);
}

- (void)releaseScene {
    self.sceneReleased = YES;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self.page removeFromSuperlayer];
    [self.stitches removeFromSuperlayer];
    [self.pinion removeFromSuperlayer];
    [self.badgeSide removeFromSuperlayer];
    [self.badge removeFromSuperlayer];
    [self.star removeFromSuperlayer];
    [self.sparkSide removeFromSuperlayer];
    [self.spark removeFromSuperlayer];
    for (CALayer *stroke in self.strokes) {
        [stroke removeFromSuperlayer];
    }
    [self.compass removeFromSuperlayer];
    [CATransaction commit];
    self.page = nil;
    self.stitches = nil;
    self.pinion = nil;
    self.badgeSide = nil;
    self.badge = nil;
    self.star = nil;
    self.sparkSide = nil;
    self.spark = nil;
    self.strokes = @[];
    self.compass = nil;
}

- (void)buildScene {
    [self releaseScene];
    self.sceneReleased = NO;
    CALayer *root = self.layer;
    NSSize size = self.bounds.size;
    if (root == nil || size.width < 1.0 || size.height < 1.0) {
        return;
    }

    _layout = MakeLayout(size.height > size.width * 1.1);
    CGRect bounds = _layout.bounds;
    CGFloat fitX = _layout.portrait ? 0.88 : 0.74;
    CGFloat fitY = _layout.portrait ? 0.62 : 0.82;
    _unit = MIN(size.width * fitX / bounds.size.width, size.height * fitY / bounds.size.height);
    CGPoint focus = _layout.portrait ? CGPointMake(size.width * 0.5, size.height * 0.5)
                                     : CGPointMake(size.width * 0.45, size.height * 0.44);
    _origin = CGPointMake(focus.x - CGRectGetMidX(bounds) * _unit, focus.y - CGRectGetMidY(bounds) * _unit);

    // Bitmaps at the screen's resolution, capped so a 5K display does not cost a 60 MB page.
    CGFloat scale = MIN([self backingScale], 2.0);
    CGFloat area = size.width * size.height * scale * scale;
    if (area > 9.5e6) {
        scale *= sqrt(9.5e6 / area);
    }
    CGFloat pixelsPerUnit = _unit * scale;

    CGFloat direction = atan2(_layout.pinion.y, _layout.pinion.x);
    _badgeAngle = direction - M_PI / kLobes;
    _pinionAngle = direction + M_PI;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGColorRef paper = CreateColor(kPaper, 1.0);
    root.backgroundColor = paper;
    CGColorRelease(paper);

    CGImageRef pageImage = [self createPageImage:size scale:scale];
    CALayer *page = [CALayer layer];
    page.frame = CGRectMake(0.0, 0.0, size.width, size.height);
    page.contents = (__bridge id)pageImage;
    page.contentsGravity = kCAGravityResize;
    CGImageRelease(pageImage);
    [root addSublayer:page];
    self.page = page;

    self.stitches = [self buildStitchesInLayer:root];
    self.pinion = [self addPart:^(CGContextRef c) {
        DrawPinion(c);
    }
                      extent:kPinionRim + 0.05 at:_layout.pinion ppu:pixelsPerUnit to:root];
    self.badgeSide = [self addPart:^(CGContextRef c) {
        DrawRosetteSide(c);
    }
                            extent:1.08
                                at:kBadgeDepth
                               ppu:pixelsPerUnit
                                to:root];
    self.badge = [self addPart:^(CGContextRef c) {
        DrawRosette(c);
    }
                      extent:1.08 at:CGPointZero ppu:pixelsPerUnit to:root];
    self.star = [self addPart:^(CGContextRef c) {
        DrawStar(c);
    }
                      extent:0.56 at:CGPointZero ppu:pixelsPerUnit to:root];
    self.sparkSide = [self addPart:^(CGContextRef c) {
        DrawSparkSide(c);
    }
                            extent:kSparkScale * 1.12
                                at:CGPointMake(_layout.spark.x + kSparkDepth.x, _layout.spark.y + kSparkDepth.y)
                               ppu:pixelsPerUnit
                                to:root];
    self.spark = [self addPart:^(CGContextRef c) {
        DrawSpark(c);
    }
                      extent:kSparkScale * 1.12 at:_layout.spark ppu:pixelsPerUnit to:root];
    [self buildConstructionInLayer:root];
    [CATransaction commit];

    [self advanceFrame];
}

- (CALayer *)addPart:(void (^)(CGContextRef))draw
              extent:(CGFloat)extent
                  at:(CGPoint)center
                 ppu:(CGFloat)pixelsPerUnit
                  to:(CALayer *)root {
    CGImageRef image = CreatePartImage(extent, pixelsPerUnit, draw);
    CALayer *part = [CALayer layer];
    part.bounds = CGRectMake(0.0, 0.0, extent * 2.0 * _unit, extent * 2.0 * _unit);
    part.position = [self viewPoint:center];
    part.contents = (__bridge id)image;
    part.contentsGravity = kCAGravityResize;
    CGImageRelease(image);
    [root addSublayer:part];
    return part;
}

- (CGImageRef)createPageImage:(NSSize)size scale:(CGFloat)scale {
    size_t width = (size_t)MAX(1.0, ceil(size.width * scale));
    size_t height = (size_t)MAX(1.0, ceil(size.height * scale));
    CGContextRef context = CreateContext(width, height);
    if (context == NULL) {
        return NULL;
    }
    CGContextScaleCTM(context, (CGFloat)width / size.width, (CGFloat)height / size.height);
    DrawParchment(context, size, scale);

    CGContextSaveGState(context);
    CGContextConcatCTM(context, [self machineToView]);
    DrawFrame(context, _layout);
    DrawPinionSide(context, _layout);
    DrawBelt(context, _layout);
    CGContextRestoreGState(context);

    // Labels and notes only where they can be read: the System Settings thumbnail shows the machine alone.
    if (size.width >= 400.0 && size.height >= 300.0) {
        [self drawLabelsInContext:context];
        [self drawNotesInContext:context size:size];
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

- (void)drawLabelsInContext:(CGContextRef)context {
    CGColorRef ink = CreateColor(kInk, 0.85);
    NSFont *name = ScriptFont(_unit * 0.2);
    NSFont *letter = ScriptFont(_unit * 0.16);
    CGPoint spark = _layout.spark;
    CGPoint pinion = _layout.pinion;
    DrawLine(context, @"Claude", name, ink, [self viewPoint:CGPointMake(spark.x, spark.y + 0.98)], 0.5, NO, -2.0);
    CGPoint yellowTech = _layout.portrait ? CGPointMake(1.02, -0.78) : CGPointMake(-1.2, _layout.ground + 0.52);
    DrawLine(context, @"Yellow Tech", name, ink, [self viewPoint:yellowTech], 0.0, NO, -1.5);
    DrawLine(context, @"a", letter, ink, [self viewPoint:Polar(spark, 0.98, -0.9)], 0.5, NO, 0.0);
    DrawLine(context, @"b", letter, ink, [self viewPoint:Polar(pinion, kPinionRim + 0.24, -0.9)], 0.5, NO, 0.0);
    DrawLine(context, @"c", letter, ink, [self viewPoint:Polar(CGPointZero, 1.14, 2.36)], 0.5, NO, 0.0);
    CGColorRelease(ink);
}

- (void)drawNotesInContext:(CGContextRef)context size:(NSSize)size {
    CGColorRef ink = CreateColor(kInk, 0.82);
    CGFloat w = size.width;
    CGFloat h = size.height;
    CGFloat base = MIN(w, h);
    NSFont *title = ScriptFont(base * 0.052);
    NSFont *note = ScriptFont(base * 0.02);
    NSFont *small = ScriptFont(base * 0.017);
    if (_layout.portrait) {
        DrawLine(context, kTitle, title, ink, CGPointMake(w * 0.5, h * 0.935), 0.5, NO, -1.0);
        DrawParagraph(context, kNoteMachine, note, ink, CGRectMake(w * 0.1, h * 0.82, w * 0.8, h * 0.08), YES, -1.0);
        DrawParagraph(context, kNoteGears, note, ink, CGRectMake(w * 0.06, h * 0.02, w * 0.56, h * 0.12), YES, 1.0);
        DrawClawdStudy(context, CGPointMake(w * 0.82, h * 0.1), base * 0.009, small);
    } else {
        DrawLine(context, kTitle, title, ink, CGPointMake(w * 0.05, h * 0.89), 0.0, NO, -1.2);
        DrawParagraph(context, kNoteMachine, note, ink, CGRectMake(w * 0.47, h * 0.8, w * 0.29, h * 0.15), YES, -1.0);
        DrawParagraph(context, kNoteGears, note, ink, CGRectMake(w * 0.81, h * 0.33, w * 0.16, h * 0.4), YES, 0.8);
        DrawStarStudy(context, CGPointMake(w * 0.89, h * 0.87), base * 0.055, small);
        DrawClawdStudy(context, CGPointMake(w * 0.89, h * 0.17), base * 0.0085, small);
    }
    CGColorRelease(ink);
}

- (CAShapeLayer *)buildStitchesInLayer:(CALayer *)root {
    CGFloat phi = 0.0;
    CGFloat beta = 0.0;
    BeltAngles(_layout.pinion, kPinionPulley, _layout.spark, kSparkPulley, &phi, &beta);
    CGAffineTransform transform = [self machineToView];
    CGPoint pinion = _layout.pinion;
    CGPoint spark = _layout.spark;
    // Round the belt clockwise, the way the spark turns: up one run, round the spark, back, round the pinion.
    CGMutablePathRef path = CGPathCreateMutable();
    CGPoint start = Polar(pinion, kPinionPulley, phi + beta);
    CGPathMoveToPoint(path, &transform, start.x, start.y);
    CGPoint top = Polar(spark, kSparkPulley, phi + beta);
    CGPathAddLineToPoint(path, &transform, top.x, top.y);
    CGPathAddArc(path, &transform, spark.x, spark.y, kSparkPulley, phi + beta, phi - beta, true);
    CGPoint bottom = Polar(pinion, kPinionPulley, phi - beta);
    CGPathAddLineToPoint(path, &transform, bottom.x, bottom.y);
    CGPathAddArc(path, &transform, pinion.x, pinion.y, kPinionPulley, phi - beta, phi + beta, true);
    CGPathCloseSubpath(path);

    // The belt runs kSparkPulley * kSparkTurn in a loop: six stitches pass any point in that time.
    _stitchPeriod = kSparkPulley * kSparkTurn * _unit / 6.0;
    CGColorRef ink = CreateColor(kInk, 0.75);
    CAShapeLayer *stitches = [CAShapeLayer layer];
    stitches.frame = root.bounds;
    stitches.path = path;
    stitches.fillColor = NULL;
    stitches.strokeColor = ink;
    stitches.lineWidth = MAX(0.8, _unit * 0.012);
    stitches.lineCap = kCALineCapRound;
    stitches.lineDashPattern = @[ @(_stitchPeriod * 0.3), @(_stitchPeriod * 0.7) ];
    stitches.contentsScale = [self backingScale];
    CGColorRelease(ink);
    CGPathRelease(path);
    [root addSublayer:stitches];
    return stitches;
}

- (void)buildConstructionInLayer:(CALayer *)root {
    CGAffineTransform transform = [self machineToView];
    CGPoint badge = CGPointZero;
    CGPoint pinion = _layout.pinion;
    CGPoint spark = _layout.spark;
    CGPoint toPinion = Direction(badge, pinion);
    CGPoint toSpark = Direction(pinion, spark);
    CGPoint across = CGPointMake(-toPinion.y, toPinion.x);

    _compassCenter[0] = badge;
    _compassRadius[0] = 1.16;
    _compassStart[0] = 115.0 * M_PI / 180.0;
    _compassCenter[1] = spark;
    _compassRadius[1] = 1.02;
    _compassStart[1] = 210.0 * M_PI / 180.0;

    CGMutablePathRef paths[kStrokeCount];
    for (NSInteger i = 0; i < kStrokeCount; i++) {
        paths[i] = CGPathCreateMutable();
    }
    for (NSInteger i = 0; i < 2; i++) {
        NSInteger index = i == 0 ? 0 : 3;
        CGPoint first = Polar(_compassCenter[i], _compassRadius[i], _compassStart[i]);
        CGPathMoveToPoint(paths[index], &transform, first.x, first.y);
        CGPathAddArc(paths[index], &transform, _compassCenter[i].x, _compassCenter[i].y, _compassRadius[i],
                     _compassStart[i], _compassStart[i] + 2.0 * M_PI + 0.35, false);
    }
    CGPoint from = Along(badge, toPinion, -1.32);
    CGPoint to = Along(pinion, toPinion, 1.08);
    CGPathMoveToPoint(paths[1], &transform, from.x, from.y);
    CGPathAddLineToPoint(paths[1], &transform, to.x, to.y);
    CGPoint ticks[3] = {badge, Along(badge, toPinion, kBadgePitch), pinion};
    for (NSInteger i = 0; i < 3; i++) {
        CGPoint a = Along(ticks[i], across, -0.09);
        CGPoint b = Along(ticks[i], across, 0.09);
        CGPathMoveToPoint(paths[2], &transform, a.x, a.y);
        CGPathAddLineToPoint(paths[2], &transform, b.x, b.y);
    }
    from = Along(pinion, toSpark, -0.95);
    to = Along(spark, toSpark, 1.15);
    CGPathMoveToPoint(paths[4], &transform, from.x, from.y);
    CGPathAddLineToPoint(paths[4], &transform, to.x, to.y);
    CGFloat back = atan2(-toPinion.y, -toPinion.x);
    CGFloat forward = atan2(toSpark.y, toSpark.x);
    CGFloat sweep = remainder(forward - back, 2.0 * M_PI);
    CGPoint arcStart = Polar(pinion, 0.42, back);
    CGPathMoveToPoint(paths[5], &transform, arcStart.x, arcStart.y);
    CGPathAddArc(paths[5], &transform, pinion.x, pinion.y, 0.42, back, back + sweep, sweep < 0.0);

    CGColorRef chalk = CreateColor(kSanguine, 0.8);
    NSMutableArray<CAShapeLayer *> *strokes = [NSMutableArray arrayWithCapacity:kStrokeCount];
    for (NSInteger i = 0; i < kStrokeCount; i++) {
        CAShapeLayer *stroke = [CAShapeLayer layer];
        stroke.frame = root.bounds;
        stroke.path = paths[i];
        stroke.fillColor = NULL;
        stroke.strokeColor = chalk;
        stroke.lineWidth = MAX(0.8, _unit * 0.011);
        stroke.lineCap = kCALineCapRound;
        stroke.strokeEnd = 0.0;
        stroke.hidden = YES;
        stroke.contentsScale = [self backingScale];
        [root addSublayer:stroke];
        [strokes addObject:stroke];
        CGPathRelease(paths[i]);
    }
    CGColorRelease(chalk);
    self.strokes = strokes;
    _strokeAlpha = 1.0;

    CGColorRef ink = CreateColor(kInk, 0.9);
    CAShapeLayer *compass = [CAShapeLayer layer];
    compass.frame = root.bounds;
    compass.fillColor = ink;
    compass.strokeColor = ink;
    compass.lineWidth = MAX(0.6, _unit * 0.006);
    compass.lineJoin = kCALineJoinRound;
    compass.hidden = YES;
    compass.contentsScale = [self backingScale];
    CGColorRelease(ink);
    [root addSublayer:compass];
    self.compass = compass;
    _compassAlpha = 0.9;
}

// The compass standing on the page: its needle at `center`, its lead at `tip`, the hinge above their middle.
- (CGPathRef)createCompassPathFrom:(CGPoint)center to:(CGPoint)tip radius:(CGFloat)radius {
    CGPoint needle = [self viewPoint:center];
    CGPoint lead = [self viewPoint:tip];
    CGPoint span = Direction(needle, lead);
    CGPoint side = CGPointMake(-span.y, span.x);
    CGPoint hinge = Along(CGPointMake((needle.x + lead.x) / 2.0, (needle.y + lead.y) / 2.0), side, radius * _unit * 0.4);
    CGMutablePathRef path = CGPathCreateMutable();
    CGPoint ends[2] = {needle, lead};
    for (NSInteger i = 0; i < 2; i++) {
        CGPoint direction = Direction(hinge, ends[i]);
        CGPoint normal = CGPointMake(-direction.y, direction.x);
        CGFloat top = _unit * 0.026;
        CGFloat bottom = _unit * (i == 0 ? 0.003 : 0.008);
        CGPoint corners[4] = {
            Along(hinge, normal, top), Along(ends[i], normal, bottom), Along(ends[i], normal, -bottom),
            Along(hinge, normal, -top),
        };
        CGPathAddLines(path, NULL, corners, 4);
        CGPathCloseSubpath(path);
    }
    CGFloat knob = _unit * 0.045;
    CGPathAddEllipseInRect(path, NULL, CGRectMake(hinge.x - knob, hinge.y - knob, knob * 2.0, knob * 2.0));
    CGFloat grip = _unit * 0.016;
    CGPoint gripEnd = Along(hinge, side, _unit * 0.2);
    CGPoint handle[4] = {
        Along(hinge, span, grip), Along(gripEnd, span, grip), Along(gripEnd, span, -grip), Along(hinge, span, -grip),
    };
    CGPathAddLines(path, NULL, handle, 4);
    CGPathCloseSubpath(path);
    return path;
}

- (void)advanceFrame {
    if (self.sceneReleased || self.page == nil) {
        return;
    }
    CFTimeInterval time = fmod(CACurrentMediaTime() - self.timeOrigin, kLoop);
    CGFloat cycle = time / kLoop;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CATransform3D spark = CATransform3DMakeRotation(-kSparkTurn * cycle, 0.0, 0.0, 1.0);
    CATransform3D badge = CATransform3DMakeRotation(_badgeAngle + kBadgeTurn * cycle, 0.0, 0.0, 1.0);
    self.spark.transform = spark;
    self.sparkSide.transform = spark;
    self.badge.transform = badge;
    self.badgeSide.transform = badge;
    self.pinion.transform = CATransform3DMakeRotation(_pinionAngle - kPinionTurn * cycle, 0.0, 0.0, 1.0);
    if (_stitchPeriod > 0.0) {
        CGFloat travel = kSparkPulley * kSparkTurn * _unit * cycle;
        self.stitches.lineDashPhase = _stitchPeriod - fmod(travel, _stitchPeriod);
    }

    CGFloat fade = 1.0 - Smooth((time - kFadeStart) / (kFadeEnd - kFadeStart));
    if (fabs(fade - _strokeAlpha) > 0.004) {
        _strokeAlpha = fade;
        CGColorRef chalk = CreateColor(kSanguine, 0.8 * fade);
        for (CAShapeLayer *stroke in self.strokes) {
            stroke.strokeColor = chalk;
        }
        CGColorRelease(chalk);
    }
    for (NSInteger i = 0; i < (NSInteger)self.strokes.count; i++) {
        CGFloat drawn = Smooth((time - kStrokeStart[i]) / (kStrokeEnd[i] - kStrokeStart[i]));
        CAShapeLayer *stroke = self.strokes[i];
        stroke.hidden = drawn <= 0.0 || fade <= 0.0;
        stroke.strokeEnd = drawn;
    }

    [self advanceCompass:time];
    [CATransaction commit];
}

- (void)advanceCompass:(CFTimeInterval)time {
    NSInteger active = -1;
    CGFloat presence = 0.0;
    for (NSInteger i = 0; i < 2; i++) {
        NSInteger index = i == 0 ? 0 : 3;
        CGFloat start = kStrokeStart[index];
        CGFloat end = kStrokeEnd[index];
        if (time > start - kCompassIn && time < end + kCompassOut) {
            active = i;
            presence = fmin(Smooth((time - start + kCompassIn) / kCompassIn), 1.0 - Smooth((time - end) / kCompassOut));
        }
    }
    if (active < 0 || presence <= 0.0) {
        self.compass.hidden = YES;
        return;
    }
    NSInteger index = active == 0 ? 0 : 3;
    CGFloat drawn = Smooth((time - kStrokeStart[index]) / (kStrokeEnd[index] - kStrokeStart[index]));
    CGFloat angle = _compassStart[active] + (2.0 * M_PI + 0.35) * drawn;
    CGPoint tip = Polar(_compassCenter[active], _compassRadius[active], angle);
    CGPathRef path = [self createCompassPathFrom:_compassCenter[active] to:tip radius:_compassRadius[active]];
    self.compass.path = path;
    CGPathRelease(path);
    if (fabs(presence * 0.9 - _compassAlpha) > 0.004) {
        _compassAlpha = presence * 0.9;
        CGColorRef ink = CreateColor(kInk, _compassAlpha);
        self.compass.fillColor = ink;
        self.compass.strokeColor = ink;
        CGColorRelease(ink);
    }
    self.compass.hidden = NO;
}

@end
