// Minimal iOS app that loads XSSModMenu.dylib at launch and writes the result
// to a file (Documents/dylibtest-result.txt) — file-based, no log capture needed.
// If the dylib loads + its constructor runs without crashing, the test passes.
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

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
@end

@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    // Diagnostic marker: written FIRST, before anything else. If this file
    // exists but no LOADED/FAIL file does, the crash is inside dlopen.
    // If even this file is missing, the app never reached didFinishLaunching.
    writeResult(@"STARTED: app launched, didFinishLaunching entered");
    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    self.window.backgroundColor = [UIColor whiteColor];
    [self.window makeKeyAndVisible];
    NSString *dylibPath = [[NSBundle mainBundle] pathForResource:@"XSSModMenu" ofType:@"dylib"];
    if (!dylibPath) {
        writeResult(@"FAIL: dylib not found in bundle");
        return YES;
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
        return YES;
    }
    // dlopen returned — write a marker immediately, so a later crash is
    // distinguishable from a crash inside dlopen (constructor).
    writeResult(@"LOADED: dlopen returned, constructor did not crash");
    // Give the dylib's deferred UI work a moment, then write the result.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSUInteger windowCount = [[UIApplication sharedApplication].windows count];
        writeResult([NSString stringWithFormat:@"PASS: dylib loaded, constructor ran, 2s elapsed, app still alive, windows=%lu", (unsigned long)windowCount]);
    });
    return YES;
}
@end

int main(int argc, char * argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
