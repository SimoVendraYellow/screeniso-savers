#import "SI__PASCAL__View.h"

#import <QuartzCore/QuartzCore.h>
#import <math.h>

// Frames come from our own timer: on macOS 26 legacyScreenSaver calls animateOneFrame at an unreliable pace.
static const NSTimeInterval kFrameInterval = 1.0 / 30.0;

// legacyScreenSaver often skips stopAnimation and keeps the view alive after the saver ends: this notification is the
// reliable signal to stop and drop the layers.
static NSString *const kWillStopNotification = @"com.apple.screensaver.willstop";

enum { kBlobCount = 4 };

// Each blob drifts on its own curve: speed of the horizontal and vertical motion, phase, colour.
static const CGFloat kBlobSpeedX[kBlobCount] = {0.050, 0.037, 0.061, 0.029};
static const CGFloat kBlobSpeedY[kBlobCount] = {0.043, 0.055, 0.031, 0.047};
static const CGFloat kBlobPhase[kBlobCount] = {0.0, 1.7, 3.1, 4.6};
static const CGFloat kBlobRGB[kBlobCount][3] = {
    {242.0, 84.0, 45.0},
    {245.0, 166.0, 35.0},
    {124.0, 92.0, 255.0},
    {38.0, 166.0, 154.0},
};

static CGColorRef CreateColor(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) {
    return CGColorCreateSRGB(red / 255.0, green / 255.0, blue / 255.0, alpha);
}

@interface SI__PASCAL__View ()
@property(nonatomic, strong, nullable) NSTimer *frameTimer;
@property(nonatomic, strong, nullable) id<NSObject> willStopObserver;
@property(nonatomic, strong) NSDateFormatter *clockFormatter;
@property(nonatomic, copy) NSArray<CAGradientLayer *> *blobs;
@property(nonatomic, strong, nullable) CATextLayer *clock;
@property(nonatomic) CFTimeInterval timeOrigin;
@property(nonatomic) BOOL sceneReleased;
@end

@implementation SI__PASCAL__View

- (instancetype)initWithFrame:(NSRect)frame isPreview:(BOOL)isPreview {
    self = [super initWithFrame:frame isPreview:isPreview];
    if (self == nil) {
        return nil;
    }
    self.wantsLayer = YES;
    self.animationTimeInterval = kFrameInterval;

    _clockFormatter = [[NSDateFormatter alloc] init];
    _clockFormatter.dateFormat = @"HH:mm";
    _blobs = @[];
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
    self.clock.contentsScale = [self backingScale];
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
    for (CALayer *blob in self.blobs) {
        [blob removeFromSuperlayer];
    }
    [self.clock removeFromSuperlayer];
    [CATransaction commit];
    self.blobs = @[];
    self.clock = nil;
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
    CGColorRef background = CreateColor(10.0, 10.0, 12.0, 1.0);
    root.backgroundColor = background;
    CGColorRelease(background);

    CGFloat diameter = MAX(size.width, size.height) * 0.9;
    NSMutableArray<CAGradientLayer *> *blobs = [NSMutableArray arrayWithCapacity:kBlobCount];
    for (NSUInteger i = 0; i < kBlobCount; i++) {
        CGColorRef inner = CreateColor(kBlobRGB[i][0], kBlobRGB[i][1], kBlobRGB[i][2], 0.55);
        CGColorRef outer = CreateColor(kBlobRGB[i][0], kBlobRGB[i][1], kBlobRGB[i][2], 0.0);
        CAGradientLayer *blob = [CAGradientLayer layer];
        blob.type = kCAGradientLayerRadial;
        blob.colors = @[ (__bridge id)inner, (__bridge id)outer ];
        blob.startPoint = CGPointMake(0.5, 0.5);
        blob.endPoint = CGPointMake(1.0, 1.0);
        blob.bounds = CGRectMake(0.0, 0.0, diameter, diameter);
        CGColorRelease(inner);
        CGColorRelease(outer);
        [root addSublayer:blob];
        [blobs addObject:blob];
    }
    self.blobs = blobs;

    CGColorRef ivory = CreateColor(242.0, 239.0, 230.0, 0.92);
    CATextLayer *clock = [CATextLayer layer];
    CGFloat fontSize = floor(MIN(size.height * 0.18, size.width * 0.17));
    clock.font = (__bridge CFTypeRef)[NSFont monospacedDigitSystemFontOfSize:fontSize weight:NSFontWeightUltraLight];
    clock.fontSize = fontSize;
    clock.foregroundColor = ivory;
    clock.alignmentMode = kCAAlignmentCenter;
    clock.contentsScale = [self backingScale];
    clock.bounds = CGRectMake(0.0, 0.0, size.width, ceil(fontSize * 1.25));
    clock.position = CGPointMake(size.width / 2.0, size.height / 2.0);
    CGColorRelease(ivory);
    [root addSublayer:clock];
    self.clock = clock;
    [CATransaction commit];

    [self advanceFrame];
}

- (void)advanceFrame {
    if (self.sceneReleased || self.blobs.count == 0) {
        return;
    }
    NSSize size = self.bounds.size;
    CFTimeInterval time = CACurrentMediaTime() - self.timeOrigin;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < self.blobs.count; i++) {
        CGFloat x = 0.5 + 0.38 * sin(time * kBlobSpeedX[i] * 2.0 * M_PI + kBlobPhase[i]);
        CGFloat y = 0.5 + 0.34 * cos(time * kBlobSpeedY[i] * 2.0 * M_PI + kBlobPhase[i] * 1.3);
        self.blobs[i].position = CGPointMake(x * size.width, y * size.height);
    }
    NSString *now = [self.clockFormatter stringFromDate:[NSDate date]];
    if (![now isEqualToString:self.clock.string]) {
        self.clock.string = now;
    }
    [CATransaction commit];
}

@end
