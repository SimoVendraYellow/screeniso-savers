#import "SIClawdSpaceView.h"

#import <QuartzCore/QuartzCore.h>
#import <math.h>

// Frames come from our own timer: on macOS 26 legacyScreenSaver calls animateOneFrame at an unreliable pace.
static const NSTimeInterval kFrameInterval = 1.0 / 30.0;

// legacyScreenSaver often skips stopAnimation and keeps the view alive after the saver ends: this notification is the
// reliable signal to stop and drop the layers.
static NSString *const kWillStopNotification = @"com.apple.screensaver.willstop";

// The scene is laid out on the 3840x2160 plate of background.jpg, in image coordinates (y down), then scaled to fill
// the view. SIClawdSpaceUp converts an image point to layer coordinates (y up).
static const CGFloat kStageWidth = 3840.0;
static const CGFloat kStageHeight = 2160.0;
static const CFTimeInterval kLoop = 12.0;

// satellite.jpg is cut from the plate at this origin; the antenna runs past the top edge, hence the negative y.
static const CGFloat kSatelliteX = 510.0;
static const CGFloat kSatelliteY = -60.0;
static const CGFloat kSatelliteWidth = 2812.0;
static const CGFloat kSatelliteHeight = 2280.0;

// Bounding box of the mirror (the Yellow Tech badge) inside satellite.jpg, for the glint that sweeps it once per loop.
static const CGFloat kGoldMinX = 1050.0;
static const CGFloat kGoldMinY = 276.0;
static const CGFloat kGoldMaxX = 2069.0;
static const CGFloat kGoldMaxY = 1507.0;
static const CGFloat kGlintStart = 3.2;
static const CGFloat kGlintLength = 2.6;
enum { kGlintBandCount = 3 };
static const CGFloat kGlintBandWidth[kGlintBandCount] = {560.0, 320.0, 140.0};
static const CGFloat kGlintAlpha = 0.24;  // per band: the nested bands stack towards the centre
static const CGFloat kGlintBandLength = 4200.0;

enum { kBeaconCount = 3 };
static const CGFloat kBeaconXY[kBeaconCount][2] = {{812.0, 888.0}, {3102.0, 1793.0}, {2015.0, 120.0}};
static const CGFloat kBeaconRGB[kBeaconCount][3] = {{255.0, 70.0, 60.0}, {120.0, 255.0, 140.0}, {255.0, 255.0, 255.0}};
static const CGFloat kBeaconPeriod[kBeaconCount] = {2.0, 2.0, 3.0};
static const CGFloat kBeaconOffset[kBeaconCount] = {0.0, 1.0, 0.5};
static const CGFloat kBeaconDuration[kBeaconCount] = {0.35, 0.35, 0.18};
static const CGFloat kBeaconRadius[kBeaconCount] = {10.0, 10.0, 14.0};


// Clawd, the Claude Code mascot: 18x5 cells, each cell twice as tall as wide, decoded from the terminal logo.
enum { kClawdColumns = 18, kClawdRows = 5 };
static const char *const kClawdCells[kClawdRows] = {
    "...############...",
    "...##.######.##...",
    ".################.",
    "...############...",
    "....#.#....#.#....",
};
static const CGFloat kClaudeRGB[3] = {217.0, 119.0, 87.0};

// Three depths of falling Clawds: the far and middle ones pass behind the satellite, the near ones in front.
enum { kFarCount = 8, kMidCount = 4, kNearCount = 2, kRockCount = kFarCount + kMidCount + kNearCount };
enum { kMaxPasses = 2 };
static const CGFloat kFallAngle = 148.0;  // degrees, image coordinates: towards the lower left
static const CGFloat kTrailScale = 0.5;

static NSString *const kPanelText = @"Claude Code is working in the background ";
static const CFTimeInterval kDotStep = 0.5;

typedef struct {
    CGFloat unit;
    NSInteger passes;
    CGFloat phase;
    CGFloat opacity;
    CGFloat tint;
    CGFloat angle;
    CGFloat trailLength;
    CGFloat spin;
    CGFloat rotation0;
    CGFloat span;
    CGFloat offsets[kMaxPasses];
} SIClawdSpaceRock;

static CGColorRef CreateColor(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) {
    return CGColorCreateSRGB(red / 255.0, green / 255.0, blue / 255.0, alpha);
}

static CGPoint SIClawdSpaceUp(CGFloat x, CGFloat y, CGFloat height) {
    return CGPointMake(x, height - y);
}

// Deterministic so the shower looks the same on every Mac.
static CGFloat SIClawdSpaceRandom(uint32_t *state) {
    *state = *state * 1664525u + 1013904223u;
    return (CGFloat)(*state >> 8) / (CGFloat)(1u << 24);
}

static CGFloat SIClawdSpaceUniform(uint32_t *state, CGFloat low, CGFloat high) {
    return low + (high - low) * SIClawdSpaceRandom(state);
}

static CGFloat SIClawdSpaceSign(uint32_t *state) {
    return SIClawdSpaceRandom(state) < 0.5 ? -1.0 : 1.0;
}

static CGContextRef SIClawdSpaceCreateContext(size_t width, size_t height) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    return context;
}

// The mascot at `unit` points per cell column, with an optional orange glow, a tint towards the nebula and its opacity
// baked in: layer opacity would cost renderInContext: a transparency layer per layer.
static CGImageRef SIClawdSpaceCreateClawd(CGFloat unit, BOOL glow, CGFloat tint, CGFloat alpha) {
    CGFloat cellWidth = unit;
    CGFloat cellHeight = unit * 2.0;
    CGFloat pad = glow ? ceil(unit * 6.0) : 0.0;
    size_t width = (size_t)ceil(kClawdColumns * cellWidth + pad * 2.0);
    size_t height = (size_t)ceil(kClawdRows * cellHeight + pad * 2.0);
    CGContextRef context = SIClawdSpaceCreateContext(width, height);
    if (context == NULL) {
        return NULL;
    }
    CGMutablePathRef body = CGPathCreateMutable();
    CGMutablePathRef eyes = CGPathCreateMutable();
    for (NSInteger row = 0; row < kClawdRows; row++) {
        for (NSInteger column = 0; column < kClawdColumns; column++) {
            char cell = kClawdCells[row][column];
            CGRect rect = CGRectMake(pad + column * cellWidth, pad + (kClawdRows - 1 - row) * cellHeight, cellWidth,
                                     cellHeight);
            if (cell == '#') {
                CGPathAddRect(body, NULL, rect);
            } else if (row == 1 && (column == 5 || column == 12)) {
                CGPathAddRect(eyes, NULL, rect);
            }
        }
    }
    CGColorRef orange = CreateColor(kClaudeRGB[0], kClaudeRGB[1], kClaudeRGB[2], 1.0);
    CGColorRef eye = CreateColor(40.0, 22.0, 18.0, 1.0);
    CGColorRef halo = CreateColor(255.0, 150.0, 100.0, 0.75);
    CGContextSaveGState(context);
    if (glow) {
        CGContextSetShadowWithColor(context, CGSizeZero, unit * 3.2, halo);
    }
    CGContextSetFillColorWithColor(context, orange);
    CGContextAddPath(context, body);
    CGContextFillPath(context);
    CGContextRestoreGState(context);
    CGContextSetFillColorWithColor(context, eye);
    CGContextAddPath(context, eyes);
    CGContextFillPath(context);
    if (tint > 0.0) {
        CGColorRef purple = CreateColor(90.0, 70.0, 160.0, tint);
        CGContextSetBlendMode(context, kCGBlendModeSourceAtop);
        CGContextSetFillColorWithColor(context, purple);
        CGContextFillRect(context, CGRectMake(0.0, 0.0, width, height));
        CGColorRelease(purple);
    }
    if (alpha < 1.0) {
        CGColorRef fade = CreateColor(0.0, 0.0, 0.0, alpha);
        CGContextSetBlendMode(context, kCGBlendModeDestinationIn);
        CGContextSetFillColorWithColor(context, fade);
        CGContextFillRect(context, CGRectMake(0.0, 0.0, width, height));
        CGColorRelease(fade);
    }
    CGColorRelease(orange);
    CGColorRelease(eye);
    CGColorRelease(halo);
    CGPathRelease(body);
    CGPathRelease(eyes);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

// A tapered streak: the head at x = 0, fading out towards x = length.
static CGImageRef SIClawdSpaceCreateTrail(CGFloat length, CGFloat thickness, CGFloat alpha) {
    size_t width = (size_t)ceil(length);
    size_t height = (size_t)ceil(thickness * 2.0 + 8.0);
    CGContextRef context = SIClawdSpaceCreateContext(width, height);
    if (context == NULL) {
        return NULL;
    }
    CGFloat middle = height / 2.0;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    for (NSInteger pass = 0; pass < 2; pass++) {
        CGFloat half = (pass == 0 ? thickness : thickness * 0.5);
        CGFloat strength = (pass == 0 ? 0.28 : 0.9) * alpha;
        CGMutablePathRef path = CGPathCreateMutable();
        CGPathMoveToPoint(path, NULL, 0.0, middle + half);
        CGPathAddCurveToPoint(path, NULL, length * 0.3, middle + half * 0.85, length * 0.7, middle + half * 0.15, length,
                              middle);
        CGPathAddCurveToPoint(path, NULL, length * 0.7, middle - half * 0.15, length * 0.3, middle - half * 0.85, 0.0,
                              middle - half);
        CGPathAddArc(path, NULL, 0.0, middle, half, -M_PI_2, M_PI_2, true);
        CGPathCloseSubpath(path);
        CGFloat components[12] = {
            255.0 / 255.0, 225.0 / 255.0, 195.0 / 255.0, strength,
            kClaudeRGB[0] / 255.0, kClaudeRGB[1] / 255.0, kClaudeRGB[2] / 255.0, strength * 0.6,
            kClaudeRGB[0] / 255.0, kClaudeRGB[1] / 255.0, kClaudeRGB[2] / 255.0, 0.0,
        };
        CGFloat locations[3] = {0.0, 0.25, 1.0};
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, 3);
        CGContextSaveGState(context);
        CGContextAddPath(context, path);
        CGContextClip(context);
        CGContextDrawLinearGradient(context, gradient, CGPointMake(-half, middle), CGPointMake(length, middle), 0);
        CGContextRestoreGState(context);
        CGGradientRelease(gradient);
        CGPathRelease(path);
    }
    CGColorSpaceRelease(space);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

// The CGImage behind a bundle image: layers get CGImages, which renderInContext: draws and NSImage contents are not.
static CGImageRef SIClawdSpaceImage(NSImage *_Nullable image) {
    if (image == nil) {
        return NULL;
    }
    return [image CGImageForProposedRect:NULL context:nil hints:nil];
}

// `color` (or a flat `fill` when color is NULL) kept only where `mask` has alpha, at width x height pixels. Composed
// once, so the scene needs no layer masks, which renderInContext: ignores.
static CGImageRef SIClawdSpaceCreateMasked(CGImageRef _Nullable color, CGColorRef _Nullable fill, CGImageRef mask,
                                           size_t width, size_t height) {
    CGContextRef context = SIClawdSpaceCreateContext(width, height);
    if (context == NULL) {
        return NULL;
    }
    CGRect rect = CGRectMake(0.0, 0.0, width, height);
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    if (color != NULL) {
        CGContextDrawImage(context, rect, color);
    } else if (fill != NULL) {
        CGContextSetFillColorWithColor(context, fill);
        CGContextFillRect(context, rect);
    }
    CGContextSetBlendMode(context, kCGBlendModeDestinationIn);
    CGContextDrawImage(context, rect, mask);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

// A soft round light, drawn once into an image: a gradient layer would be recomputed on every frame.
static CALayer *SIClawdSpaceGlow(CGFloat red, CGFloat green, CGFloat blue, CGFloat diameter) {
    CALayer *glow = [CALayer layer];
    glow.bounds = CGRectMake(0.0, 0.0, diameter, diameter);
    size_t side = (size_t)MAX(4.0, ceil(diameter));
    CGContextRef context = SIClawdSpaceCreateContext(side, side);
    if (context == NULL) {
        return glow;
    }
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat r = red / 255.0;
    CGFloat g = green / 255.0;
    CGFloat b = blue / 255.0;
    CGFloat components[16] = {r, g, b, 1.0, r, g, b, 0.45, r, g, b, 0.12, r, g, b, 0.0};
    CGFloat locations[4] = {0.0, 0.12, 0.35, 1.0};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, 4);
    CGPoint center = CGPointMake(side / 2.0, side / 2.0);
    CGContextDrawRadialGradient(context, gradient, center, 0.0, center, side / 2.0, 0);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    glow.contents = (__bridge id)image;
    CGImageRelease(image);
    return glow;
}

@interface SIClawdSpaceView ()
@property(nonatomic, strong, nullable) NSTimer *frameTimer;
@property(nonatomic, strong, nullable) id<NSObject> willStopObserver;
@property(nonatomic, strong, nullable) CALayer *stage;
@property(nonatomic, strong, nullable) CALayer *satellite;
@property(nonatomic, copy) NSArray<CALayer *> *glintBands;
@property(nonatomic, copy) NSArray<CALayer *> *glintHighlights;
@property(nonatomic, copy) NSArray<CALayer *> *beacons;
@property(nonatomic, copy) NSArray<CALayer *> *rockLayers;
@property(nonatomic, copy) NSArray<CALayer *> *rockBodies;
@property(nonatomic, strong, nullable) CALayer *panel;
@property(nonatomic, strong, nullable) CATextLayer *panelText;
@property(nonatomic) NSInteger panelDots;
@property(nonatomic) CFTimeInterval timeOrigin;
@property(nonatomic) BOOL sceneReleased;
@end

@implementation SIClawdSpaceView {
    SIClawdSpaceRock _rocks[kRockCount];
    CGImageRef _satelliteImage;
    CGImageRef _highlightImage;
}

- (instancetype)initWithFrame:(NSRect)frame isPreview:(BOOL)isPreview {
    self = [super initWithFrame:frame isPreview:isPreview];
    if (self == nil) {
        return nil;
    }
    self.wantsLayer = YES;
    self.animationTimeInterval = kFrameInterval;

    _beacons = @[];
    _glintBands = @[];
    _glintHighlights = @[];
    _rockLayers = @[];
    _rockBodies = @[];
    _timeOrigin = CACurrentMediaTime();
    [self configureRocks];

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
    CGImageRelease(_satelliteImage);
    CGImageRelease(_highlightImage);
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
    self.panelText.contentsScale = [self backingScale];
}

#pragma mark - Scene

- (CGFloat)backingScale {
    CGFloat scale = self.window.backingScaleFactor;
    if (scale <= 0.0) {
        scale = [NSScreen mainScreen].backingScaleFactor;
    }
    return scale > 0.0 ? scale : 2.0;
}

- (void)configureRocks {
    uint32_t seed = 7u;
    CGFloat diagonal = hypot(kStageWidth, kStageHeight);
    for (NSInteger i = 0; i < kRockCount; i++) {
        SIClawdSpaceRock rock;
        memset(&rock, 0, sizeof(rock));
        if (i < kFarCount) {
            rock.unit = SIClawdSpaceRandom(&seed) < 0.5 ? 3.0 : 4.0;
            rock.passes = 1;
            rock.phase = (CGFloat)i / kFarCount + SIClawdSpaceUniform(&seed, -0.04, 0.04);
            rock.opacity = 0.7;
            rock.tint = 0.35;
            rock.angle = kFallAngle + SIClawdSpaceUniform(&seed, -6.0, 6.0);
            rock.trailLength = SIClawdSpaceUniform(&seed, 160.0, 240.0);
            rock.spin = SIClawdSpaceSign(&seed) * SIClawdSpaceUniform(&seed, 180.0, 420.0);
        } else if (i < kFarCount + kMidCount) {
            NSInteger j = i - kFarCount;
            rock.unit = 7.0 + floor(SIClawdSpaceRandom(&seed) * 3.0);
            rock.passes = 2;
            rock.phase = (CGFloat)j / kMidCount + 0.13;
            rock.opacity = 0.95;
            rock.tint = 0.1;
            rock.angle = kFallAngle + SIClawdSpaceUniform(&seed, -5.0, 5.0);
            rock.trailLength = SIClawdSpaceUniform(&seed, 380.0, 520.0);
            rock.spin = SIClawdSpaceSign(&seed) * SIClawdSpaceUniform(&seed, 240.0, 480.0);
        } else {
            NSInteger j = i - kFarCount - kMidCount;
            rock.unit = SIClawdSpaceRandom(&seed) < 0.5 ? 16.0 : 18.0;
            rock.passes = 2;
            rock.phase = (CGFloat)j / kNearCount + 0.31;
            rock.opacity = 1.0;
            rock.tint = 0.0;
            rock.angle = kFallAngle + SIClawdSpaceUniform(&seed, -4.0, 4.0);
            rock.trailLength = SIClawdSpaceUniform(&seed, 700.0, 900.0);
            rock.spin = SIClawdSpaceSign(&seed) * SIClawdSpaceUniform(&seed, 200.0, 360.0);
        }
        CGFloat radians = rock.angle * M_PI / 180.0;
        CGFloat normalX = -sin(radians);
        CGFloat normalY = cos(radians);
        CGFloat reach = fabs(normalX) * kStageWidth / 2.0 + fabs(normalY) * kStageHeight / 2.0;
        for (NSInteger pass = 0; pass < rock.passes; pass++) {
            rock.offsets[pass] = SIClawdSpaceUniform(&seed, -reach * 0.9, reach * 0.9);
        }
        rock.rotation0 = SIClawdSpaceUniform(&seed, 0.0, 360.0);
        rock.span = diagonal + rock.unit * 60.0 + rock.trailLength * 2.0;
        _rocks[i] = rock;
    }
}

- (void)releaseScene {
    self.sceneReleased = YES;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self.stage removeFromSuperlayer];
    [self.panel removeFromSuperlayer];
    [CATransaction commit];
    self.stage = nil;
    self.satellite = nil;
    self.glintBands = @[];
    self.glintHighlights = @[];
    self.beacons = @[];
    self.rockLayers = @[];
    self.rockBodies = @[];
    self.panel = nil;
    self.panelText = nil;
    self.panelDots = 0;
}

- (void)buildScene {
    [self releaseScene];
    self.sceneReleased = NO;
    CALayer *root = self.layer;
    NSSize size = self.bounds.size;
    if (root == nil || size.width < 1.0 || size.height < 1.0) {
        return;
    }
    NSBundle *bundle = [NSBundle bundleForClass:[self class]];

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGColorRef black = CreateColor(0.0, 0.0, 0.0, 1.0);
    root.backgroundColor = black;
    CGColorRelease(black);

    // The stage keeps the plate's proportions and fills the view, cropping the sides or the top and bottom.
    CALayer *stage = [CALayer layer];
    stage.bounds = CGRectMake(0.0, 0.0, kStageWidth, kStageHeight);
    stage.position = CGPointMake(size.width / 2.0, size.height / 2.0);
    CGFloat scale = MAX(size.width / kStageWidth, size.height / kStageHeight);
    stage.transform = CATransform3DMakeScale(scale, scale, 1.0);
    stage.contents = (__bridge id)SIClawdSpaceImage([bundle imageForResource:@"background"]);
    stage.contentsGravity = kCAGravityResize;
    [root addSublayer:stage];
    self.stage = stage;

    CALayer *behind = [CALayer layer];
    behind.frame = stage.bounds;
    [stage addSublayer:behind];

    // The satellite: the picture cut out by its alpha, the glint over the mirror, the lights on top.
    if (_satelliteImage == NULL) {
        CGImageRef color = SIClawdSpaceImage([bundle imageForResource:@"satellite"]);
        CGImageRef mask = SIClawdSpaceImage([bundle imageForResource:@"satellite-mask"]);
        if (color != NULL && mask != NULL) {
            _satelliteImage = SIClawdSpaceCreateMasked(color, NULL, mask, CGImageGetWidth(color),
                                                       CGImageGetHeight(color));
        }
    }
    if (_highlightImage == NULL) {
        CGImageRef mask = SIClawdSpaceImage([bundle imageForResource:@"gold-mask"]);
        CGColorRef warm = CreateColor(255.0, 248.0, 215.0, kGlintAlpha);
        if (mask != NULL) {
            // Only the mirror's box: the bands draw this image on every frame of the glint.
            CGFloat factor = (CGFloat)CGImageGetWidth(mask) / kSatelliteWidth;
            CGRect box = CGRectIntegral(CGRectMake(kGoldMinX * factor, kGoldMinY * factor,
                                                   (kGoldMaxX - kGoldMinX) * factor, (kGoldMaxY - kGoldMinY) * factor));
            CGImageRef mirror = CGImageCreateWithImageInRect(mask, box);
            if (mirror != NULL) {
                _highlightImage = SIClawdSpaceCreateMasked(NULL, warm, mirror, CGImageGetWidth(mirror),
                                                           CGImageGetHeight(mirror));
                CGImageRelease(mirror);
            }
        }
        CGColorRelease(warm);
    }

    CALayer *satellite = [CALayer layer];
    satellite.bounds = CGRectMake(0.0, 0.0, kSatelliteWidth, kSatelliteHeight);
    satellite.position = SIClawdSpaceUp(kSatelliteX + kSatelliteWidth / 2.0, kSatelliteY + kSatelliteHeight / 2.0,
                                        kStageHeight);
    [stage addSublayer:satellite];
    self.satellite = satellite;

    CALayer *picture = [CALayer layer];
    picture.frame = satellite.bounds;
    picture.contents = (__bridge id)_satelliteImage;
    picture.contentsGravity = kCAGravityResize;
    [satellite addSublayer:picture];

    // The glint: nested bands that clip the mirror's highlight, widest and faintest first, for a soft falloff.
    NSMutableArray<CALayer *> *bands = [NSMutableArray arrayWithCapacity:kGlintBandCount];
    NSMutableArray<CALayer *> *highlights = [NSMutableArray arrayWithCapacity:kGlintBandCount];
    for (NSInteger i = 0; i < kGlintBandCount; i++) {
        CALayer *band = [CALayer layer];
        band.bounds = CGRectMake(0.0, 0.0, kGlintBandWidth[i], kGlintBandLength);
        band.masksToBounds = YES;
        band.hidden = YES;
        CALayer *highlight = [CALayer layer];
        highlight.bounds = CGRectMake(0.0, 0.0, kGoldMaxX - kGoldMinX, kGoldMaxY - kGoldMinY);
        highlight.contents = (__bridge id)_highlightImage;
        highlight.contentsGravity = kCAGravityResize;
        [band addSublayer:highlight];
        [satellite addSublayer:band];
        [bands addObject:band];
        [highlights addObject:highlight];
    }
    self.glintBands = bands;
    self.glintHighlights = highlights;

    NSMutableArray<CALayer *> *beacons = [NSMutableArray arrayWithCapacity:kBeaconCount];
    for (NSInteger i = 0; i < kBeaconCount; i++) {
        CALayer *beacon =
            SIClawdSpaceGlow(kBeaconRGB[i][0], kBeaconRGB[i][1], kBeaconRGB[i][2], kBeaconRadius[i] * 9.0);
        beacon.position = SIClawdSpaceUp(kBeaconXY[i][0] - kSatelliteX, kBeaconXY[i][1] - kSatelliteY, kSatelliteHeight);
        beacon.hidden = YES;
        [satellite addSublayer:beacon];
        [beacons addObject:beacon];
    }
    self.beacons = beacons;

    CALayer *front = [CALayer layer];
    front.frame = stage.bounds;
    [stage addSublayer:front];

    NSMutableArray<CALayer *> *rockLayers = [NSMutableArray arrayWithCapacity:kRockCount];
    NSMutableArray<CALayer *> *rockBodies = [NSMutableArray arrayWithCapacity:kRockCount];
    for (NSInteger i = 0; i < kRockCount; i++) {
        SIClawdSpaceRock rock = _rocks[i];
        CALayer *holder = [CALayer layer];
        holder.bounds = CGRectZero;

        // The streak is a soft gradient: half resolution is enough and halves the cost of drawing it.
        CGImageRef trailImage = SIClawdSpaceCreateTrail(rock.trailLength * kTrailScale, rock.unit * 3.2 * kTrailScale,
                                                         rock.opacity);
        CALayer *trail = [CALayer layer];
        trail.contents = (__bridge id)trailImage;
        trail.bounds = CGRectMake(0.0, 0.0, CGImageGetWidth(trailImage) / kTrailScale,
                                  CGImageGetHeight(trailImage) / kTrailScale);
        trail.anchorPoint = CGPointMake(0.0, 0.5);
        trail.position = CGPointZero;
        // The streak points back along the fall: image angle + 180 degrees, negated for y up.
        trail.transform = CATransform3DMakeRotation(-(rock.angle + 180.0) * M_PI / 180.0, 0.0, 0.0, 1.0);
        CGImageRelease(trailImage);
        [holder addSublayer:trail];

        CGImageRef bodyImage = SIClawdSpaceCreateClawd(rock.unit, YES, rock.tint, rock.opacity);
        CALayer *body = [CALayer layer];
        body.contents = (__bridge id)bodyImage;
        body.bounds = CGRectMake(0.0, 0.0, CGImageGetWidth(bodyImage), CGImageGetHeight(bodyImage));
        body.position = CGPointZero;
        CGImageRelease(bodyImage);
        [holder addSublayer:body];

        BOOL isNear = i >= kFarCount + kMidCount;
        [(isNear ? front : behind) addSublayer:holder];
        [rockLayers addObject:holder];
        [rockBodies addObject:body];
    }
    self.rockLayers = rockLayers;
    self.rockBodies = rockBodies;

    // The panel sits in view coordinates, so it stays readable whatever part of the stage the view shows. Too small to
    // read in the System Settings thumbnail, so it is left out there.
    if (size.width >= 400.0 && size.height >= 300.0) {
        [self buildPanelInLayer:root size:size];
    }
    [CATransaction commit];

    [self advanceFrame];
}

- (void)buildPanelInLayer:(CALayer *)root size:(NSSize)size {
    NSFont *probe = [NSFont monospacedSystemFontOfSize:100.0 weight:NSFontWeightMedium];
    NSString *longest = [kPanelText stringByAppendingString:@"..."];
    CGFloat textAt100 = [longest sizeWithAttributes:@{NSFontAttributeName : probe}].width;
    CGFloat target = size.width * (size.width > size.height ? 0.48 : 0.9);
    CGFloat fontSize = floor(target / (3.85 + textAt100 / 100.0));
    NSFont *font = [NSFont monospacedSystemFontOfSize:fontSize weight:NSFontWeightMedium];
    CGFloat textWidth = ceil([longest sizeWithAttributes:@{NSFontAttributeName : font}].width);
    CGFloat pad = fontSize * 0.9;
    CGFloat gap = fontSize * 0.58;
    CGFloat iconWidth = fontSize * 1.45;
    CGFloat iconHeight = iconWidth * 10.0 / 18.0;
    CGFloat height = ceil(fontSize * 2.4);
    CGFloat width = ceil(pad * 2.0 + iconWidth + gap + textWidth);

    CGColorRef fill = CreateColor(16.0, 12.0, 28.0, 0.8);
    CGColorRef border = CreateColor(kClaudeRGB[0], kClaudeRGB[1], kClaudeRGB[2], 0.9);
    CGColorRef ink = CreateColor(242.0, 236.0, 230.0, 1.0);

    CALayer *panel = [CALayer layer];
    panel.bounds = CGRectMake(0.0, 0.0, width, height);
    panel.position = CGPointMake(size.width / 2.0, size.height * (230.0 / kStageHeight));
    panel.backgroundColor = fill;
    panel.borderColor = border;
    panel.borderWidth = MAX(1.0, fontSize * 0.05);
    panel.cornerRadius = height * 0.2;

    CGImageRef iconImage = SIClawdSpaceCreateClawd(MAX(1.0, round(iconWidth / kClawdColumns * [self backingScale])),
                                                   NO, 0.0, 1.0);
    CALayer *icon = [CALayer layer];
    icon.contents = (__bridge id)iconImage;
    icon.magnificationFilter = kCAFilterNearest;
    icon.frame = CGRectMake(pad, (height - iconHeight) / 2.0, iconWidth, iconHeight);
    CGImageRelease(iconImage);
    [panel addSublayer:icon];

    CATextLayer *text = [CATextLayer layer];
    text.font = (__bridge CFTypeRef)font;
    text.fontSize = fontSize;
    text.foregroundColor = ink;
    text.alignmentMode = kCAAlignmentLeft;
    text.contentsScale = [self backingScale];
    CGFloat lineHeight = ceil(font.ascender - font.descender + font.leading);
    text.frame = CGRectMake(pad + iconWidth + gap, (height - lineHeight) / 2.0, textWidth + 2.0, lineHeight);
    [panel addSublayer:text];

    CGColorRelease(fill);
    CGColorRelease(border);
    CGColorRelease(ink);
    [root addSublayer:panel];
    self.panel = panel;
    self.panelText = text;
}

- (void)advanceFrame {
    if (self.sceneReleased || self.stage == nil) {
        return;
    }
    CFTimeInterval time = fmod(CACurrentMediaTime() - self.timeOrigin, kLoop);
    CGFloat wave = 2.0 * M_PI * time / kLoop;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    // Satellite: a slow float and sway, in image coordinates, converted to y up.
    CGFloat dx = 14.0 * sin(wave + 0.4);
    CGFloat dy = 26.0 * sin(wave);
    CGFloat sway = 0.7 * sin(wave + 1.1) * M_PI / 180.0;
    self.satellite.position = SIClawdSpaceUp(kSatelliteX + kSatelliteWidth / 2.0 + dx,
                                             kSatelliteY + kSatelliteHeight / 2.0 + dy, kStageHeight);
    self.satellite.transform = CATransform3DMakeRotation(-sway, 0.0, 0.0, 1.0);

    CGFloat glintPhase = fmod(time - kGlintStart + kLoop, kLoop);
    if (glintPhase < kGlintLength) {
        CGFloat e = glintPhase / kGlintLength;
        e = e * e * (3.0 - 2.0 * e);
        CGFloat axisX = 0.83;
        CGFloat axisY = -0.56;
        CGFloat from = kGoldMinX * axisX + kGoldMaxY * axisY - 400.0;
        CGFloat to = kGoldMaxX * axisX + kGoldMinY * axisY + 400.0;
        CGFloat centerX = (kGoldMinX + kGoldMaxX) / 2.0;
        CGFloat centerY = (kGoldMinY + kGoldMaxY) / 2.0;
        CGFloat shift = from + (to - from) * e - (centerX * axisX + centerY * axisY);
        CGPoint bandCenter = SIClawdSpaceUp(centerX + axisX * shift, centerY + axisY * shift, kSatelliteHeight);
        CGFloat angle = -atan2(axisY, axisX);
        // The highlight stays fixed on the satellite while its band moves: undo the band's rotation and offset.
        CGPoint mirrorCenter = SIClawdSpaceUp(centerX, centerY, kSatelliteHeight);
        CGFloat vx = mirrorCenter.x - bandCenter.x;
        CGFloat vy = mirrorCenter.y - bandCenter.y;
        CGFloat localX = cos(-angle) * vx - sin(-angle) * vy;
        CGFloat localY = sin(-angle) * vx + cos(-angle) * vy;
        for (NSInteger i = 0; i < (NSInteger)self.glintBands.count; i++) {
            CALayer *band = self.glintBands[i];
            band.position = bandCenter;
            band.transform = CATransform3DMakeRotation(angle, 0.0, 0.0, 1.0);
            band.hidden = NO;
            CALayer *highlight = self.glintHighlights[i];
            highlight.position = CGPointMake(kGlintBandWidth[i] / 2.0 + localX, kGlintBandLength / 2.0 + localY);
            highlight.transform = CATransform3DMakeRotation(-angle, 0.0, 0.0, 1.0);
        }
    } else {
        for (CALayer *band in self.glintBands) {
            band.hidden = YES;
        }
    }

    for (NSInteger i = 0; i < (NSInteger)self.beacons.count; i++) {
        CGFloat local = fmod(time + kBeaconOffset[i], kBeaconPeriod[i]);
        CGFloat level = local < kBeaconDuration[i] ? 1.0 - local / kBeaconDuration[i] : 0.0;
        CALayer *beacon = self.beacons[i];
        beacon.hidden = level <= 0.02;
        CGFloat side = kBeaconRadius[i] * 9.0 * (0.35 + 0.65 * level);
        beacon.bounds = CGRectMake(0.0, 0.0, side, side);
    }

    for (NSInteger i = 0; i < (NSInteger)self.rockLayers.count; i++) {
        SIClawdSpaceRock rock = _rocks[i];
        CGFloat progress = time / kLoop * rock.passes + rock.phase;
        NSInteger pass = ((NSInteger)floor(progress)) % rock.passes;
        CGFloat along = progress - floor(progress);
        CGFloat radians = rock.angle * M_PI / 180.0;
        CGFloat dirX = cos(radians);
        CGFloat dirY = sin(radians);
        CGFloat offset = rock.offsets[pass];
        CGFloat distance = (along - 0.5) * rock.span;
        CGFloat x = kStageWidth / 2.0 - dirY * offset + dirX * distance;
        CGFloat y = kStageHeight / 2.0 + dirX * offset + dirY * distance;
        self.rockLayers[i].position = SIClawdSpaceUp(x, y, kStageHeight);
        CGFloat spin = (rock.rotation0 + rock.spin * along) * M_PI / 180.0;
        self.rockBodies[i].transform = CATransform3DMakeRotation(-spin, 0.0, 0.0, 1.0);
    }

    if (self.panelText != nil) {
        NSInteger dots = 1 + ((NSInteger)floor(time / kDotStep)) % 3;
        if (dots != self.panelDots) {
            self.panelDots = dots;
            self.panelText.string = [kPanelText stringByPaddingToLength:kPanelText.length + (NSUInteger)dots
                                                            withString:@"."
                                                       startingAtIndex:0];
        }
    }
    [CATransaction commit];
}

@end
