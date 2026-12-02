#import <ScreenSaver/ScreenSaver.h>

@interface NSColor (SIBadCategory)
+ (NSColor *)si_fixtureColor;
@end

@implementation NSColor (SIBadCategory)
+ (NSColor *)si_fixtureColor {
    return [NSColor redColor];
}
@end

@interface SIBadCategoryView : ScreenSaverView
@end

@implementation SIBadCategoryView

- (void)startAnimation {
    [super startAnimation];
    self.layer.backgroundColor = [NSColor si_fixtureColor].CGColor;
}

@end
