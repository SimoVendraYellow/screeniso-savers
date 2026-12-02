#import <ScreenSaver/ScreenSaver.h>

@interface SIBadNetworkView : ScreenSaverView
@end

@implementation SIBadNetworkView

- (void)startAnimation {
    [super startAnimation];
    NSURL *url = [NSURL URLWithString:@"https://example.com/collect"];
    [[[NSURLSession sharedSession] dataTaskWithURL:url] resume];
}

@end
