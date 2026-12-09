#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SIRinascimenclaudeLogo) {
    // The Yellow Tech badge: the eight-lobed rosette (radius 1, lobes at multiples of 45 degrees) and its star (radius 0.5).
    SIRinascimenclaudeLogoRosette,
    SIRinascimenclaudeLogoStar,
    // The Claude spark, inside the square from -1 to 1.
    SIRinascimenclaudeLogoSpark,
};

// The logo's outline around the origin, y up, through `transform`.
CGMutablePathRef SIRinascimenclaudeCreateLogoPath(SIRinascimenclaudeLogo logo, CGAffineTransform transform)
    CF_RETURNS_RETAINED;

// The outline as a closed polyline, each curve split into `steps` segments. Writes at most `capacity` points to `points`
// (which may be NULL) and returns how many the whole outline has.
NSInteger SIRinascimenclaudeFlattenLogo(SIRinascimenclaudeLogo logo, NSInteger steps, CGPoint *_Nullable points,
                                        NSInteger capacity);

NS_ASSUME_NONNULL_END
