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

NS_ASSUME_NONNULL_END
