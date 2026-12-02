// Minimal iOS app that loads XSSModMenu.dylib at launch and writes the result
// to a file (Documents/dylibtest-result.txt) — file-based, no log capture needed.
// If the dylib loads + its constructor runs without crashing, the test passes.
//
// NOTE: uses the UIScene lifecycle (TN3187). Apps built with the latest SDK
// must adopt scenes "or they fail to launch" — in iOS 27 the app "shows its
// launch screen then quits" with "UIScene life cycle is required for apps
// built with this SDK". The pre-scene AppDelegate-only version died within
// 0.5s of launch with no heartbeat, which matches that failure exactly.
#import <UIKit/UIKit.h>
#import <dlfcn.h>

static void writeResult(NSString *text) {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *file = [[paths firstObject] stringByAppendingPathComponent:@"dylibtest-result.txt"];
    [text writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static void appendHeartbeat(NSString *text) {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *file = [[paths firstObject] stringByAppendingPathComponent:@"heartbeat.txt"];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:file];
    if (!fh) {
        [text writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
    } else {
        [fh seekToEndOfFile];
        [fh writeData:[[text stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    }
}

@interface SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (strong, nonatomic) UIWindow *window;
@end

@implementation SceneDelegate
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    UIWindowScene *ws = (UIWindowScene *)scene;
    // Diagnostic marker: written FIRST, before anything else. If this file
    // exists but no LOADED/FAIL file does, the crash is inside dlopen.
    // If even this file is missing, the scene never connected.
    writeResult(@"STARTED: scene connected, willConnectToSession entered");
    self.window = [[UIWindow alloc] initWithWindowScene:ws];
    UIViewController *vc = [[UIViewController alloc] init];
    vc.view.backgroundColor = [UIColor whiteColor];
    self.window.rootViewController = vc;
    [self.window makeKeyAndVisible];
    NSString *dylibPath = [[NSBundle mainBundle] pathForResource:@"XSSModMenu" ofType:@"dylib"];
    if (!dylibPath) {
        writeResult(@"FAIL: dylib not found in bundle");
        return;
    }
    // Heartbeat: every 0.5s, append a timestamp. Tells us exactly when the
    // app died (last heartbeat) vs. when the 2s dispatches fire.
    __block int beat = 0;
    [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
        appendHeartbeat([NSString stringWithFormat:@"beat %d t=%.1fs", ++beat, beat * 0.5]);
        if (beat >= 20) [t invalidate];
    }];
    // dlopen the dylib (RTLD_LAZY: defer symbol resolution, closer to how
    // LC_LOAD_DYLIB loads the dylib in the real game).
    void *handle = dlopen([dylibPath UTF8String], RTLD_LAZY);
    if (!handle) {
        writeResult([NSString stringWithFormat:@"FAIL: dlopen failed: %s", dlerror()]);
        return;
    }
    // dlopen returned — write a marker immediately, so a later crash is
    // distinguishable from a crash inside dlopen (constructor).
    writeResult(@"LOADED: dlopen returned, constructor did not crash");
    // Give the dylib's deferred UI work a moment, then write the result.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSUInteger windowCount = [[UIApplication sharedApplication].windows count];
        writeResult([NSString stringWithFormat:@"PASS: dylib loaded, constructor ran, 2s elapsed, app still alive, windows=%lu", (unsigned long)windowCount]);
    });
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation AppDelegate
- (UISceneConfiguration *)application:(UIApplication *)application configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *config = [[UISceneConfiguration alloc] initWithName:@"Default Configuration" sessionRole:connectingSceneSession.role];
    config.delegateClass = [SceneDelegate class];
    return config;
}
@end

int main(int argc, char * argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
