// Minimal iOS app that loads XSSModMenu.dylib at launch and logs the result.
// If the dylib loads + its constructor runs without crashing, the test passes.
#import <UIKit/UIKit.h>
#import <dlfcn.h>

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
@end

@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    self.window.backgroundColor = [UIColor whiteColor];
    [self.window makeKeyAndVisible];
    NSLog(@"[DylibTest] App launched. Loading XSSModMenu.dylib...");
    // The dylib is bundled in the app; dlopen it.
    NSString *dylibPath = [[NSBundle mainBundle] pathForResource:@"XSSModMenu" ofType:@"dylib"];
    if (!dylibPath) {
        NSLog(@"[DylibTest] FAIL: dylib not found in bundle");
        return YES;
    }
    NSLog(@"[DylibTest] dylib path: %@", dylibPath);
    void *handle = dlopen([dylibPath UTF8String], RTLD_NOW);
    if (!handle) {
        NSLog(@"[DylibTest] FAIL: dlopen failed: %s", dlerror());
        return YES;
    }
    NSLog(@"[DylibTest] dlopen OK. Constructor ran (if it crashed, we would not be here).");
    // Give the dylib's deferred UI work a moment, then log the menu state.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSLog(@"[DylibTest] PASS: dylib loaded, constructor ran, 2s elapsed, app still alive.");
        // List windows to see if the dylib created its floating button window.
        NSLog(@"[DylibTest] UIApplication windows count: %lu", (unsigned long)[[UIApplication sharedApplication].windows count]);
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            NSLog(@"[DylibTest] window: level=%f frame=%@ hidden=%d", w.windowLevel, NSStringFromCGRect(w.frame), w.hidden);
        }
    });
    return YES;
}
@end

int main(int argc, char * argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
