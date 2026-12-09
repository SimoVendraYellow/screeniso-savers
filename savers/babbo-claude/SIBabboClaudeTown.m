#import "SIBabboClaudeTown.h"

#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#import <math.h>

const CFTimeInterval kSIBabboClaudeFallTime = 1.2;
const CFTimeInterval kSIBabboClaudeDropLife = 1.9;
static const CFTimeInterval kHiddenFall = 0.35;  // seconds it keeps falling inside the chimney
static const CGFloat kMouthScale = 0.6;          // how small the present gets to fit the chimney

// Yellow Tech brand colours: the yellow and the night blue.
static const CGFloat kBrandYellow[3] = {255.0, 235.0, 95.0};
static const CGFloat kBrandNight[3] = {10.0, 22.0, 40.0};

static void SIBabboClaudeFill(CGContextRef context, const CGFloat *rgb, CGFloat alpha) {
    CGContextSetRGBFillColor(context, rgb[0] / 255.0, rgb[1] / 255.0, rgb[2] / 255.0, alpha);
}

static CGFloat SIBabboClaudeTownRandom(uint32_t *state) {
    *state = *state * 1664525u + 1013904223u;
    return (CGFloat)(*state >> 8) / (CGFloat)(1u << 24);
}

// The Yellow Tech pictogram: a four-pointed star with concave sides, centred on `centre`, `radius` to each tip.
static void SIBabboClaudeAddStar(CGContextRef context, CGPoint centre, CGFloat radius) {
    CGPoint tips[4] = {
        CGPointMake(centre.x, centre.y + radius), CGPointMake(centre.x + radius, centre.y),
        CGPointMake(centre.x, centre.y - radius), CGPointMake(centre.x - radius, centre.y),
    };
    CGContextMoveToPoint(context, tips[0].x, tips[0].y);
    for (NSInteger i = 0; i < 4; i++) {
        CGPoint next = tips[(i + 1) % 4];
        // The control point sits between the centre and the middle of the side, so the side bows inwards.
        CGPoint control = CGPointMake(centre.x + (tips[i].x + next.x - 2.0 * centre.x) * 0.18,
                                      centre.y + (tips[i].y + next.y - 2.0 * centre.y) * 0.18);
        CGContextAddQuadCurveToPoint(context, control.x, control.y, next.x, next.y);
    }
    CGContextClosePath(context);
}

static void SIBabboClaudeDrawWindows(CGContextRef context, CGRect body, NSInteger floors, uint32_t seed) {
    static const CGFloat lit[3] = {255.0, 212.0, 120.0};
    static const CGFloat dark[3] = {38.0, 52.0, 88.0};
    static const CGFloat glass[3] = {255.0, 228.0, 160.0};
    CGFloat floorHeight = CGRectGetHeight(body) * 0.84 / floors;
    NSInteger columns = MAX(2, (NSInteger)round(CGRectGetWidth(body) / (floorHeight * 1.15)));
    CGFloat columnWidth = CGRectGetWidth(body) * 0.88 / columns;
    CGFloat left = CGRectGetMinX(body) + CGRectGetWidth(body) * 0.06;
    for (NSInteger floor = 1; floor < floors; floor++) {
        for (NSInteger column = 0; column < columns; column++) {
            BOOL on = SIBabboClaudeTownRandom(&seed) < 0.7;
            SIBabboClaudeFill(context, on ? lit : dark, 1.0);
            CGContextFillRect(context, CGRectMake(left + column * columnWidth + columnWidth * 0.22,
                                                  CGRectGetMinY(body) + floor * floorHeight + floorHeight * 0.2,
                                                  columnWidth * 0.56, floorHeight * 0.55));
        }
    }
    // The entrance: a lit glass door in the middle of the ground floor.
    SIBabboClaudeFill(context, glass, 1.0);
    CGContextFillRect(context, CGRectMake(CGRectGetMidX(body) - columnWidth * 0.4, CGRectGetMinY(body),
                                          columnWidth * 0.8, floorHeight * 0.8));
}

static void SIBabboClaudeDrawBody(CGContextRef context, CGRect body, NSInteger floors, uint32_t seed) {
    static const CGFloat facade[3] = {30.0, 42.0, 78.0};
    static const CGFloat shade[3] = {20.0, 30.0, 58.0};
    SIBabboClaudeFill(context, facade, 1.0);
    CGContextFillRect(context, body);
    SIBabboClaudeFill(context, shade, 1.0);
    CGContextFillRect(context, CGRectMake(CGRectGetMaxX(body) - CGRectGetWidth(body) * 0.1, CGRectGetMinY(body),
                                          CGRectGetWidth(body) * 0.1, CGRectGetHeight(body)));
    SIBabboClaudeDrawWindows(context, body, floors, seed);
}

// A rounded cap of snow along `edge`, with a few drips hanging over the front.
static void SIBabboClaudeDrawSnowCap(CGContextRef context, CGRect edge, NSInteger drips) {
    CGContextSetRGBFillColor(context, 0.95, 0.97, 1.0, 1.0);
    CGPathRef cap = CGPathCreateWithRoundedRect(edge, CGRectGetHeight(edge) / 2.0, CGRectGetHeight(edge) / 2.0, NULL);
    CGContextAddPath(context, cap);
    CGContextFillPath(context);
    CGPathRelease(cap);
    CGFloat radius = CGRectGetHeight(edge) * 0.45;
    for (NSInteger i = 0; i < drips; i++) {
        CGFloat x = CGRectGetMinX(edge) + CGRectGetWidth(edge) * (0.15 + 0.7 * i / MAX(1, drips - 1));
        CGContextFillEllipseInRect(context, CGRectMake(x - radius, CGRectGetMinY(edge) - radius * 0.9, radius * 2.0,
                                                       radius * 2.0));
    }
}

static CGRect SIBabboClaudeDrawChimney(CGContextRef context, CGRect body, CGFloat cap) {
    static const CGFloat brick[3] = {150.0, 58.0, 44.0};
    static const CGFloat mortar[3] = {110.0, 40.0, 32.0};
    CGFloat width = CGRectGetWidth(body) * 0.17;
    CGRect chimney = CGRectMake(CGRectGetMinX(body) + CGRectGetWidth(body) * 0.72, CGRectGetMaxY(body), width,
                                CGRectGetHeight(body) * 0.11 + cap);
    SIBabboClaudeFill(context, brick, 1.0);
    CGContextFillRect(context, chimney);
    SIBabboClaudeFill(context, mortar, 1.0);
    CGFloat course = width * 0.28;
    for (CGFloat y = CGRectGetMinY(chimney) + course; y < CGRectGetMaxY(chimney); y += course) {
        CGContextFillRect(context, CGRectMake(CGRectGetMinX(chimney), y, width, MAX(1.0, course * 0.12)));
    }
    CGRect lip = CGRectMake(CGRectGetMinX(chimney) - width * 0.1, CGRectGetMaxY(chimney) - course * 0.6, width * 1.2,
                            course * 0.6);
    CGContextFillRect(context, lip);
    SIBabboClaudeDrawSnowCap(context,
                             CGRectMake(CGRectGetMinX(lip), CGRectGetMaxY(lip) - course * 0.15, CGRectGetWidth(lip),
                                        course * 0.45),
                             0);
    return chimney;
}

static void SIBabboClaudeDrawSignText(CGContextRef context, CGRect panel, CGFloat left) {
    CGFloat height = CGRectGetHeight(panel);
    NSFont *font = [NSFont systemFontOfSize:height * 0.36 weight:NSFontWeightBold];
    NSDictionary *attributes = @{NSFontAttributeName : font, NSForegroundColorAttributeName : [NSColor whiteColor]};
    NSAttributedString *name = [[NSAttributedString alloc] initWithString:@"Yellow Tech" attributes:attributes];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)name);
    CGFloat textWidth = (CGFloat)CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    CGFloat room = CGRectGetMaxX(panel) - left - height * 0.2;
    CGContextSetTextMatrix(context, CGAffineTransformIdentity);
    CGContextSetTextPosition(context, left + MAX(0.0, (room - textWidth) / 2.0),
                             CGRectGetMidY(panel) - font.capHeight / 2.0);
    CTLineDraw(line, context);
    CFRelease(line);
}

// The rooftop sign: a night-blue panel on two posts, the yellow star and "Yellow Tech" in white.
static void SIBabboClaudeDrawSign(CGContextRef context, CGRect body, CGFloat cap) {
    static const CGFloat steel[3] = {70.0, 80.0, 100.0};
    CGFloat width = CGRectGetWidth(body) * 0.6;
    CGFloat height = width * 0.3;
    CGFloat post = height * 0.4;
    CGRect panel = CGRectMake(CGRectGetMinX(body) + CGRectGetWidth(body) * 0.06, CGRectGetMaxY(body) + cap + post,
                              width, height);
    SIBabboClaudeFill(context, steel, 1.0);
    for (NSInteger i = 0; i < 2; i++) {
        CGFloat x = CGRectGetMinX(panel) + width * (0.2 + 0.6 * i);
        CGContextFillRect(context, CGRectMake(x - height * 0.04, CGRectGetMaxY(body), height * 0.08, cap + post));
    }
    CGPathRef plate = CGPathCreateWithRoundedRect(panel, height * 0.18, height * 0.18, NULL);
    CGColorRef glow = CGColorCreateSRGB(1.0, 0.92, 0.37, 0.45);
    CGContextSaveGState(context);
    CGContextSetShadowWithColor(context, CGSizeZero, height * 0.35, glow);
    SIBabboClaudeFill(context, kBrandNight, 1.0);
    CGContextAddPath(context, plate);
    CGContextFillPath(context);
    CGContextRestoreGState(context);
    CGColorRelease(glow);
    CGContextSetRGBStrokeColor(context, kBrandYellow[0] / 255.0, kBrandYellow[1] / 255.0, kBrandYellow[2] / 255.0, 1.0);
    CGContextSetLineWidth(context, MAX(1.0, height * 0.05));
    CGContextAddPath(context, plate);
    CGContextStrokePath(context);
    CGPathRelease(plate);

    CGFloat star = height * 0.34;
    CGPoint starCentre = CGPointMake(CGRectGetMinX(panel) + height * 0.55, CGRectGetMidY(panel));
    SIBabboClaudeFill(context, kBrandYellow, 1.0);
    SIBabboClaudeAddStar(context, starCentre, star);
    CGContextFillPath(context);
    SIBabboClaudeDrawSignText(context, panel, starCentre.x + star + height * 0.12);
}

CGImageRef SIBabboClaudeCreateBuilding(CGSize body, NSInteger floors, CGFloat scale, uint32_t seed, CGSize *imageSize,
                                       SIBabboClaudeRoof *roof) {
    *imageSize = CGSizeZero;
    *roof = (SIBabboClaudeRoof){CGPointZero, 0.0};
    if (body.width < 1.0 || body.height < 1.0 || scale <= 0.0 || floors < 2) {
        return NULL;
    }
    CGFloat overhang = body.width * 0.04;
    CGFloat cap = body.width * 0.05;
    CGFloat headroom = body.width * 0.6 * 0.3 * 1.4 + cap + body.width * 0.08;  // sign, posts, snow, glow
    CGSize size = CGSizeMake(ceil(body.width + overhang * 2.0), ceil(body.height + headroom));
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context =
        CGBitmapContextCreate(NULL, (size_t)ceil(size.width * scale), (size_t)ceil(size.height * scale), 8, 0, space,
                              (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    if (context == NULL) {
        return NULL;
    }
    CGContextScaleCTM(context, scale, scale);
    CGRect frame = CGRectMake(overhang, 0.0, body.width, body.height);
    SIBabboClaudeDrawBody(context, frame, floors, seed);
    SIBabboClaudeDrawSign(context, frame, cap);
    CGRect chimney = SIBabboClaudeDrawChimney(context, frame, cap);
    SIBabboClaudeDrawSnowCap(context, CGRectMake(0.0, body.height - cap * 0.3, size.width, cap), 5);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    *imageSize = size;
    *roof = (SIBabboClaudeRoof){CGPointMake(CGRectGetMidX(chimney), CGRectGetMaxY(chimney)), CGRectGetWidth(chimney)};
    return image;
}

CGImageRef SIBabboClaudeCreatePresent(size_t cellPixels, NSInteger variant) {
    static const char *const cells[kSIBabboClaudePresentCells] = {
        "..r.r..", "...r...", "ppprppp", "ppprppp", "rrrrrrr", "ppprppp", "ppprppp",
    };
    static const CGFloat paper[4][3] = {{204, 40, 48}, {40, 140, 80}, {60, 110, 200}, {150, 80, 200}};
    static const CGFloat ribbon[4][3] = {{250, 210, 80}, {246, 244, 238}, {250, 210, 80}, {246, 244, 238}};
    NSInteger index = ((variant % 4) + 4) % 4;
    size_t side = cellPixels * kSIBabboClaudePresentCells;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, side, side, 8, 0, space,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    if (context == NULL) {
        return NULL;
    }
    for (NSInteger row = 0; row < kSIBabboClaudePresentCells; row++) {
        for (NSInteger column = 0; column < kSIBabboClaudePresentCells; column++) {
            char cell = cells[row][column];
            if (cell == '.') {
                continue;
            }
            SIBabboClaudeFill(context, cell == 'p' ? paper[index] : ribbon[index], 1.0);
            CGContextFillRect(context, CGRectMake(column * cellPixels, (kSIBabboClaudePresentCells - 1 - row) * cellPixels,
                                                  cellPixels, cellPixels));
        }
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

SIBabboClaudeDrop SIBabboClaudeDropAt(CGPoint release, CGPoint mouth, CFTimeInterval tau, CGFloat spin) {
    SIBabboClaudeDrop drop = {release, 1.0, 0.0, 0.0, NO};
    if (tau < 0.0 || tau > kSIBabboClaudeDropLife) {
        return drop;
    }
    CGFloat fall = (CGFloat)MIN(tau / kSIBabboClaudeFallTime, 1.0);
    CGFloat eased = fall * fall;  // starts slow and speeds up, like something falling
    drop.position = CGPointMake(release.x + (mouth.x - release.x) * fall, release.y + (mouth.y - release.y) * eased);
    drop.scale = 1.0 - (1.0 - kMouthScale) * eased;
    drop.rotation = spin * fall * (1.0 - fall);  // tumbles, then straightens up to slide into the chimney
    if (tau > kSIBabboClaudeFallTime) {
        CGFloat inside = (CGFloat)MIN((tau - kSIBabboClaudeFallTime) / kHiddenFall, 1.0);
        drop.position.y = mouth.y - inside * fabs(release.y - mouth.y) * 0.5;
        drop.puff = (CGFloat)MAX(0.0, 1.0 - (tau - kSIBabboClaudeFallTime) /
                                                 (kSIBabboClaudeDropLife - kSIBabboClaudeFallTime));
    }
    drop.visible = tau <= kSIBabboClaudeFallTime + kHiddenFall;
    return drop;
}
