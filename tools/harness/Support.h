// Helpers of the offscreen harness. Adapted from Saver/Harness/Support.h of screen-iso.
#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

extern int gFailures;
extern FILE *_Nullable gReport;

void Check(BOOL condition, NSString *message);

@interface Frame : NSObject
@property(nonatomic) size_t width;
@property(nonatomic) size_t height;
@property(nonatomic) size_t bytesPerRow;
@property(nonatomic, strong) NSMutableData *pixels;

- (const uint8_t *)pixelAtX:(size_t)x y:(size_t)y;
- (BOOL)writePNG:(NSString *)path;
@end

// Draws what is pending, then renders the view's layer tree into an sRGB bitmap at `scale` pixels per point.
Frame *Render(NSView *view, CGFloat scale);

double Luminance(const uint8_t *pixel);
double ProcessCPUSeconds(void);

// Loads the bundle and checks its identifier and principal class; Nil after a failed check.
Class _Nullable LoadSaverClass(NSString *bundlePath, NSString *identifier, NSString *className);

NS_ASSUME_NONNULL_END
