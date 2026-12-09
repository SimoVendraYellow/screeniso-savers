#import <QuartzCore/QuartzCore.h>

NS_ASSUME_NONNULL_BEGIN

// Where the sack is at a given time, in scene points (y up), and how long ago the sack passed a given x.
typedef CGPoint (^SIBabboClaudeSackAt)(CFTimeInterval time);
typedef CFTimeInterval (^SIBabboClaudeSincePassing)(CGFloat x, CFTimeInterval now);

// The two Yellow Tech buildings and the presents Santa Clawd drops into their chimneys as he flies over.
@interface SIBabboClaudeDelivery : NSObject

// Adds, in this order, the falling presents, the buildings (which hide a present once it is inside the chimney) and
// the glow at each chimney mouth. `groundHeight` is where the snow ends; `cell` the reindeer cell, for the presents.
- (instancetype)initWithScene:(CALayer *)scene
                         size:(CGSize)size
                 groundHeight:(CGFloat)groundHeight
                         cell:(CGFloat)cell
                   cellPixels:(size_t)cellPixels
                        scale:(CGFloat)scale NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

// Moves the presents. `speed` is the sleigh's speed in points per second.
- (void)updateAtTime:(CFTimeInterval)now
         sleighSpeed:(CGFloat)speed
              sackAt:(SIBabboClaudeSackAt)sackAt
        sincePassing:(SIBabboClaudeSincePassing)sincePassing;

@end

NS_ASSUME_NONNULL_END
