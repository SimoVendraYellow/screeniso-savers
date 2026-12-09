#import "SIBabboClaudeDelivery.h"
#import "SIBabboClaudeTown.h"

#import <math.h>

// Two buildings (the second lower, where the flight path dips): where their middle stands (fraction of the view width), how wide and tall the body is (in units of
// the base width) and how many floors.
enum { kBuildingCount = 2, kDropsPerChimney = 2 };
static const CGFloat kBuildingX[kBuildingCount] = {0.30, 0.68};
static const CGFloat kBuildingWidth[kBuildingCount] = {1.0, 0.85};
static const CGFloat kBuildingHeight[kBuildingCount] = {1.15, 0.75};
static const NSInteger kBuildingFloors[kBuildingCount] = {6, 4};
static const CFTimeInterval kDropStagger = 0.28;  // seconds between the presents for the same chimney
static const CGFloat kThrowSpeed = 0.7;           // share of the sleigh's speed a present keeps as it falls
static const CGFloat kSpin = 5.0;                 // radians of tumbling over a fall

@interface SIBabboClaudeDelivery ()
@property(nonatomic, copy) NSArray<CALayer *> *presents;
@property(nonatomic, copy) NSArray<CALayer *> *puffs;
@end

@implementation SIBabboClaudeDelivery {
    CGPoint _mouths[kBuildingCount];
}

- (instancetype)initWithScene:(CALayer *)scene
                         size:(CGSize)size
                 groundHeight:(CGFloat)groundHeight
                         cell:(CGFloat)cell
                   cellPixels:(size_t)cellPixels
                        scale:(CGFloat)scale {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _presents = [self addPresentsToScene:scene cell:cell cellPixels:cellPixels];
    [self addBuildingsToScene:scene size:size groundHeight:groundHeight scale:scale];
    _puffs = [self addPuffsToScene:scene diameter:cell * 9.0];
    return self;
}

- (NSArray<CALayer *> *)addPresentsToScene:(CALayer *)scene cell:(CGFloat)cell cellPixels:(size_t)cellPixels {
    NSMutableArray<CALayer *> *presents = [NSMutableArray arrayWithCapacity:kBuildingCount * kDropsPerChimney];
    CGFloat side = kSIBabboClaudePresentCells * cell;
    for (NSInteger i = 0; i < kBuildingCount * kDropsPerChimney; i++) {
        CGImageRef image = SIBabboClaudeCreatePresent(cellPixels, i);
        CALayer *present = [CALayer layer];
        present.bounds = CGRectMake(0.0, 0.0, side, side);
        present.contents = (__bridge id)image;
        present.magnificationFilter = kCAFilterNearest;
        present.hidden = YES;
        CGImageRelease(image);
        [scene addSublayer:present];
        [presents addObject:present];
    }
    return presents;
}

- (void)addBuildingsToScene:(CALayer *)scene size:(CGSize)size groundHeight:(CGFloat)groundHeight scale:(CGFloat)scale {
    CGFloat unit = MIN(size.width * 0.13, size.height * 0.2);
    CGFloat base = groundHeight * 0.25;
    for (NSInteger i = 0; i < kBuildingCount; i++) {
        CGSize body = CGSizeMake(round(unit * kBuildingWidth[i]), round(unit * kBuildingHeight[i]));
        CGSize imageSize = CGSizeZero;
        SIBabboClaudeRoof roof;
        CGImageRef image =
            SIBabboClaudeCreateBuilding(body, kBuildingFloors[i], scale, 4242u + (uint32_t)i * 97u, &imageSize, &roof);
        CGFloat left = round(size.width * kBuildingX[i] - imageSize.width / 2.0);
        CALayer *building = [CALayer layer];
        building.frame = CGRectMake(left, base, imageSize.width, imageSize.height);
        building.contents = (__bridge id)image;
        CGImageRelease(image);
        [scene addSublayer:building];
        _mouths[i] = CGPointMake(left + roof.chimneyMouth.x, base + roof.chimneyMouth.y);
    }
}

- (NSArray<CALayer *> *)addPuffsToScene:(CALayer *)scene diameter:(CGFloat)diameter {
    NSMutableArray<CALayer *> *puffs = [NSMutableArray arrayWithCapacity:kBuildingCount];
    CGColorRef inner = CGColorCreateSRGB(1.0, 0.9, 0.55, 0.9);
    CGColorRef outer = CGColorCreateSRGB(1.0, 0.9, 0.55, 0.0);
    for (NSInteger i = 0; i < kBuildingCount; i++) {
        CAGradientLayer *puff = [CAGradientLayer layer];
        puff.type = kCAGradientLayerRadial;
        puff.colors = @[ (__bridge id)inner, (__bridge id)outer ];
        puff.startPoint = CGPointMake(0.5, 0.5);
        puff.endPoint = CGPointMake(1.0, 1.0);
        puff.bounds = CGRectMake(0.0, 0.0, diameter, diameter);
        puff.position = _mouths[i];
        puff.opacity = 0.0;
        [scene addSublayer:puff];
        [puffs addObject:puff];
    }
    CGColorRelease(inner);
    CGColorRelease(outer);
    return puffs;
}

- (void)updateAtTime:(CFTimeInterval)now
         sleighSpeed:(CGFloat)speed
              sackAt:(SIBabboClaudeSackAt)sackAt
        sincePassing:(SIBabboClaudeSincePassing)sincePassing {
    for (NSInteger i = 0; i < kBuildingCount; i++) {
        // Let go early enough that the present, carried forward by the sleigh's speed, falls into the chimney.
        CGFloat releaseX = _mouths[i].x - speed * kThrowSpeed * kSIBabboClaudeFallTime;
        CFTimeInterval first = sincePassing(releaseX, now);
        CGFloat puff = 0.0;
        for (NSInteger j = 0; j < kDropsPerChimney; j++) {
            CFTimeInterval tau = first - j * kDropStagger;
            CALayer *present = self.presents[(NSUInteger)(i * kDropsPerChimney + j)];
            CGFloat spin = (j % 2 == 0 ? 1.0 : -1.0) * kSpin;
            SIBabboClaudeDrop drop = SIBabboClaudeDropAt(sackAt(now - tau), _mouths[i], tau, spin);
            present.hidden = !drop.visible;
            if (drop.visible) {
                present.position = drop.position;
                present.transform = CATransform3DScale(CATransform3DMakeRotation(drop.rotation, 0.0, 0.0, 1.0),
                                                       drop.scale, drop.scale, 1.0);
            }
            puff = MAX(puff, drop.puff);
        }
        self.puffs[(NSUInteger)i].opacity = (float)puff;
    }
}

@end
