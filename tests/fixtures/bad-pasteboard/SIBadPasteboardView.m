#import <ScreenSaver/ScreenSaver.h>

@interface SIBadPasteboardView : ScreenSaverView
@end

@implementation SIBadPasteboardView

- (void)startAnimation {
    [super startAnimation];
    self.toolTip = [[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString];
}

@end
