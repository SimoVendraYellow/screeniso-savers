#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

// Where the presents go, in points inside a building image (y up): the middle of the chimney's mouth and its width.
typedef struct {
    CGPoint chimneyMouth;
    CGFloat chimneyWidth;
} SIBabboClaudeRoof;

// A Yellow Tech office at night: lit windows, snow on the roof, a chimney, and a rooftop sign with the yellow star
// and the name. `body` is the building without roof and sign, in points; `imageSize` receives the whole image's size
// (the body sits at its bottom, centred) and `roof` the chimney. The caller releases it; NULL if drawing failed.
CGImageRef _Nullable SIBabboClaudeCreateBuilding(CGSize body, NSInteger floors, CGFloat scale, uint32_t seed,
                                                 CGSize *imageSize, SIBabboClaudeRoof *roof);

// A wrapped present in pixel art, kSIBabboClaudePresentCells cells square; `variant` picks the paper and ribbon.
enum { kSIBabboClaudePresentCells = 7 };
CGImageRef _Nullable SIBabboClaudeCreatePresent(size_t cellPixels, NSInteger variant);

// A present `tau` seconds after it left the sack at `release`, falling into the chimney mouth at `mouth`. It shrinks
// as it goes in, then keeps falling out of sight behind the chimney; `puff` is the glow at the mouth as it enters.
typedef struct {
    CGPoint position;
    CGFloat scale;
    CGFloat rotation;
    CGFloat puff;
    BOOL visible;
} SIBabboClaudeDrop;

extern const CFTimeInterval kSIBabboClaudeFallTime;
extern const CFTimeInterval kSIBabboClaudeDropLife;
SIBabboClaudeDrop SIBabboClaudeDropAt(CGPoint release, CGPoint mouth, CFTimeInterval tau, CGFloat spin);

NS_ASSUME_NONNULL_END
