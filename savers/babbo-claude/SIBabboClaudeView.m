#import "SIBabboClaudeView.h"
#import "SIBabboClaudeDelivery.h"
#import "SIBabboClaudeGreeting.h"
#import "SIBabboClaudeLogos.h"

#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <string.h>

// Frames come from our own timer: on macOS 26 legacyScreenSaver calls animateOneFrame at an unreliable pace.
static const NSTimeInterval kFrameInterval = 1.0 / 30.0;

// legacyScreenSaver often skips stopAnimation and keeps the view alive after the saver ends: this notification is the
// reliable signal to stop and drop the layers.
static NSString *const kWillStopNotification = @"com.apple.screensaver.willstop";

// Santa Clawd on his sleigh, with the sack of presents behind him. One character per square cell, rows top down.
enum { kSleighColumns = 34, kSleighRows = 21 };
static const char *const kSleighCells[kSleighRows] = {
    "............................ww....",
    "........................rrrrww....",
    ".....................rrrrrr.......",
    "...pppp.qqq.......rrrrrrrr........",
    "...pyyp.qyq.....rrrrrrrrrr........",
    "...pppp.qqq...wwwwwwwwwwwwww......",
    "...ssssssss....oooooooooooo.......",
    "...tttttttt....oooooooooooo.......",
    "...ssssssss....ooeooooooeoo.......",
    "..ssssssssss...ooeooooooeoo.......",
    "..ssssssssss.ooooowwwwwwooooo..gg.",
    "..ssssssssss.oooowwwwwwwwoooo.g.g.",
    "..ssssssssss...ooowwwwwwooo...grg.",
    "grrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrg",
    "grrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrg",
    "ggggggggggggggggggggggggggggggggg.",
    ".grrrrrrrrrrrrrrrrrrrrrrrrrrrrrg..",
    "..ggggggggggggggggggggggggggggg...",
    ".....g..........g..........g.....g",
    ".....g..........g..........g.....g",
    "gggggggggggggggggggggggggggggggggg",
};
// Where Clawd holds the reins, and the middle of the sack, in cells from the top left of the sleigh.
static const CGFloat kHandsColumn = 28.5;
static const CGFloat kHandsRow = 10.5;
static const CGFloat kSackColumn = 7.0;
static const CGFloat kSackRow = 9.0;

// A reindeer facing right, two gallop frames. 'c' is the blanket, painted in the colour of the model it carries.
enum { kReindeerColumns = 20, kReindeerRows = 14, kGallopFrames = 2 };
static const char *const kReindeerCells[kGallopFrames][kReindeerRows] = {
    {
        "..............a...a.",
        "..............aa.aa.",
        "...............aaa..",
        "...............bbbb.",
        "...............bebbn",
        "...............bbbb.",
        "..............bgg...",
        ".l.bcccccccccbbgg...",
        "..lbcccccccccbbb....",
        "..bbbbbbbbbbbbbb....",
        "...bbllllllllbb.....",
        "...b.b......b.b.....",
        "...b.b......b.b.....",
        "...d.d......d.d.....",
    },
    {
        "..............a...a.",
        "..............aa.aa.",
        "...............aaa..",
        "...............bbbb.",
        "...............bebbn",
        "...............bbbb.",
        "..............bgg...",
        ".l.bcccccccccbbgg...",
        "..lbcccccccccbbb....",
        "..bbbbbbbbbbbbbb....",
        "...bbllllllllbb.....",
        "..b...b....b...b....",
        ".b.....b..b.....b...",
        "d.......dd.......d..",
    },
};
// Where the reins tie to the collar, in cells from the top left of the reindeer.
static const CGFloat kCollarColumn = 15.5;
static const CGFloat kCollarRow = 7.0;

// The team, in the order of SIBabboClaudeBrand: lead reindeer first, and the lead one gets the red nose. Each one
// wears its model's badge on the flank, kBadgeCells wide, centred on the blanket.
enum { kReindeerCount = SIBabboClaudeBrandCount };
static const CGFloat kBadgeCells = 9.0;
static const CGFloat kBadgeColumn = 8.5;
static const CGFloat kBadgeRow = 7.0;
static const CGFloat kReindeerRGB[kReindeerCount][3] = {
    {16.0, 163.0, 127.0},
    {66.0, 133.0, 244.0},
    {120.0, 120.0, 128.0},
    {97.0, 92.0, 237.0},
    {77.0, 107.0, 254.0},
};

// Convoy layout, in reindeer cells: sleigh, a gap, then the reindeer one after the other. The sleigh is drawn with
// bigger cells than the reindeer, so Santa Clawd is the star of the picture.
static const CGFloat kSleighScale = 1.7;
static const CGFloat kSleighGap = 3.0;
static const CGFloat kReindeerGap = 4.0;
static const CGFloat kSleighSpan = kSleighColumns * kSleighScale + kSleighGap;
static const CGFloat kConvoyColumns =
    kSleighSpan + kReindeerCount * kReindeerColumns + (kReindeerCount - 1) * kReindeerGap;

// One crossing of the screen; the phase puts the convoy in the middle at the poster time of saver.json.
static const CFTimeInterval kCrossing = 18.0;
static const CFTimeInterval kPosterTime = 4.0;
static const CGFloat kGallopRate = 7.0;  // frame changes per second
static const CFTimeInterval kSparkleSpacing = 0.1;

enum { kSparkleCount = 10, kSnowDepths = 2, kStarCount = 160, kTwinkleCount = 28, kTreeCount = 9 };
static const CGFloat kSnowSpeed[kSnowDepths] = {0.035, 0.075};  // view heights per second
static const NSInteger kSnowFlakes[kSnowDepths] = {110, 45};
static const CGFloat kSnowRadius[kSnowDepths] = {1.3, 2.6};
static const CGFloat kSnowAlpha[kSnowDepths] = {0.55, 0.9};
// The screen the star and snow numbers above were tuned on.
static const CGFloat kReferenceWidth = 1512.0;
static const CGFloat kReferenceHeight = 982.0;
static const CGFloat kReferenceShortSide = 982.0;

static CGColorRef CreateColor(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) {
    return CGColorCreateSRGB(red / 255.0, green / 255.0, blue / 255.0, alpha);
}

// Deterministic so the sky looks the same on every Mac.
static CGFloat SIBabboClaudeRandom(uint32_t *state) {
    *state = *state * 1664525u + 1013904223u;
    return (CGFloat)(*state >> 8) / (CGFloat)(1u << 24);
}

static CGContextRef SIBabboClaudeCreateContext(size_t width, size_t height) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    return context;
}

// The colour of one sprite cell, or NO for an empty cell.
static BOOL SIBabboClaudeCellRGB(char cell, const CGFloat *blanket, BOOL redNose, CGFloat rgb[3]) {
    static const struct {
        char cell;
        CGFloat rgb[3];
    } palette[] = {
        {'b', {140.0, 92.0, 56.0}},  {'l', {232.0, 214.0, 186.0}}, {'a', {214.0, 184.0, 132.0}},
        {'d', {60.0, 40.0, 28.0}},   {'e', {30.0, 20.0, 16.0}},    {'n', {45.0, 30.0, 25.0}},
        {'g', {232.0, 184.0, 72.0}}, {'o', {217.0, 119.0, 87.0}},  {'w', {246.0, 244.0, 238.0}},
        {'r', {204.0, 40.0, 48.0}},  {'s', {150.0, 110.0, 70.0}},  {'t', {100.0, 70.0, 40.0}},
        {'p', {46.0, 140.0, 80.0}},  {'q', {60.0, 110.0, 200.0}},  {'y', {250.0, 210.0, 80.0}},
    };
    if (cell == 'c' && blanket != NULL) {
        memcpy(rgb, blanket, sizeof(CGFloat) * 3);
        return YES;
    }
    if (cell == 'n' && redNose) {
        rgb[0] = 235.0;
        rgb[1] = 45.0;
        rgb[2] = 40.0;
        return YES;
    }
    for (size_t i = 0; i < sizeof(palette) / sizeof(palette[0]); i++) {
        if (palette[i].cell == cell) {
            memcpy(rgb, palette[i].rgb, sizeof(CGFloat) * 3);
            return YES;
        }
    }
    return NO;
}

// A pixel-art sprite at `cell` pixels per cell: whole pixels, so neighbouring cells never show a seam.
static CGImageRef SIBabboClaudeCreateSprite(const char *const *rows, NSInteger rowCount, NSInteger columns, size_t cell,
                                            const CGFloat *blanket, BOOL redNose) {
    CGContextRef context = SIBabboClaudeCreateContext((size_t)columns * cell, (size_t)rowCount * cell);
    if (context == NULL) {
        return NULL;
    }
    for (NSInteger row = 0; row < rowCount; row++) {
        for (NSInteger column = 0; column < columns; column++) {
            CGFloat rgb[3];
            if (!SIBabboClaudeCellRGB(rows[row][column], blanket, redNose, rgb)) {
                continue;
            }
            CGContextSetRGBFillColor(context, rgb[0] / 255.0, rgb[1] / 255.0, rgb[2] / 255.0, 1.0);
            CGContextFillRect(context, CGRectMake(column * cell, (rowCount - 1 - row) * cell, cell, cell));
        }
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

// Soft round dots scattered over width x height pixels: the stars and the snow.
static CGImageRef SIBabboClaudeCreateDots(size_t width, size_t height, NSInteger count, CGFloat radius, CGFloat alpha,
                                          uint32_t seed) {
    CGContextRef context = SIBabboClaudeCreateContext(width, height);
    if (context == NULL) {
        return NULL;
    }
    for (NSInteger i = 0; i < count; i++) {
        CGFloat x = SIBabboClaudeRandom(&seed) * width;
        CGFloat y = SIBabboClaudeRandom(&seed) * height;
        CGFloat r = radius * (0.55 + 0.9 * SIBabboClaudeRandom(&seed));
        CGFloat a = alpha * (0.45 + 0.55 * SIBabboClaudeRandom(&seed));
        CGContextSetRGBFillColor(context, 1.0, 1.0, 1.0, a);
        CGContextFillEllipseInRect(context, CGRectMake(x - r, y - r, r * 2.0, r * 2.0));
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

static void SIBabboClaudeDrawTree(CGContextRef context, CGFloat x, CGFloat base, CGFloat height) {
    CGFloat width = height * 0.55;
    CGContextSetRGBFillColor(context, 70.0 / 255.0, 45.0 / 255.0, 30.0 / 255.0, 1.0);
    CGContextFillRect(context, CGRectMake(x - width * 0.06, base, width * 0.12, height * 0.14));
    for (NSInteger tier = 0; tier < 3; tier++) {
        CGFloat bottom = base + height * 0.12 + tier * height * 0.24;
        CGFloat top = bottom + height * 0.40;
        CGFloat half = width * (0.5 - tier * 0.11);
        CGContextSetRGBFillColor(context, 18.0 / 255.0, 70.0 / 255.0, 52.0 / 255.0, 1.0);
        CGContextMoveToPoint(context, x - half, bottom);
        CGContextAddLineToPoint(context, x + half, bottom);
        CGContextAddLineToPoint(context, x, top);
        CGContextFillPath(context);
        CGContextSetRGBFillColor(context, 0.95, 0.97, 1.0, 1.0);
        CGContextMoveToPoint(context, x - half * 0.35, top - height * 0.14);
        CGContextAddLineToPoint(context, x + half * 0.35, top - height * 0.14);
        CGContextAddLineToPoint(context, x, top);
        CGContextFillPath(context);
    }
}

// Snowy hills with a row of pines, width x height pixels.
static CGImageRef SIBabboClaudeCreateGround(size_t width, size_t height) {
    CGContextRef context = SIBabboClaudeCreateContext(width, height);
    if (context == NULL) {
        return NULL;
    }
    CGFloat w = width;
    CGFloat h = height;
    CGContextSetRGBFillColor(context, 0.78, 0.84, 0.95, 1.0);
    CGContextMoveToPoint(context, 0.0, 0.0);
    CGContextAddLineToPoint(context, 0.0, h * 0.70);
    CGContextAddCurveToPoint(context, w * 0.25, h * 1.00, w * 0.45, h * 0.35, w * 0.70, h * 0.62);
    CGContextAddCurveToPoint(context, w * 0.85, h * 0.80, w * 0.95, h * 0.70, w, h * 0.78);
    CGContextAddLineToPoint(context, w, 0.0);
    CGContextFillPath(context);

    uint32_t seed = 2512u;
    for (NSInteger i = 0; i < kTreeCount; i++) {
        CGFloat x = w * (0.04 + i * 0.115 + 0.03 * SIBabboClaudeRandom(&seed));
        CGFloat scale = 0.65 + 0.45 * SIBabboClaudeRandom(&seed);
        SIBabboClaudeDrawTree(context, x, h * 0.18, h * 0.62 * scale);
    }
    CGContextSetRGBFillColor(context, 0.94, 0.96, 1.0, 1.0);
    CGContextMoveToPoint(context, 0.0, 0.0);
    CGContextAddLineToPoint(context, 0.0, h * 0.32);
    CGContextAddCurveToPoint(context, w * 0.30, h * 0.12, w * 0.60, h * 0.42, w, h * 0.26);
    CGContextAddLineToPoint(context, w, 0.0);
    CGContextFillPath(context);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

static CAGradientLayer *SIBabboClaudeGlow(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha, CGFloat diameter) {
    CGColorRef inner = CreateColor(red, green, blue, alpha);
    CGColorRef outer = CreateColor(red, green, blue, 0.0);
    CAGradientLayer *glow = [CAGradientLayer layer];
    glow.type = kCAGradientLayerRadial;
    glow.colors = @[ (__bridge id)inner, (__bridge id)outer ];
    glow.startPoint = CGPointMake(0.5, 0.5);
    glow.endPoint = CGPointMake(1.0, 1.0);
    glow.bounds = CGRectMake(0.0, 0.0, diameter, diameter);
    CGColorRelease(inner);
    CGColorRelease(outer);
    return glow;
}

@interface SIBabboClaudeView ()
@property(nonatomic, strong, nullable) NSTimer *frameTimer;
@property(nonatomic, strong, nullable) id<NSObject> willStopObserver;
@property(nonatomic, strong, nullable) CALayer *scene;
@property(nonatomic, strong, nullable) CALayer *twinkle;
@property(nonatomic, copy) NSArray<CALayer *> *snowTiles;
@property(nonatomic, strong, nullable) CALayer *sleigh;
@property(nonatomic, copy) NSArray<CALayer *> *reindeer;
@property(nonatomic, copy) NSArray<CALayer *> *reindeerSprites;
@property(nonatomic, copy) NSArray<NSArray *> *reindeerFrames;
@property(nonatomic, strong, nullable) CAShapeLayer *reins;
@property(nonatomic, copy) NSArray<CALayer *> *sparkles;
@property(nonatomic, strong, nullable) SIBabboClaudeDelivery *delivery;
@property(nonatomic) CGFloat cellPoints;
@property(nonatomic) CFTimeInterval timeOrigin;
@property(nonatomic) BOOL sceneReleased;
@end

@implementation SIBabboClaudeView

- (instancetype)initWithFrame:(NSRect)frame isPreview:(BOOL)isPreview {
    self = [super initWithFrame:frame isPreview:isPreview];
    if (self == nil) {
        return nil;
    }
    self.wantsLayer = YES;
    self.animationTimeInterval = kFrameInterval;
    _snowTiles = @[];
    _reindeer = @[];
    _reindeerSprites = @[];
    _reindeerFrames = @[];
    _sparkles = @[];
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

- (void)releaseScene {
    self.sceneReleased = YES;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self.scene removeFromSuperlayer];
    [CATransaction commit];
    self.scene = nil;
    self.twinkle = nil;
    self.snowTiles = @[];
    self.sleigh = nil;
    self.reindeer = @[];
    self.reindeerSprites = @[];
    self.reindeerFrames = @[];
    self.reins = nil;
    self.sparkles = @[];
    self.delivery = nil;
}

- (void)buildScene {
    [self releaseScene];
    self.sceneReleased = NO;
    CALayer *root = self.layer;
    NSSize size = self.bounds.size;
    if (root == nil || size.width < 1.0 || size.height < 1.0) {
        return;
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGColorRef night = CreateColor(8.0, 12.0, 32.0, 1.0);
    root.backgroundColor = night;
    CGColorRelease(night);

    CALayer *scene = [CALayer layer];
    scene.frame = CGRectMake(0.0, 0.0, size.width, size.height);
    [root addSublayer:scene];
    self.scene = scene;

    [self addSkyToScene:scene size:size];
    [self addSnowDepth:0 toScene:scene size:size];
    [self addGroundToScene:scene size:size];
    [self addConvoyToScene:scene size:size];
    [self addSnowDepth:1 toScene:scene size:size];
    [self addGreetingToScene:scene size:size];
    [CATransaction commit];

    [self advanceFrame];
}

- (void)addSkyToScene:(CALayer *)scene size:(NSSize)size {
    CGColorRef top = CreateColor(6.0, 10.0, 30.0, 1.0);
    CGColorRef bottom = CreateColor(34.0, 44.0, 92.0, 1.0);
    CAGradientLayer *sky = [CAGradientLayer layer];
    sky.frame = scene.bounds;
    sky.colors = @[ (__bridge id)bottom, (__bridge id)top ];
    sky.startPoint = CGPointMake(0.5, 0.0);
    sky.endPoint = CGPointMake(0.5, 1.0);
    CGColorRelease(top);
    CGColorRelease(bottom);
    [scene addSublayer:sky];

    size_t width = (size_t)ceil(size.width);
    size_t height = (size_t)ceil(size.height);
    CGImageRef stars = SIBabboClaudeCreateDots(width, height, [self dotCount:kStarCount forSize:size], 1.0, 0.8, 1225u);
    CGImageRef bright =
        SIBabboClaudeCreateDots(width, height, [self dotCount:kTwinkleCount forSize:size], 1.8, 1.0, 2412u);
    CALayer *field = [CALayer layer];
    field.frame = scene.bounds;
    field.contents = (__bridge id)stars;
    [scene addSublayer:field];
    CALayer *twinkle = [CALayer layer];
    twinkle.frame = scene.bounds;
    twinkle.contents = (__bridge id)bright;
    [scene addSublayer:twinkle];
    self.twinkle = twinkle;
    CGImageRelease(stars);
    CGImageRelease(bright);

    CGFloat moon = MIN(size.width, size.height) * 0.11;
    CGPoint moonCenter = CGPointMake(size.width * 0.86, size.height * 0.80);
    CAGradientLayer *halo = SIBabboClaudeGlow(255.0, 244.0, 210.0, 0.28, moon * 3.2);
    halo.position = moonCenter;
    [scene addSublayer:halo];
    CGColorRef moonColor = CreateColor(250.0, 244.0, 222.0, 1.0);
    CALayer *disc = [CALayer layer];
    disc.bounds = CGRectMake(0.0, 0.0, moon, moon);
    disc.cornerRadius = moon / 2.0;
    disc.backgroundColor = moonColor;
    disc.position = moonCenter;
    CGColorRelease(moonColor);
    [scene addSublayer:disc];
}

// Dot counts are tuned for a 1512x982 screen: keep the same density on smaller and larger views.
- (NSInteger)dotCount:(NSInteger)reference forSize:(NSSize)size {
    CGFloat area = (size.width * size.height) / (kReferenceWidth * kReferenceHeight);
    return MAX((NSInteger)8, (NSInteger)round(reference * area));
}

- (CGFloat)groundHeightForSize:(NSSize)size {
    return ceil(MIN(size.height * 0.24, size.width * 0.17));
}

- (void)addGroundToScene:(CALayer *)scene size:(NSSize)size {
    CGFloat height = [self groundHeightForSize:size];
    CGImageRef ground = SIBabboClaudeCreateGround((size_t)ceil(size.width), (size_t)height);
    CALayer *layer = [CALayer layer];
    layer.frame = CGRectMake(0.0, 0.0, size.width, height);
    layer.contents = (__bridge id)ground;
    CGImageRelease(ground);
    [scene addSublayer:layer];
}

// Two copies of the same tile, stacked: advanceFrame scrolls them down and wraps.
- (void)addSnowDepth:(NSInteger)depth toScene:(CALayer *)scene size:(NSSize)size {
    CGFloat radius = MAX(0.6, kSnowRadius[depth] * MIN(size.width, size.height) / kReferenceShortSide);
    NSInteger count = [self dotCount:kSnowFlakes[depth] forSize:size];
    CGImageRef flakes = SIBabboClaudeCreateDots((size_t)ceil(size.width), (size_t)ceil(size.height), count, radius,
                                                kSnowAlpha[depth], 77u + (uint32_t)depth * 911u);
    NSMutableArray<CALayer *> *tiles = [self.snowTiles mutableCopy];
    for (NSInteger copy = 0; copy < 2; copy++) {
        CALayer *tile = [CALayer layer];
        tile.bounds = CGRectMake(0.0, 0.0, size.width, size.height);
        tile.contents = (__bridge id)flakes;
        [scene addSublayer:tile];
        [tiles addObject:tile];
    }
    CGImageRelease(flakes);
    self.snowTiles = tiles;
}

- (void)addConvoyToScene:(CALayer *)scene size:(NSSize)size {
    CGFloat scale = [self backingScale];
    CGFloat wanted = MIN(size.width * 0.85 / kConvoyColumns, size.height * 0.045);
    size_t cellPixels = (size_t)MAX(1.0, round(wanted * scale));
    CGFloat cell = cellPixels / scale;
    self.cellPoints = cell;
    // The buildings and the presents go in first, so the convoy flies in front of them.
    self.delivery = [[SIBabboClaudeDelivery alloc] initWithScene:scene
                                                            size:size
                                                    groundHeight:[self groundHeightForSize:size]
                                                            cell:cell
                                                      cellPixels:cellPixels
                                                           scale:scale];

    CGFloat sparkle = cell * 5.0;
    NSMutableArray<CALayer *> *sparkles = [NSMutableArray arrayWithCapacity:kSparkleCount];
    for (NSInteger i = 0; i < kSparkleCount; i++) {
        CGFloat fade = 1.0 - (CGFloat)i / kSparkleCount;
        CAGradientLayer *dot = SIBabboClaudeGlow(255.0, 214.0, 120.0, 0.9 * fade, sparkle * (0.5 + 0.5 * fade));
        [scene addSublayer:dot];
        [sparkles addObject:dot];
    }
    self.sparkles = sparkles;

    CGColorRef leather = CreateColor(196.0, 150.0, 90.0, 1.0);
    CAShapeLayer *reins = [CAShapeLayer layer];
    reins.frame = scene.bounds;
    reins.fillColor = NULL;
    reins.strokeColor = leather;
    reins.lineWidth = MAX(1.0, cell * 0.6);
    reins.lineJoin = kCALineJoinRound;
    CGColorRelease(leather);
    [scene addSublayer:reins];
    self.reins = reins;

    size_t sleighPixels = (size_t)MAX(1.0, round(cellPixels * kSleighScale));
    CGFloat sleighCell = sleighPixels / scale;
    CGImageRef sleighImage =
        SIBabboClaudeCreateSprite(kSleighCells, kSleighRows, kSleighColumns, sleighPixels, NULL, NO);
    CALayer *sleigh = [CALayer layer];
    sleigh.bounds = CGRectMake(0.0, 0.0, kSleighColumns * sleighCell, kSleighRows * sleighCell);
    sleigh.contents = (__bridge id)sleighImage;
    sleigh.magnificationFilter = kCAFilterNearest;
    CGImageRelease(sleighImage);
    [scene addSublayer:sleigh];
    self.sleigh = sleigh;

    [self addReindeerToScene:scene cell:cell cellPixels:cellPixels];
}

- (void)addReindeerToScene:(CALayer *)scene cell:(CGFloat)cell cellPixels:(size_t)cellPixels {
    NSMutableArray<CALayer *> *containers = [NSMutableArray arrayWithCapacity:kReindeerCount];
    NSMutableArray<CALayer *> *sprites = [NSMutableArray arrayWithCapacity:kReindeerCount];
    NSMutableArray<NSArray *> *frames = [NSMutableArray arrayWithCapacity:kReindeerCount];
    CGRect spriteBounds = CGRectMake(0.0, 0.0, kReindeerColumns * cell, kReindeerRows * cell);
    for (NSInteger i = 0; i < kReindeerCount; i++) {
        NSMutableArray *gallop = [NSMutableArray arrayWithCapacity:kGallopFrames];
        for (NSInteger f = 0; f < kGallopFrames; f++) {
            CGImageRef image = SIBabboClaudeCreateSprite(kReindeerCells[f], kReindeerRows, kReindeerColumns, cellPixels,
                                                         kReindeerRGB[i], i == 0);
            if (image != NULL) {
                [gallop addObject:(__bridge_transfer id)image];
            }
        }
        CALayer *container = [CALayer layer];
        container.bounds = spriteBounds;
        CALayer *sprite = [CALayer layer];
        sprite.frame = spriteBounds;
        sprite.contents = gallop.firstObject;
        sprite.magnificationFilter = kCAFilterNearest;
        [container addSublayer:sprite];
        [container addSublayer:[self badgeForBrand:(SIBabboClaudeBrand)i cell:cell cellPixels:cellPixels]];
        [scene addSublayer:container];
        [containers addObject:container];
        [sprites addObject:sprite];
        [frames addObject:[gallop copy]];
    }
    self.reindeer = containers;
    self.reindeerSprites = sprites;
    self.reindeerFrames = frames;
}

// The model's badge, pinned on the reindeer's flank.
- (CALayer *)badgeForBrand:(SIBabboClaudeBrand)brand cell:(CGFloat)cell cellPixels:(size_t)cellPixels {
    size_t pixels = (size_t)round(kBadgeCells * cellPixels);
    CGImageRef logo = SIBabboClaudeCreateLogo([NSBundle bundleForClass:[self class]], brand, pixels);
    CALayer *badge = [CALayer layer];
    badge.bounds = CGRectMake(0.0, 0.0, kBadgeCells * cell, kBadgeCells * cell);
    badge.position = CGPointMake(kBadgeColumn * cell, (kReindeerRows - kBadgeRow) * cell);
    badge.contents = (__bridge id)logo;
    CGImageRelease(logo);
    return badge;
}

- (void)addGreetingToScene:(CALayer *)scene size:(NSSize)size {
    CGFloat band = 0.0;
    CGImageRef greeting = SIBabboClaudeCreateGreeting(size, [self backingScale], &band);
    if (greeting == NULL) {
        return;
    }
    CALayer *layer = [CALayer layer];
    layer.frame = CGRectMake(0.0, size.height - band, size.width, band);
    layer.contents = (__bridge id)greeting;
    CGImageRelease(greeting);
    [scene addSublayer:layer];
}

#pragma mark - Animation

// One crossing: the sleigh's left edge goes from `convoyStart` to `convoyStart + crossingTravel`, then starts over.
- (CGFloat)convoyStart {
    return -kConvoyColumns * self.cellPoints - self.bounds.size.width * 0.08;
}

- (CGFloat)crossingTravel {
    return self.bounds.size.width * 1.16 + kConvoyColumns * self.cellPoints;
}

- (CGFloat)crossingProgressAtTime:(CFTimeInterval)time {
    return fmod(time / kCrossing + 0.5 - kPosterTime / kCrossing + 1.0, 1.0);
}

// The left edge of the sleigh at `time`: the convoy enters on the left and leaves on the right, then starts over.
- (CGFloat)convoyLeftAtTime:(CFTimeInterval)time {
    return [self convoyStart] + [self crossingProgressAtTime:time] * [self crossingTravel];
}

// The middle of the sack of presents at `time`, where they are thrown from.
- (CGPoint)sackAtTime:(CFTimeInterval)time {
    CGFloat left = [self convoyLeftAtTime:time];
    CGSize sleigh = self.sleigh.bounds.size;
    CGFloat sleighCell = sleigh.width / kSleighColumns;
    CGFloat sleighY = [self heightAtX:left + sleigh.width / 2.0 time:time bob:0.0];
    return CGPointMake(left + kSackColumn * sleighCell, sleighY + sleigh.height / 2.0 - kSackRow * sleighCell);
}

// How long ago, in the current crossing, the sack passed `x`.
- (CFTimeInterval)timeSinceSackPassedX:(CGFloat)x atTime:(CFTimeInterval)time {
    CGFloat sackOffset = kSackColumn * self.sleigh.bounds.size.width / kSleighColumns;
    CGFloat passing = (x - sackOffset - [self convoyStart]) / MAX([self crossingTravel], 1.0);
    return fmod([self crossingProgressAtTime:time] - passing + 2.0, 1.0) * kCrossing;
}

// The flight path: a long gentle wave across the sky, plus a little bounce per animal.
- (CGFloat)heightAtX:(CGFloat)x time:(CFTimeInterval)time bob:(CGFloat)bob {
    NSSize size = self.bounds.size;
    CGFloat wave = sin(x / MAX(size.width, 1.0) * M_PI * 1.6 + 0.4) * size.height * 0.05;
    CGFloat bounce = sin(time * 2.0 * M_PI * 1.1 + bob) * self.cellPoints * 1.2;
    return size.height * 0.48 + wave + bounce;
}

- (void)advanceFrame {
    if (self.sceneReleased || self.sleigh == nil) {
        return;
    }
    NSSize size = self.bounds.size;
    CFTimeInterval time = CACurrentMediaTime() - self.timeOrigin;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.twinkle.opacity = (float)(0.35 + 0.65 * (0.5 + 0.5 * sin(time * 1.7)));
    for (NSUInteger i = 0; i < self.snowTiles.count; i++) {
        NSInteger depth = (NSInteger)(i / 2);
        CGFloat offset = fmod(time * kSnowSpeed[depth] * size.height, size.height);
        CGFloat sway = sin(time * 0.35 + depth * 1.7) * size.width * 0.012;
        CGFloat base = size.height / 2.0 - offset + (i % 2 == 0 ? 0.0 : size.height);
        self.snowTiles[i].position = CGPointMake(size.width / 2.0 + sway, base);
    }
    [self placeConvoyAtTime:time];
    __weak typeof(self) weakSelf = self;
    [self.delivery updateAtTime:time
                    sleighSpeed:[self crossingTravel] / kCrossing
                         sackAt:^CGPoint(CFTimeInterval at) {
                             return [weakSelf sackAtTime:at];
                         }
                   sincePassing:^CFTimeInterval(CGFloat x, CFTimeInterval now) {
                       return [weakSelf timeSinceSackPassedX:x atTime:now];
                   }];
    [CATransaction commit];
}

- (void)placeConvoyAtTime:(CFTimeInterval)time {
    CGFloat cell = self.cellPoints;
    CGFloat left = [self convoyLeftAtTime:time];
    CGFloat sleighWidth = self.sleigh.bounds.size.width;
    CGFloat sleighHeight = self.sleigh.bounds.size.height;
    CGFloat sleighCell = sleighWidth / kSleighColumns;
    CGFloat sleighY = [self heightAtX:left + sleighWidth / 2.0 time:time bob:0.0];
    self.sleigh.position = CGPointMake(left + sleighWidth / 2.0, sleighY);

    CGMutablePathRef path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, left + kHandsColumn * sleighCell, sleighY + sleighHeight / 2.0 - kHandsRow * sleighCell);
    NSInteger gallopTick = (NSInteger)floor(time * kGallopRate);
    for (NSInteger k = 0; k < (NSInteger)self.reindeer.count; k++) {
        NSInteger index = kReindeerCount - 1 - k;  // k = 0 is the reindeer next to the sleigh
        CGFloat x = left + (kSleighSpan + k * (kReindeerColumns + kReindeerGap)) * cell;
        CGFloat y = [self heightAtX:x time:time bob:(k + 1) * 0.9];
        self.reindeer[index].position = CGPointMake(x + kReindeerColumns * cell / 2.0, y);
        NSArray *gallop = self.reindeerFrames[index];
        if (gallop.count > 0) {
            self.reindeerSprites[index].contents = gallop[(NSUInteger)((gallopTick + k) % (NSInteger)gallop.count)];
        }
        CGPathAddLineToPoint(path, NULL, x + kCollarColumn * cell, y + kReindeerRows * cell / 2.0 - kCollarRow * cell);
    }
    self.reins.path = path;
    CGPathRelease(path);

    for (NSUInteger j = 0; j < self.sparkles.count; j++) {
        CFTimeInterval past = time - (j + 1) * kSparkleSpacing;
        CGFloat pastLeft = [self convoyLeftAtTime:past];
        CGFloat pastY = [self heightAtX:pastLeft + sleighWidth / 2.0 time:past bob:0.0];
        CGFloat jitter = sin(past * 9.0 + j) * cell * 1.5;
        self.sparkles[j].position = CGPointMake(pastLeft + cell * 2.0, pastY - sleighHeight * 0.3 + jitter);
    }
}

@end
