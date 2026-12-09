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

// One loop of the pen, in seconds: down on the paper, round the rosette, up and over to the star, round the star, up and
// back home. Then the washes go on, the drawing rests and fades, and the sheet is blank again when the loop restarts.
static const CGFloat kRosetteStart = 0.5;
static const CGFloat kRosetteEnd = 5.1;
static const CGFloat kToStarStart = 5.4;
static const CGFloat kToStarEnd = 6.0;
static const CGFloat kStarStart = 6.3;
static const CGFloat kStarEnd = 9.0;
static const CGFloat kHomeStart = 9.3;
static const CGFloat kHomeEnd = 10.3;
static const CGFloat kLiftTime = 0.25;
static const CGFloat kWashStart = 9.2;
static const CGFloat kWashEnd = 10.2;
static const CGFloat kFadeStart = 11.0;
static const CGFloat kFadeEnd = 12.0;

// The machine, in machine units: the logo has radius 1 and is drawn around the origin. Claude's gear is the motor: it
// turns once per loop and turns the two cam gears once per loop the other way. Each cam pushes a slider; a rod takes the
// slider to a crank at the shoulder. One crank turns the upper arm, the other a bell crank that sets the forearm's angle
// through a parallelogram (shoulder, elbow, a point on the forearm and a point on the bell crank). The arm's angles come
// from inverse kinematics on the pen's path, and the cam profiles are worked out backwards from them, so every joint
// stays closed and the pen draws the logo exactly.
static const CGPoint kShoulder = {2.4, 0.0};
static const CGFloat kUpperArm = 1.9;
static const CGFloat kForearm = 2.15;
static const CGFloat kParallel = 0.35;
static const CGFloat kCrank = 0.45;
static const CGFloat kCrankDegrees = 65.0;
static const CGPoint kMotor = {4.75, 0.0};
static const CGFloat kMeshDegrees = 37.5;
static const CGFloat kGearPitch = 0.55;
static const CGFloat kToothDepth = 0.07;
static const CGFloat kRoller = 0.055;
static const CGFloat kPushrod = 0.58;
static const CGFloat kMeanReach = 0.28;
static const CGFloat kSparkScale = 0.52;
enum { kTeeth = 24, kSamples = 720, kCurveSteps = 24 };

// Each gear has a thickness: its back face is drawn again behind it, towards the lower right of the screen.
static const CGPoint kGearDepth = {0.04, -0.05};

static const CGFloat kInk[3] = {64.0, 38.0, 20.0};
static const CGFloat kPaper[3] = {232.0, 216.0, 182.0};
static const CGFloat kSheet[3] = {246.0, 237.0, 214.0};
static const CGFloat kWood[3] = {216.0, 190.0, 146.0};
static const CGFloat kYellow[3] = {246.0, 204.0, 52.0};
static const CGFloat kClaude[3] = {217.0, 119.0, 87.0};

static NSString *const kTitle = @"Della macchina che disegna";
static NSString *const kNoteMachine =
    @"La rota di Claude move le due camme, e le camme per via d'aste e di bilichi guidano il braccio, che con la "
    @"penna scrive il segno di Yellow Tech.";
static NSString *const kNoteCams =
    @"Nota che nelle camme sta scritto il segno: a ogni giro della rota la penna lo rifà intero, e la carta si "
    @"rinnova.";

// A closed outline as a polyline with the distance along it at each point, so the pen can move at a steady pace.
typedef struct {
    CGPoint *points;
    CGFloat *lengths;
    NSInteger count;
} SIRinascimenclaudeTrace;

// Where every part of the machine is at one moment.
typedef struct {
    CGPoint pen;
    CGFloat lift;
    CGFloat rosette;
    CGFloat star;
    CGFloat alpha;
    CGFloat beta;
    CGPoint elbow;
    CGPoint crankPin[2];
    CGFloat reach[2];
} SIRinascimenclaudePose;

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

static CGFloat Radians(CGFloat degrees) {
    return degrees * M_PI / 180.0;
}

static CGPoint Polar(CGPoint center, CGFloat radius, CGFloat angle) {
    return CGPointMake(center.x + radius * cos(angle), center.y + radius * sin(angle));
}

static CGPoint Along(CGPoint from, CGPoint direction, CGFloat distance) {
    return CGPointMake(from.x + direction.x * distance, from.y + direction.y * distance);
}

static CGPoint Lerp(CGPoint a, CGPoint b, CGFloat t) {
    return CGPointMake(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);
}

static CGPoint Direction(CGPoint from, CGPoint to) {
    CGFloat length = hypot(to.x - from.x, to.y - from.y);
    return length > 0.0 ? CGPointMake((to.x - from.x) / length, (to.y - from.y) / length) : CGPointMake(1.0, 0.0);
}

// Cam gear 0 sits above and left of the motor, cam gear 1 below and left, both in mesh with it.
static CGPoint CamCenter(NSInteger cam) {
    CGFloat angle = M_PI + (cam == 0 ? -1.0 : 1.0) * Radians(kMeshDegrees);
    return Polar(kMotor, kGearPitch * 2.0, angle);
}

// The cam gears turn anticlockwise, Claude's gear clockwise, once per loop each.
static CGFloat CamTurn(CGFloat time) {
    return 2.0 * M_PI * time / kLoop;
}

static CGContextRef CreateContext(size_t width, size_t height) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    return context;
}

#pragma mark - Kinematics

static SIRinascimenclaudeTrace MakeTrace(SIRinascimenclaudeLogo logo) {
    SIRinascimenclaudeTrace trace;
    trace.count = SIRinascimenclaudeFlattenLogo(logo, kCurveSteps, NULL, 0);
    trace.points = calloc((size_t)MAX(trace.count, 1), sizeof(CGPoint));
    trace.lengths = calloc((size_t)MAX(trace.count, 1), sizeof(CGFloat));
    if (trace.points == NULL || trace.lengths == NULL) {
        trace.count = 0;
        return trace;
    }
    SIRinascimenclaudeFlattenLogo(logo, kCurveSteps, trace.points, trace.count);
    for (NSInteger i = 1; i < trace.count; i++) {
        CGPoint a = trace.points[i - 1];
        CGPoint b = trace.points[i];
        trace.lengths[i] = trace.lengths[i - 1] + hypot(b.x - a.x, b.y - a.y);
    }
    return trace;
}

static void FreeTrace(SIRinascimenclaudeTrace *trace) {
    free(trace->points);
    free(trace->lengths);
    trace->points = NULL;
    trace->lengths = NULL;
    trace->count = 0;
}

// The point `fraction` of the way along the outline.
static CGPoint TracePoint(const SIRinascimenclaudeTrace *trace, CGFloat fraction) {
    if (trace->count < 2) {
        return trace->count == 1 ? trace->points[0] : CGPointZero;
    }
    CGFloat target = trace->lengths[trace->count - 1] * fmin(fmax(fraction, 0.0), 1.0);
    NSInteger low = 0;
    NSInteger high = trace->count - 1;
    while (high - low > 1) {
        NSInteger middle = (low + high) / 2;
        if (trace->lengths[middle] <= target) {
            low = middle;
        } else {
            high = middle;
        }
    }
    CGFloat span = trace->lengths[high] - trace->lengths[low];
    CGFloat t = span > 0.0 ? (target - trace->lengths[low]) / span : 0.0;
    return Lerp(trace->points[low], trace->points[high], t);
}

// 1 while the pen is on the paper between `from` and `to`, easing down before and up after.
static CGFloat Contact(CGFloat time, CGFloat from, CGFloat to) {
    return Smooth((time - from + kLiftTime) / kLiftTime) * (1.0 - Smooth((time - to) / kLiftTime));
}

// The two-bar arm reaching `pen` with the elbow up: the shoulder angle, the forearm angle and the elbow.
static void SolveArm(CGPoint pen, CGFloat *alpha, CGFloat *beta, CGPoint *elbow) {
    CGFloat dx = pen.x - kShoulder.x;
    CGFloat dy = pen.y - kShoulder.y;
    CGFloat distance = MAX(hypot(dx, dy), 1e-6);
    CGFloat toPen = atan2(dy, dx);
    if (toPen < 0.0) {
        toPen += 2.0 * M_PI;
    }
    CGFloat cosine = (kUpperArm * kUpperArm + distance * distance - kForearm * kForearm) / (2.0 * kUpperArm * distance);
    *alpha = toPen - acos(fmin(fmax(cosine, -1.0), 1.0));
    *elbow = Polar(kShoulder, kUpperArm, *alpha);
    *beta = atan2(pen.y - elbow->y, pen.x - elbow->x);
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

// Short parallel strokes over `rect`, the way Leonardo shaded: the caller clips them to the shape.
static void Hatch(CGContextRef context, CGRect rect, CGFloat degrees, CGFloat spacing, CGFloat width, CGColorRef color,
                  uint32_t *seed) {
    CGPoint mid = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
    CGFloat reach = hypot(rect.size.width, rect.size.height) / 2.0;
    CGFloat dx = cos(Radians(degrees));
    CGFloat dy = sin(Radians(degrees));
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

static CGPathRef CreateCircle(CGPoint center, CGFloat radius) CF_RETURNS_RETAINED;
static CGPathRef CreateCircle(CGPoint center, CGFloat radius) {
    return CGPathCreateWithEllipseInRect(CGRectMake(center.x - radius, center.y - radius, radius * 2.0, radius * 2.0),
                                         NULL);
}

static void DrawPin(CGContextRef context, CGPoint at, CGFloat radius) {
    CGColorRef paper = CreateColor(kPaper, 1.0);
    CGColorRef ink = CreateColor(kInk, 0.9);
    CGPathRef ring = CreateCircle(at, radius);
    FillPath(context, ring, paper);
    StrokePath(context, ring, radius * 0.22, ink);
    CGPathRelease(ring);
    CGPathRef dot = CreateCircle(at, radius * 0.32);
    FillPath(context, dot, ink);
    CGPathRelease(dot);
    CGColorRelease(paper);
    CGColorRelease(ink);
}

// A wooden bar with rounded ends from a to b: shaded along one side, outlined in ink.
static void DrawBar(CGContextRef context, CGPoint a, CGPoint b, CGFloat width, uint32_t *seed) {
    CGPoint direction = Direction(a, b);
    CGPoint normal = CGPointMake(-direction.y, direction.x);
    CGFloat half = width / 2.0;
    CGFloat up = atan2(normal.y, normal.x);
    CGMutablePathRef bar = CGPathCreateMutable();
    CGPoint corner = Along(a, normal, half);
    CGPathMoveToPoint(bar, NULL, corner.x, corner.y);
    corner = Along(b, normal, half);
    CGPathAddLineToPoint(bar, NULL, corner.x, corner.y);
    CGPathAddArc(bar, NULL, b.x, b.y, half, up, up - M_PI, true);
    corner = Along(a, normal, -half);
    CGPathAddLineToPoint(bar, NULL, corner.x, corner.y);
    CGPathAddArc(bar, NULL, a.x, a.y, half, up - M_PI, up - 2.0 * M_PI, true);
    CGPathCloseSubpath(bar);

    CGColorRef wood = CreateColor(kWood, 1.0);
    CGColorRef shade = CreateColor(kInk, 0.45);
    CGColorRef ink = CreateColor(kInk, 0.9);
    FillPath(context, bar, wood);
    CGMutablePathRef lower = CGPathCreateMutable();
    CGPoint side[4] = {Along(a, direction, -half), Along(b, direction, half),
                       Along(Along(b, direction, half), normal, -half * 1.1),
                       Along(Along(a, direction, -half), normal, -half * 1.1)};
    CGPathAddLines(lower, NULL, side, 4);
    CGPathCloseSubpath(lower);
    CGContextSaveGState(context);
    CGContextAddPath(context, bar);
    CGContextClip(context);
    CGContextAddPath(context, lower);
    CGContextClip(context);
    Hatch(context, CGPathGetBoundingBox(lower), atan2(direction.y, direction.x) * 180.0 / M_PI + 60.0, width * 0.16,
          width * 0.06, shade, seed);
    CGContextRestoreGState(context);
    CGPathRelease(lower);
    SketchPath(context, bar, width * 0.12, ink, width * 0.06, -width * 0.05);
    CGPathRelease(bar);
    CGColorRelease(wood);
    CGColorRelease(shade);
    CGColorRelease(ink);
}

// The plate that ties two arms of one part together at its hub, so they read as a single rigid piece.
static void DrawWeb(CGContextRef context, CGFloat from, CGFloat to, CGFloat size, uint32_t *seed) {
    CGColorRef wood = CreateColor(kWood, 1.0);
    CGColorRef shade = CreateColor(kInk, 0.35);
    CGColorRef ink = CreateColor(kInk, 0.9);
    CGMutablePathRef web = CGPathCreateMutable();
    CGPathMoveToPoint(web, NULL, 0.0, 0.0);
    CGPoint a = Polar(CGPointZero, size, from);
    CGPathAddLineToPoint(web, NULL, a.x, a.y);
    CGPathAddArc(web, NULL, 0.0, 0.0, size, from, to, remainder(to - from, 2.0 * M_PI) < 0.0);
    CGPathCloseSubpath(web);
    FillPath(context, web, wood);
    CGContextSaveGState(context);
    CGContextAddPath(context, web);
    CGContextClip(context);
    Hatch(context, CGPathGetBoundingBox(web), -40.0, size * 0.12, size * 0.03, shade, seed);
    CGContextRestoreGState(context);
    SketchPath(context, web, size * 0.05, ink, size * 0.025, -size * 0.02);
    CGPathRelease(web);
    CGColorRelease(wood);
    CGColorRelease(shade);
    CGColorRelease(ink);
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

// One line of text at `point`: `align` 0 puts its start there, 0.5 its middle.
static void DrawLine(CGContextRef context, NSString *text, NSFont *font, CGColorRef color, CGPoint point, CGFloat align,
                     CGFloat degrees) {
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)Styled(text, font, color, 0.0));
    CGFloat width = (CGFloat)CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, point.x, point.y);
    CGContextRotateCTM(context, Radians(degrees));
    CGContextSetTextMatrix(context, CGAffineTransformIdentity);
    CGContextSetTextPosition(context, -width * align, 0.0);
    CTLineDraw(line, context);
    CGContextRestoreGState(context);
    CFRelease(line);
}

// A paragraph in `box`, mirrored so it reads right to left, the way Leonardo wrote his notes.
static void DrawMirroredNote(CGContextRef context, NSString *text, NSFont *font, CGColorRef color, CGRect box,
                             CGFloat degrees) {
    NSAttributedString *styled = Styled(text, font, color, ceil(font.pointSize * 1.3));
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)styled);
    CGPathRef path = CGPathCreateWithRect(CGRectMake(0.0, 0.0, box.size.width, box.size.height), NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, CGRectGetMidX(box), CGRectGetMidY(box));
    CGContextRotateCTM(context, Radians(degrees));
    CGContextScaleCTM(context, -1.0, 1.0);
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

// A part drawn once into an image covering `bounds`, in machine units around the part's own pivot, y up.
static CGImageRef CreatePartImage(CGRect bounds, CGFloat pixelsPerUnit, void (^draw)(CGContextRef context))
    CF_RETURNS_RETAINED;
static CGImageRef CreatePartImage(CGRect bounds, CGFloat pixelsPerUnit, void (^draw)(CGContextRef context)) {
    size_t width = (size_t)MAX(4.0, ceil(bounds.size.width * pixelsPerUnit));
    size_t height = (size_t)MAX(4.0, ceil(bounds.size.height * pixelsPerUnit));
    CGContextRef context = CreateContext(width, height);
    if (context == NULL) {
        return NULL;
    }
    CGContextScaleCTM(context, (CGFloat)width / bounds.size.width, (CGFloat)height / bounds.size.height);
    CGContextTranslateCTM(context, -bounds.origin.x, -bounds.origin.y);
    draw(context);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

static CGRect BoundsOf(const CGPoint *points, NSInteger count, CGFloat margin) {
    CGFloat minX = points[0].x;
    CGFloat maxX = points[0].x;
    CGFloat minY = points[0].y;
    CGFloat maxY = points[0].y;
    for (NSInteger i = 1; i < count; i++) {
        minX = MIN(minX, points[i].x);
        maxX = MAX(maxX, points[i].x);
        minY = MIN(minY, points[i].y);
        maxY = MAX(maxY, points[i].y);
    }
    return CGRectMake(minX - margin, minY - margin, maxX - minX + margin * 2.0, maxY - minY + margin * 2.0);
}

// A spur gear: `phase` is the angle of its first tooth. A tooth is narrower than a gap, so the teeth of two gears in mesh
// pass without touching.
static CGPathRef CreateGearPath(CGFloat phase) CF_RETURNS_RETAINED;
static CGPathRef CreateGearPath(CGFloat phase) {
    CGFloat step = 2.0 * M_PI / kTeeth;
    CGFloat root = kGearPitch - kToothDepth;
    CGFloat tip = kGearPitch + kToothDepth;
    CGMutablePathRef path = CGPathCreateMutable();
    for (NSInteger i = 0; i < kTeeth; i++) {
        CGFloat a = phase + i * step;
        CGPoint corners[4] = {Polar(CGPointZero, root, a - 0.25 * step), Polar(CGPointZero, tip, a - 0.14 * step),
                              Polar(CGPointZero, tip, a + 0.14 * step), Polar(CGPointZero, root, a + 0.25 * step)};
        if (i == 0) {
            CGPathMoveToPoint(path, NULL, corners[0].x, corners[0].y);
        } else {
            CGPathAddLineToPoint(path, NULL, corners[0].x, corners[0].y);
        }
        for (NSInteger k = 1; k < 4; k++) {
            CGPathAddLineToPoint(path, NULL, corners[k].x, corners[k].y);
        }
        CGPathAddArc(path, NULL, 0.0, 0.0, root, a + 0.25 * step, a + 0.75 * step, false);
    }
    CGPathCloseSubpath(path);
    return path;
}

// The gear's toothed rim, shaded, around an empty face of radius `inner`.
static void DrawGearRim(CGContextRef context, CGFloat phase, CGFloat inner, const CGFloat rgb[3], uint32_t seed) {
    CGColorRef wood = CreateColor(rgb, 1.0);
    CGColorRef paper = CreateColor(kPaper, 1.0);
    CGColorRef shade = CreateColor(kInk, 0.5);
    CGColorRef ink = CreateColor(kInk, 0.9);
    CGPathRef gear = CreateGearPath(phase);
    CGPathRef face = CreateCircle(CGPointZero, inner);
    FillPath(context, gear, wood);
    CGContextSaveGState(context);
    CGContextAddPath(context, gear);
    CGContextAddPath(context, face);
    CGContextEOClip(context);
    Hatch(context, CGRectMake(-0.65, -0.65, 1.3, 1.3), -40.0, 0.024, 0.006, shade, &seed);
    CGContextRestoreGState(context);
    FillPath(context, face, paper);
    StrokePath(context, face, 0.01, ink);
    SketchPath(context, gear, 0.014, ink, 0.006, -0.005);
    CGPathRelease(face);
    CGPathRelease(gear);
    CGColorRelease(wood);
    CGColorRelease(paper);
    CGColorRelease(shade);
    CGColorRelease(ink);
}

// The motor: a gear whose spokes are Claude's spark.
static void DrawClaudeGear(CGContextRef context, CGFloat phase) {
    static const CGFloat kWarmWood[3] = {226.0, 172.0, 138.0};
    DrawGearRim(context, phase, kGearPitch - 0.13, kWarmWood, 7u);
    // A solid face, so the spark reads as an emblem on the wheel rather than as spokes.
    CGColorRef face = CGColorCreateSRGB(236.0 / 255.0, 206.0 / 255.0, 180.0 / 255.0, 1.0);
    CGColorRef faceShade = CreateColor(kInk, 0.22);
    CGPathRef disc = CreateCircle(CGPointZero, kGearPitch - 0.13);
    FillPath(context, disc, face);
    uint32_t faceSeed = 13u;
    CGContextSaveGState(context);
    CGContextAddPath(context, disc);
    CGContextClip(context);
    Hatch(context, CGRectMake(-0.45, -0.45, 0.9, 0.9), 50.0, 0.03, 0.005, faceShade, &faceSeed);
    CGContextRestoreGState(context);
    CGPathRelease(disc);
    CGColorRelease(face);
    CGColorRelease(faceShade);
    CGColorRef claude = CreateColor(kClaude, 0.96);
    CGColorRef shade = CGColorCreateSRGB(150.0 / 255.0, 70.0 / 255.0, 44.0 / 255.0, 0.32);
    CGColorRef ink = CreateColor(kInk, 0.9);
    CGMutablePathRef spark = SIRinascimenclaudeCreateLogoPath(SIRinascimenclaudeLogoSpark,
                                                               CGAffineTransformMakeScale(kSparkScale, kSparkScale));
    FillPath(context, spark, claude);
    uint32_t seed = 31u;
    CGContextSaveGState(context);
    CGContextAddPath(context, spark);
    CGContextClip(context);
    Hatch(context, CGRectMake(-0.5, -0.5, 1.0, 1.0), -40.0, 0.02, 0.005, shade, &seed);
    CGContextRestoreGState(context);
    SketchPath(context, spark, 0.01, ink, 0.005, -0.004);
    CGPathRelease(spark);
    DrawPin(context, CGPointZero, 0.05);
    CGColorRelease(claude);
    CGColorRelease(shade);
    CGColorRelease(ink);
}

// A cam gear: four spokes under the cam, the cam itself (the logo, written as a shape) and the axle.
static void DrawCamGear(CGContextRef context, CGFloat phase, const CGPoint *cam, NSInteger count) {
    DrawGearRim(context, phase, kGearPitch - 0.13, kWood, 11u);
    CGColorRef camFill = CGColorCreateSRGB(200.0 / 255.0, 172.0 / 255.0, 124.0 / 255.0, 1.0);
    CGColorRef shade = CreateColor(kInk, 0.5);
    CGColorRef ink = CreateColor(kInk, 0.9);
    uint32_t seed = 47u;
    for (NSInteger i = 0; i < 4; i++) {
        CGFloat angle = phase + M_PI_4 + i * M_PI_2;
        DrawBar(context, CGPointZero, Polar(CGPointZero, kGearPitch - 0.15, angle), 0.07, &seed);
    }
    CGMutablePathRef profile = CGPathCreateMutable();
    CGPathAddLines(profile, NULL, cam, (size_t)count);
    CGPathCloseSubpath(profile);
    FillPath(context, profile, camFill);
    CGContextSaveGState(context);
    CGContextAddPath(context, profile);
    CGContextClip(context);
    Hatch(context, CGPathGetBoundingBox(profile), -40.0, 0.028, 0.006, shade, &seed);
    CGContextRestoreGState(context);
    SketchPath(context, profile, 0.012, ink, 0.005, -0.004);
    CGPathRelease(profile);
    DrawPin(context, CGPointZero, 0.05);
    CGColorRelease(camFill);
    CGColorRelease(shade);
    CGColorRelease(ink);
}

// The back face of a gear: its silhouette, darker.
static void DrawGearSide(CGContextRef context, CGFloat phase) {
    CGColorRef wood = CGColorCreateSRGB(170.0 / 255.0, 140.0 / 255.0, 96.0 / 255.0, 1.0);
    CGColorRef shade = CreateColor(kInk, 0.55);
    CGColorRef ink = CreateColor(kInk, 0.85);
    CGPathRef gear = CreateGearPath(phase);
    FillPath(context, gear, wood);
    uint32_t seed = 53u;
    CGContextSaveGState(context);
    CGContextAddPath(context, gear);
    CGContextClip(context);
    Hatch(context, CGRectMake(-0.65, -0.65, 1.3, 1.3), 50.0, 0.018, 0.006, shade, &seed);
    CGContextRestoreGState(context);
    StrokePath(context, gear, 0.012, ink);
    CGPathRelease(gear);
    CGColorRelease(wood);
    CGColorRelease(shade);
    CGColorRelease(ink);
}

// The pen holder at the tip of the forearm, seen from above: a ring and the quill's ink.
static void DrawPen(CGContextRef context) {
    CGColorRef wood = CreateColor(kWood, 1.0);
    CGColorRef ink = CreateColor(kInk, 0.92);
    CGPathRef ring = CreateCircle(CGPointZero, 0.085);
    FillPath(context, ring, wood);
    SketchPath(context, ring, 0.014, ink, 0.006, -0.005);
    CGPathRelease(ring);
    CGPathRef quill = CreateCircle(CGPointZero, 0.035);
    FillPath(context, quill, ink);
    CGPathRelease(quill);
    CGColorRelease(wood);
    CGColorRelease(ink);
}

// The finished logo's washes: dark ink over the rosette, yellow over the star.
static void DrawRosetteWash(CGContextRef context) {
    CGColorRef wash = CreateColor(kInk, 0.72);
    CGColorRef shade = CreateColor(kInk, 0.5);
    CGMutablePathRef rosette = SIRinascimenclaudeCreateLogoPath(SIRinascimenclaudeLogoRosette, CGAffineTransformIdentity);
    FillPath(context, rosette, wash);
    uint32_t seed = 59u;
    CGContextSaveGState(context);
    CGContextAddPath(context, rosette);
    CGContextClip(context);
    Hatch(context, CGRectMake(-1.05, -1.05, 2.1, 2.1), -40.0, 0.03, 0.008, shade, &seed);
    CGContextRestoreGState(context);
    CGPathRelease(rosette);
    CGColorRelease(wash);
    CGColorRelease(shade);
}

static void DrawStarWash(CGContextRef context) {
    CGColorRef yellow = CreateColor(kYellow, 0.97);
    CGColorRef ochre = CGColorCreateSRGB(186.0 / 255.0, 124.0 / 255.0, 24.0 / 255.0, 0.42);
    CGMutablePathRef star = SIRinascimenclaudeCreateLogoPath(SIRinascimenclaudeLogoStar, CGAffineTransformIdentity);
    FillPath(context, star, yellow);
    uint32_t seed = 61u;
    CGMutablePathRef shadow = CGPathCreateMutable();
    CGPathMoveToPoint(shadow, NULL, -0.6, -0.6);
    CGPathAddLineToPoint(shadow, NULL, 0.6, 0.6);
    CGPathAddLineToPoint(shadow, NULL, 0.6, -0.6);
    CGPathCloseSubpath(shadow);
    CGContextSaveGState(context);
    CGContextAddPath(context, star);
    CGContextClip(context);
    CGContextAddPath(context, shadow);
    CGContextClip(context);
    Hatch(context, CGRectMake(-0.55, -0.55, 1.1, 1.1), -40.0, 0.026, 0.007, ochre, &seed);
    CGContextRestoreGState(context);
    CGPathRelease(shadow);
    CGPathRelease(star);
    CGColorRelease(yellow);
    CGColorRelease(ochre);
}

#pragma mark - Page

// Hatching just outside `rect`, on its lower right: the shadow it casts on the table.
static void DrawCastShadow(CGContextRef context, CGRect rect, uint32_t *seed) {
    CGColorRef shadow = CreateColor(kInk, 0.3);
    CGRect cast = CGRectOffset(rect, 0.07, -0.08);
    CGMutablePathRef region = CGPathCreateMutable();
    CGPathAddRect(region, NULL, cast);
    CGPathAddRect(region, NULL, rect);
    CGContextSaveGState(context);
    CGContextAddPath(context, region);
    CGContextEOClip(context);
    Hatch(context, CGRectInset(cast, -0.1, -0.1), -40.0, 0.025, 0.006, shadow, seed);
    CGContextRestoreGState(context);
    CGPathRelease(region);
    CGColorRelease(shadow);
}

static void DrawSketchRect(CGContextRef context, CGRect rect, CGFloat width, CGColorRef color, uint32_t *seed) {
    CGPoint corners[4] = {CGPointMake(CGRectGetMinX(rect), CGRectGetMinY(rect)),
                          CGPointMake(CGRectGetMaxX(rect), CGRectGetMinY(rect)),
                          CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(rect)),
                          CGPointMake(CGRectGetMinX(rect), CGRectGetMaxY(rect))};
    CGMutablePathRef edges = CGPathCreateMutable();
    for (NSInteger i = 0; i < 4; i++) {
        AddSketchLine(edges, corners[i], corners[(i + 1) % 4], 0.05, seed);
    }
    StrokePath(context, edges, width, color);
    CGPathRelease(edges);
}

// The sheet the machine draws on, pinned at its corners.
static void DrawSheet(CGContextRef context) {
    CGColorRef sheet = CreateColor(kSheet, 1.0);
    CGColorRef ink = CreateColor(kInk, 0.7);
    CGRect rect = CGRectMake(-1.4, -1.4, 2.8, 2.8);
    uint32_t seed = 67u;
    DrawCastShadow(context, rect, &seed);
    CGPathRef paper = CGPathCreateWithRect(rect, NULL);
    FillPath(context, paper, sheet);
    CGPathRelease(paper);
    DrawSketchRect(context, rect, 0.01, ink, &seed);
    for (NSInteger i = 0; i < 4; i++) {
        CGFloat x = (i % 2 == 0) ? -1.26 : 1.26;
        CGFloat y = (i < 2) ? -1.26 : 1.26;
        DrawPin(context, CGPointMake(x, y), 0.045);
    }
    CGColorRelease(sheet);
    CGColorRelease(ink);
}

// The board the mechanism stands on, the shoulder's post and the guides the sliders run in.
static void DrawBoard(CGContextRef context) {
    CGColorRef wood = CGColorCreateSRGB(224.0 / 255.0, 202.0 / 255.0, 160.0 / 255.0, 0.85);
    CGColorRef grain = CreateColor(kInk, 0.22);
    CGColorRef ink = CreateColor(kInk, 0.75);
    CGColorRef block = CreateColor(kWood, 1.0);
    CGRect board = CGRectMake(1.95, -1.45, 3.6, 2.9);
    uint32_t seed = 71u;
    DrawCastShadow(context, board, &seed);
    CGPathRef plank = CGPathCreateWithRect(board, NULL);
    FillPath(context, plank, wood);
    CGPathRelease(plank);
    CGMutablePathRef lines = CGPathCreateMutable();
    for (NSInteger i = 0; i < 9; i++) {
        CGFloat y = board.origin.y + board.size.height * (i + 0.5) / 9.0 + Uniform(&seed, -0.05, 0.05);
        CGFloat from = board.origin.x + Uniform(&seed, 0.05, 0.6);
        CGFloat to = CGRectGetMaxX(board) - Uniform(&seed, 0.05, 0.6);
        AddSketchLine(lines, CGPointMake(from, y), CGPointMake(to, y + Uniform(&seed, -0.04, 0.04)), 0.0, &seed);
    }
    StrokePath(context, lines, 0.006, grain);
    CGPathRelease(lines);
    DrawSketchRect(context, board, 0.012, ink, &seed);

    for (NSInteger cam = 0; cam < 2; cam++) {
        CGPoint center = CamCenter(cam);
        CGFloat x = center.x - kGearPitch - kToothDepth - 0.12;
        for (NSInteger side = -1; side <= 1; side += 2) {
            CGPathRef guide = CGPathCreateWithRect(CGRectMake(x - 0.07, center.y + side * 0.075 - 0.04, 0.14, 0.08), NULL);
            FillPath(context, guide, block);
            StrokePath(context, guide, 0.01, ink);
            CGPathRelease(guide);
        }
    }
    CGPathRef post = CreateCircle(kShoulder, 0.16);
    FillPath(context, post, block);
    StrokePath(context, post, 0.012, ink);
    CGPathRelease(post);
    CGColorRelease(wood);
    CGColorRelease(grain);
    CGColorRelease(ink);
    CGColorRelease(block);
}

@interface SIRinascimenclaudeView ()
@property(nonatomic, strong, nullable) NSTimer *frameTimer;
@property(nonatomic, strong, nullable) id<NSObject> willStopObserver;
@property(nonatomic, strong, nullable) CALayer *page;
@property(nonatomic, strong, nullable) CALayer *rosetteWash;
@property(nonatomic, strong, nullable) CALayer *starWash;
@property(nonatomic, strong, nullable) CAShapeLayer *rosetteInk;
@property(nonatomic, strong, nullable) CAShapeLayer *starInk;
@property(nonatomic, copy) NSArray<CALayer *> *gearSides;
@property(nonatomic, copy) NSArray<CALayer *> *gears;
@property(nonatomic, copy) NSArray<CALayer *> *sliders;
@property(nonatomic, copy) NSArray<CALayer *> *rods;
@property(nonatomic, strong, nullable) CALayer *bellCrank;
@property(nonatomic, strong, nullable) CALayer *upperArm;
@property(nonatomic, strong, nullable) CALayer *parallelRod;
@property(nonatomic, strong, nullable) CALayer *forearm;
@property(nonatomic, strong, nullable) CALayer *pen;
@property(nonatomic, strong, nullable) CAShapeLayer *pinRings;
@property(nonatomic, strong, nullable) CAShapeLayer *pinDots;
@property(nonatomic) CFTimeInterval timeOrigin;
@property(nonatomic) BOOL sceneReleased;
- (CGImageRef)createPageImage:(NSSize)size scale:(CGFloat)scale CF_RETURNS_RETAINED;
@end

@implementation SIRinascimenclaudeView {
    SIRinascimenclaudeTrace _rosette;
    SIRinascimenclaudeTrace _star;
    CGFloat _betaMean;
    CGFloat _crankOffset[2];
    CGFloat _rod[2];
    CGPoint _cam[2][kSamples];
    CGAffineTransform _toView;
    CGFloat _unit;
    CGFloat _turn;
    CGFloat _inkAlpha;
}

- (instancetype)initWithFrame:(NSRect)frame isPreview:(BOOL)isPreview {
    self = [super initWithFrame:frame isPreview:isPreview];
    if (self == nil) {
        return nil;
    }
    self.wantsLayer = YES;
    self.animationTimeInterval = kFrameInterval;

    _gearSides = @[];
    _gears = @[];
    _sliders = @[];
    _rods = @[];
    _timeOrigin = CACurrentMediaTime();
    _toView = CGAffineTransformIdentity;
    _rosette = MakeTrace(SIRinascimenclaudeLogoRosette);
    _star = MakeTrace(SIRinascimenclaudeLogoStar);
    [self cutCams];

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
    FreeTrace(&_rosette);
    FreeTrace(&_star);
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

#pragma mark - Machine

- (SIRinascimenclaudePose)poseAt:(CGFloat)time {
    SIRinascimenclaudePose pose;
    memset(&pose, 0, sizeof(pose));
    CGPoint rosetteHome = _rosette.count > 0 ? _rosette.points[0] : CGPointZero;
    CGPoint starHome = _star.count > 0 ? _star.points[0] : CGPointZero;
    pose.rosette = Smooth((time - kRosetteStart) / (kRosetteEnd - kRosetteStart));
    pose.star = Smooth((time - kStarStart) / (kStarEnd - kStarStart));
    if (time < kRosetteEnd) {
        pose.pen = TracePoint(&_rosette, pose.rosette);
    } else if (time < kStarStart) {
        pose.pen = Lerp(rosetteHome, starHome, Smooth((time - kToStarStart) / (kToStarEnd - kToStarStart)));
    } else if (time < kHomeStart) {
        pose.pen = TracePoint(&_star, pose.star);
    } else {
        pose.pen = Lerp(starHome, rosetteHome, Smooth((time - kHomeStart) / (kHomeEnd - kHomeStart)));
    }
    pose.lift = 1.0 - fmax(Contact(time, kRosetteStart, kRosetteEnd), Contact(time, kStarStart, kStarEnd));

    CGFloat beta = 0.0;
    SolveArm(pose.pen, &pose.alpha, &beta, &pose.elbow);
    pose.beta = _betaMean + remainder(beta - _betaMean, 2.0 * M_PI);
    CGFloat angles[2] = {pose.alpha + _crankOffset[0], pose.beta + _crankOffset[1]};
    for (NSInteger k = 0; k < 2; k++) {
        pose.crankPin[k] = Polar(kShoulder, kCrank, angles[k]);
        CGPoint center = CamCenter(k);
        CGFloat rise = center.y - pose.crankPin[k].y;
        CGFloat run = sqrt(fmax(_rod[k] * _rod[k] - rise * rise, 0.0));
        pose.reach[k] = center.x - kPushrod - pose.crankPin[k].x - run;
    }
    return pose;
}

// Works out the rods and cuts the cams. One pass over the loop finds the arm's average angles, which set the cranks;
// a second finds where the crank pins sit on average, so each rod leaves its slider at kMeanReach on average; a third
// records where each roller has to be, which is the cam's profile.
- (void)cutCams {
    _betaMean = 0.0;
    CGFloat alphaSum = 0.0;
    CGFloat betaSin = 0.0;
    CGFloat betaCos = 0.0;
    for (NSInteger i = 0; i < kSamples; i++) {
        SIRinascimenclaudePose pose = [self poseAt:kLoop * i / kSamples];
        alphaSum += pose.alpha;
        betaSin += sin(pose.beta);
        betaCos += cos(pose.beta);
    }
    _betaMean = atan2(betaSin, betaCos);
    _crankOffset[0] = Radians(kCrankDegrees) - alphaSum / kSamples;
    _crankOffset[1] = -Radians(kCrankDegrees) - _betaMean;

    CGPoint pinSum[2] = {CGPointZero, CGPointZero};
    for (NSInteger i = 0; i < kSamples; i++) {
        SIRinascimenclaudePose pose = [self poseAt:kLoop * i / kSamples];
        for (NSInteger k = 0; k < 2; k++) {
            pinSum[k].x += pose.crankPin[k].x;
            pinSum[k].y += pose.crankPin[k].y;
        }
    }
    for (NSInteger k = 0; k < 2; k++) {
        CGPoint center = CamCenter(k);
        _rod[k] = hypot(center.x - kMeanReach - kPushrod - pinSum[k].x / kSamples, center.y - pinSum[k].y / kSamples);
    }
    // The roller meets its cam on the cam's left; in the cam's own turning frame its centre goes round once a loop.
    // The cam's edge is the inner envelope of every position of the roller: along each direction, the nearest point
    // where that direction enters one of the roller's circles. The roller then rests on the edge at every moment and
    // never cuts into it, even where its path turns tighter than its radius.
    CGPoint *centres = calloc(2 * kSamples, sizeof(CGPoint));
    if (centres == NULL) {
        return;
    }
    for (NSInteger i = 0; i < kSamples; i++) {
        CGFloat time = kLoop * i / kSamples;
        SIRinascimenclaudePose pose = [self poseAt:time];
        for (NSInteger k = 0; k < 2; k++) {
            centres[k * kSamples + i] = Polar(CGPointZero, pose.reach[k], M_PI - CamTurn(time));
        }
    }
    for (NSInteger k = 0; k < 2; k++) {
        const CGPoint *path = centres + k * kSamples;
        for (NSInteger i = 0; i < kSamples; i++) {
            CGFloat angle = M_PI - CamTurn(kLoop * i / kSamples);
            CGPoint ray = CGPointMake(cos(angle), sin(angle));
            CGFloat nearest = hypot(path[i].x, path[i].y) - kRoller;
            for (NSInteger j = 0; j < kSamples; j++) {
                CGFloat along = path[j].x * ray.x + path[j].y * ray.y;
                CGFloat reach = along * along - (path[j].x * path[j].x + path[j].y * path[j].y) + kRoller * kRoller;
                if (along > 0.0 && reach >= 0.0) {
                    nearest = MIN(nearest, along - sqrt(reach));
                }
            }
            _cam[k][i] = Polar(CGPointZero, MAX(nearest, 0.05), angle);
        }
    }
    free(centres);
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
    return CGPointApplyAffineTransform(machine, _toView);
}

- (void)releaseScene {
    self.sceneReleased = YES;
    NSMutableArray<CALayer *> *all = [NSMutableArray array];
    [all addObjectsFromArray:self.gearSides];
    [all addObjectsFromArray:self.gears];
    [all addObjectsFromArray:self.sliders];
    [all addObjectsFromArray:self.rods];
    for (CALayer *layer in @[ self.page ?: [NSNull null], self.rosetteWash ?: [NSNull null],
                              self.starWash ?: [NSNull null], self.rosetteInk ?: [NSNull null],
                              self.starInk ?: [NSNull null], self.bellCrank ?: [NSNull null],
                              self.upperArm ?: [NSNull null], self.parallelRod ?: [NSNull null],
                              self.forearm ?: [NSNull null], self.pen ?: [NSNull null],
                              self.pinRings ?: [NSNull null], self.pinDots ?: [NSNull null] ]) {
        if ([layer isKindOfClass:[CALayer class]]) {
            [all addObject:layer];
        }
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (CALayer *layer in all) {
        [layer removeFromSuperlayer];
    }
    [CATransaction commit];
    self.page = nil;
    self.rosetteWash = nil;
    self.starWash = nil;
    self.rosetteInk = nil;
    self.starInk = nil;
    self.gearSides = @[];
    self.gears = @[];
    self.sliders = @[];
    self.rods = @[];
    self.bellCrank = nil;
    self.upperArm = nil;
    self.parallelRod = nil;
    self.forearm = nil;
    self.pen = nil;
    self.pinRings = nil;
    self.pinDots = nil;
}

- (void)buildScene {
    [self releaseScene];
    self.sceneReleased = NO;
    CALayer *root = self.layer;
    NSSize size = self.bounds.size;
    if (root == nil || size.width < 1.0 || size.height < 1.0) {
        return;
    }

    // On a tall screen the whole machine is turned a quarter: the sheet on top, the motor at the bottom. The logo has
    // fourfold symmetry, so it still comes out upright.
    BOOL portrait = size.height > size.width * 1.1;
    _turn = portrait ? -M_PI_2 : 0.0;
    CGRect machine = CGRectMake(-1.5, -1.6, 7.1, 3.65);
    CGFloat wide = portrait ? machine.size.height : machine.size.width;
    CGFloat tall = portrait ? machine.size.width : machine.size.height;
    CGFloat fitX = portrait ? 0.9 : 0.92;
    CGFloat fitY = portrait ? 0.76 : 0.74;
    _unit = MIN(size.width * fitX / wide, size.height * fitY / tall);
    CGPoint focus = portrait ? CGPointMake(size.width * 0.5, size.height * 0.5)
                             : CGPointMake(size.width * 0.5, size.height * 0.42);
    CGAffineTransform rotate = CGAffineTransformMakeRotation(_turn);
    CGPoint middle = CGPointApplyAffineTransform(CGPointMake(CGRectGetMidX(machine), CGRectGetMidY(machine)), rotate);
    _toView = CGAffineTransformConcat(rotate, CGAffineTransformMakeScale(_unit, _unit));
    _toView = CGAffineTransformConcat(_toView, CGAffineTransformMakeTranslation(focus.x - middle.x * _unit,
                                                                                focus.y - middle.y * _unit));

    // Bitmaps at the screen's resolution, capped so a 5K display does not cost a 60 MB page.
    CGFloat scale = MIN([self backingScale], 2.0);
    CGFloat area = size.width * size.height * scale * scale;
    if (area > 9.5e6) {
        scale *= sqrt(9.5e6 / area);
    }
    CGFloat ppu = _unit * scale;

    // Teeth in mesh: Claude's gear has a tooth pointing at each cam gear (they are five teeth apart), and each cam gear
    // has a gap pointing back.
    CGFloat step = 2.0 * M_PI / kTeeth;
    CGPoint firstCam = CamCenter(0);
    CGFloat motorPhase = fmod(atan2(firstCam.y - kMotor.y, firstCam.x - kMotor.x), step);
    CGFloat phases[3] = {motorPhase, 0.0, 0.0};
    for (NSInteger k = 0; k < 2; k++) {
        CGPoint center = CamCenter(k);
        phases[k + 1] = fmod(atan2(kMotor.y - center.y, kMotor.x - center.x) + step / 2.0, step);
    }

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

    CGRect logoBounds = CGRectMake(-1.06, -1.06, 2.12, 2.12);
    self.rosetteWash = [self addPart:^(CGContextRef c) {
        DrawRosetteWash(c);
    }
                              bounds:logoBounds
                                 ppu:ppu
                                  to:root];
    self.starWash = [self addPart:^(CGContextRef c) {
        DrawStarWash(c);
    }
                           bounds:logoBounds
                              ppu:ppu
                               to:root];
    self.rosetteInk = [self addInk:&_rosette to:root];
    self.starInk = [self addInk:&_star to:root];

    CGRect gearBounds = CGRectMake(-0.65, -0.65, 1.3, 1.3);
    CGPoint centers[3] = {kMotor, CamCenter(0), CamCenter(1)};
    NSMutableArray<CALayer *> *sides = [NSMutableArray arrayWithCapacity:3];
    NSMutableArray<CALayer *> *gears = [NSMutableArray arrayWithCapacity:3];
    for (NSInteger g = 0; g < 3; g++) {
        CGFloat phase = phases[g];
        CALayer *side = [self addPart:^(CGContextRef c) {
            DrawGearSide(c, phase);
        }
                               bounds:gearBounds
                                  ppu:ppu
                                   to:root];
        CGPoint at = [self viewPoint:centers[g]];
        side.position = CGPointMake(at.x + kGearDepth.x * _unit, at.y + kGearDepth.y * _unit);
        [sides addObject:side];
    }
    for (NSInteger g = 0; g < 3; g++) {
        CGFloat phase = phases[g];
        const CGPoint *cam = g == 0 ? NULL : _cam[g - 1];
        CALayer *gear = [self addPart:^(CGContextRef c) {
            if (cam == NULL) {
                DrawClaudeGear(c, phase);
            } else {
                DrawCamGear(c, phase, cam, kSamples);
            }
        }
                               bounds:gearBounds
                                  ppu:ppu
                                   to:root];
        gear.position = [self viewPoint:centers[g]];
        [gears addObject:gear];
    }
    self.gearSides = sides;
    self.gears = gears;

    [self buildLinkageInLayer:root ppu:ppu];
    [CATransaction commit];

    [self advanceFrame];
}

- (void)buildLinkageInLayer:(CALayer *)root ppu:(CGFloat)ppu {
    NSMutableArray<CALayer *> *sliders = [NSMutableArray arrayWithCapacity:2];
    NSMutableArray<CALayer *> *rods = [NSMutableArray arrayWithCapacity:2];
    CGPoint slide[2] = {CGPointMake(-kPushrod, 0.0), CGPointZero};
    for (NSInteger k = 0; k < 2; k++) {
        [sliders addObject:[self addPart:^(CGContextRef c) {
                     uint32_t seed = 73u;
                     DrawBar(c, CGPointMake(-kPushrod, 0.0), CGPointZero, 0.06, &seed);
                     DrawPin(c, CGPointZero, kRoller);
                 }
                                  bounds:BoundsOf(slide, 2, 0.09)
                                     ppu:ppu
                                      to:root]];
        CGFloat half = _rod[k] / 2.0;
        CGPoint ends[2] = {CGPointMake(-half, 0.0), CGPointMake(half, 0.0)};
        [rods addObject:[self addPart:^(CGContextRef c) {
                  uint32_t seed = 79u;
                  DrawBar(c, CGPointMake(-half, 0.0), CGPointMake(half, 0.0), 0.07, &seed);
              }
                               bounds:BoundsOf(ends, 2, 0.08)
                                  ppu:ppu
                                   to:root]];
    }
    self.sliders = sliders;
    self.rods = rods;

    CGFloat bellArm = _crankOffset[1];
    CGPoint bellPoints[3] = {CGPointZero, CGPointMake(kParallel, 0.0), Polar(CGPointZero, kCrank, bellArm)};
    self.bellCrank = [self addPart:^(CGContextRef c) {
        uint32_t seed = 83u;
        DrawWeb(c, 0.0, bellArm, 0.2, &seed);
        DrawBar(c, CGPointZero, CGPointMake(kParallel, 0.0), 0.09, &seed);
        DrawBar(c, CGPointZero, Polar(CGPointZero, kCrank, bellArm), 0.09, &seed);
    }
                            bounds:BoundsOf(bellPoints, 3, 0.1)
                               ppu:ppu
                                to:root];

    CGPoint rodPoints[2] = {CGPointZero, CGPointMake(kUpperArm, 0.0)};
    self.parallelRod = [self addPart:^(CGContextRef c) {
        uint32_t seed = 97u;
        DrawBar(c, CGPointZero, CGPointMake(kUpperArm, 0.0), 0.06, &seed);
    }
                              bounds:BoundsOf(rodPoints, 2, 0.06)
                                 ppu:ppu
                                  to:root];

    CGFloat crankArm = _crankOffset[0];
    CGPoint armPoints[3] = {CGPointZero, CGPointMake(kUpperArm, 0.0), Polar(CGPointZero, kCrank, crankArm)};
    self.upperArm = [self addPart:^(CGContextRef c) {
        uint32_t seed = 89u;
        DrawWeb(c, 0.0, crankArm, 0.24, &seed);
        DrawBar(c, CGPointZero, Polar(CGPointZero, kCrank, crankArm), 0.09, &seed);
        DrawBar(c, CGPointZero, CGPointMake(kUpperArm, 0.0), 0.12, &seed);
    }
                           bounds:BoundsOf(armPoints, 3, 0.1)
                              ppu:ppu
                               to:root];


    CGPoint forearmPoints[2] = {CGPointZero, CGPointMake(kForearm, 0.0)};
    self.forearm = [self addPart:^(CGContextRef c) {
        uint32_t seed = 101u;
        DrawBar(c, CGPointZero, CGPointMake(kForearm, 0.0), 0.1, &seed);
    }
                          bounds:BoundsOf(forearmPoints, 2, 0.08)
                             ppu:ppu
                              to:root];

    // Every joint's pin, drawn above all the bars it joins.
    CGColorRef paper = CreateColor(kPaper, 1.0);
    CGColorRef ink = CreateColor(kInk, 0.9);
    CAShapeLayer *rings = [CAShapeLayer layer];
    rings.frame = root.bounds;
    rings.fillColor = paper;
    rings.strokeColor = ink;
    rings.lineWidth = MAX(0.8, _unit * 0.009);
    rings.contentsScale = [self backingScale];
    [root addSublayer:rings];
    self.pinRings = rings;
    CAShapeLayer *dots = [CAShapeLayer layer];
    dots.frame = root.bounds;
    dots.fillColor = ink;
    dots.strokeColor = NULL;
    dots.contentsScale = [self backingScale];
    [root addSublayer:dots];
    self.pinDots = dots;
    CGColorRelease(paper);
    CGColorRelease(ink);

    self.pen = [self addPart:^(CGContextRef c) {
        DrawPen(c);
    }
                      bounds:CGRectMake(-0.11, -0.11, 0.22, 0.22)
                         ppu:ppu
                          to:root];
}

// A layer showing a part drawn around its pivot: the anchor sits on the pivot, so moving and turning the layer moves
// and turns the part about it.
- (CALayer *)addPart:(void (^)(CGContextRef))draw bounds:(CGRect)bounds ppu:(CGFloat)ppu to:(CALayer *)root {
    CGImageRef image = CreatePartImage(bounds, ppu, draw);
    CALayer *part = [CALayer layer];
    part.bounds = CGRectMake(0.0, 0.0, bounds.size.width * _unit, bounds.size.height * _unit);
    part.anchorPoint = CGPointMake(-bounds.origin.x / bounds.size.width, -bounds.origin.y / bounds.size.height);
    part.position = [self viewPoint:CGPointZero];
    part.contents = (__bridge id)image;
    part.contentsGravity = kCAGravityResize;
    CGImageRelease(image);
    [root addSublayer:part];
    return part;
}

- (CAShapeLayer *)addInk:(const SIRinascimenclaudeTrace *)trace to:(CALayer *)root {
    CGMutablePathRef path = CGPathCreateMutable();
    if (trace->count > 0) {
        CGPathAddLines(path, &_toView, trace->points, (size_t)trace->count);
    }
    CGColorRef ink = CreateColor(kInk, 0.92);
    CAShapeLayer *layer = [CAShapeLayer layer];
    layer.frame = root.bounds;
    layer.path = path;
    layer.fillColor = NULL;
    layer.strokeColor = ink;
    layer.lineWidth = MAX(1.0, _unit * 0.02);
    layer.lineCap = kCALineCapRound;
    layer.lineJoin = kCALineJoinRound;
    layer.strokeEnd = 0.0;
    layer.hidden = YES;
    layer.contentsScale = [self backingScale];
    CGColorRelease(ink);
    CGPathRelease(path);
    [root addSublayer:layer];
    _inkAlpha = 1.0;
    return layer;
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
    CGContextConcatCTM(context, _toView);
    DrawBoard(context);
    DrawSheet(context);
    CGContextRestoreGState(context);

    // Labels and notes only where they can be read: the System Settings thumbnail shows the machine alone.
    if (size.width >= 400.0 && size.height >= 300.0) {
        [self drawLabelsInContext:context];
        [self drawNotesInContext:context size:size portrait:(_turn != 0.0)];
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

- (void)drawLabelsInContext:(CGContextRef)context {
    CGColorRef ink = CreateColor(kInk, 0.85);
    NSFont *name = ScriptFont(_unit * 0.2);
    NSFont *small = ScriptFont(_unit * 0.15);
    // Placed from the screen's point of view, so they stay clear of the parts on a tall screen too.
    CGPoint claude = [self viewPoint:kMotor];
    DrawLine(context, @"Claude", name, ink, CGPointMake(claude.x + _unit * 0.3, claude.y - _unit * 1.0), 0.5, -2.0);
    CGPoint sheet = [self viewPoint:CGPointZero];
    DrawLine(context, @"Yellow Tech", small, ink, CGPointMake(sheet.x, sheet.y - _unit * 1.25), 0.5, -1.0);
    CGColorRelease(ink);
}

- (void)drawNotesInContext:(CGContextRef)context size:(NSSize)size portrait:(BOOL)portrait {
    CGColorRef ink = CreateColor(kInk, 0.82);
    CGFloat w = size.width;
    CGFloat h = size.height;
    CGFloat base = MIN(w, h);
    NSFont *title = ScriptFont(base * 0.052);
    NSFont *note = ScriptFont(base * 0.02);
    if (portrait) {
        DrawLine(context, kTitle, title, ink, CGPointMake(w * 0.5, h * 0.94), 0.5, -1.0);
        DrawMirroredNote(context, kNoteMachine, note, ink, CGRectMake(w * 0.08, h * 0.015, w * 0.84, h * 0.07), 1.0);
    } else {
        DrawLine(context, kTitle, title, ink, CGPointMake(w * 0.05, h * 0.89), 0.0, -1.2);
        DrawMirroredNote(context, kNoteMachine, note, ink, CGRectMake(w * 0.55, h * 0.82, w * 0.4, h * 0.14), -1.0);
        DrawMirroredNote(context, kNoteCams, note, ink, CGRectMake(w * 0.05, h * 0.73, w * 0.3, h * 0.11), 0.8);
    }
    CGColorRelease(ink);
}

- (void)advanceFrame {
    if (self.sceneReleased || self.page == nil) {
        return;
    }
    CGFloat time = (CGFloat)fmod(CACurrentMediaTime() - self.timeOrigin, kLoop);
    SIRinascimenclaudePose pose = [self poseAt:time];

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGFloat turn = CamTurn(time);
    CATransform3D motor = CATransform3DMakeRotation(-turn + _turn, 0.0, 0.0, 1.0);
    CATransform3D cams = CATransform3DMakeRotation(turn + _turn, 0.0, 0.0, 1.0);
    for (NSInteger g = 0; g < (NSInteger)self.gears.count; g++) {
        self.gears[g].transform = g == 0 ? motor : cams;
        self.gearSides[g].transform = g == 0 ? motor : cams;
    }

    CATransform3D level = CATransform3DMakeRotation(_turn, 0.0, 0.0, 1.0);
    for (NSInteger k = 0; k < (NSInteger)self.sliders.count; k++) {
        CGPoint center = CamCenter(k);
        CGPoint roller = CGPointMake(center.x - pose.reach[k], center.y);
        CGPoint pin = CGPointMake(roller.x - kPushrod, roller.y);
        CGPoint crank = pose.crankPin[k];
        self.sliders[k].position = [self viewPoint:roller];
        self.sliders[k].transform = level;
        self.rods[k].position = [self viewPoint:Lerp(pin, crank, 0.5)];
        self.rods[k].transform = CATransform3DMakeRotation(atan2(crank.y - pin.y, crank.x - pin.x) + _turn, 0.0, 0.0, 1.0);
    }

    CGPoint bellEnd = Polar(kShoulder, kParallel, pose.beta);
    CGPoint forearmEnd = Polar(pose.elbow, kParallel, pose.beta);
    self.bellCrank.position = [self viewPoint:kShoulder];
    self.bellCrank.transform = CATransform3DMakeRotation(pose.beta + _turn, 0.0, 0.0, 1.0);
    self.upperArm.position = [self viewPoint:kShoulder];
    self.upperArm.transform = CATransform3DMakeRotation(pose.alpha + _turn, 0.0, 0.0, 1.0);
    self.parallelRod.position = [self viewPoint:bellEnd];
    self.parallelRod.transform = CATransform3DMakeRotation(pose.alpha + _turn, 0.0, 0.0, 1.0);
    self.forearm.position = [self viewPoint:pose.elbow];
    self.forearm.transform = CATransform3DMakeRotation(pose.beta + _turn, 0.0, 0.0, 1.0);
    self.pen.position = [self viewPoint:pose.pen];
    CGFloat raise = 1.0 + 0.22 * pose.lift;
    self.pen.transform = CATransform3DMakeScale(raise, raise, 1.0);

    CGPoint joints[8] = {kShoulder, pose.elbow, bellEnd, forearmEnd, pose.crankPin[0], pose.crankPin[1],
                         CGPointMake(CamCenter(0).x - pose.reach[0] - kPushrod, CamCenter(0).y),
                         CGPointMake(CamCenter(1).x - pose.reach[1] - kPushrod, CamCenter(1).y)};
    CGFloat radii[8] = {0.07, 0.055, 0.04, 0.04, 0.045, 0.045, 0.04, 0.04};
    CGMutablePathRef rings = CGPathCreateMutable();
    CGMutablePathRef dots = CGPathCreateMutable();
    for (NSInteger i = 0; i < 8; i++) {
        CGPoint at = [self viewPoint:joints[i]];
        CGFloat r = radii[i] * _unit;
        CGPathAddEllipseInRect(rings, NULL, CGRectMake(at.x - r, at.y - r, r * 2.0, r * 2.0));
        CGFloat d = r * 0.32;
        CGPathAddEllipseInRect(dots, NULL, CGRectMake(at.x - d, at.y - d, d * 2.0, d * 2.0));
    }
    self.pinRings.path = rings;
    self.pinDots.path = dots;
    CGPathRelease(rings);
    CGPathRelease(dots);

    CGFloat fade = 1.0 - Smooth((time - kFadeStart) / (kFadeEnd - kFadeStart));
    if (fabs(fade - _inkAlpha) > 0.004) {
        _inkAlpha = fade;
        CGColorRef ink = CreateColor(kInk, 0.92 * fade);
        self.rosetteInk.strokeColor = ink;
        self.starInk.strokeColor = ink;
        CGColorRelease(ink);
    }
    self.rosetteInk.strokeEnd = pose.rosette;
    self.starInk.strokeEnd = pose.star;
    self.rosetteInk.hidden = pose.rosette <= 0.0 || fade <= 0.0;
    self.starInk.hidden = pose.star <= 0.0 || fade <= 0.0;
    float wash = (float)(Smooth((time - kWashStart) / (kWashEnd - kWashStart)) * fade);
    self.rosetteWash.opacity = wash;
    self.starWash.opacity = wash;
    self.rosetteWash.hidden = wash <= 0.0f;
    self.starWash.hidden = wash <= 0.0f;
    [CATransaction commit];
}

@end
