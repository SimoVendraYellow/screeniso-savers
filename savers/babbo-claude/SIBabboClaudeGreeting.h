#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

// "Ho Ho Ho!" in candy-cane stripes with snow on top, and "Buon Natale" in gold script below it, laid out for a
// view of `viewSize` points. The image covers the top band of the view, full width, at `scale` pixels per point;
// `bandHeight` receives its height in points. The caller releases it; NULL if drawing failed.
CGImageRef _Nullable SIBabboClaudeCreateGreeting(CGSize viewSize, CGFloat scale, CGFloat *bandHeight);

NS_ASSUME_NONNULL_END
