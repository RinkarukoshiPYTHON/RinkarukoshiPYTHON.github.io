// XSSModMenu.mm — XSS Mod Menu v1 for NBA 2K20 iOS
//
// What it does:
//   - UIKit overlay menu (floating button + toggle list) above the game.
//   - Hooks the GameData_Get* rule getters to force rule values
//     (no fatigue, no injuries, no shot clock, etc.).
//   - Scoreboard control buttons (call Overlay / Scorebug primitives).
//
// What it does NOT do (v1):
//   - Move the scoreboard (no position function exists in the binary).
//   - VC / OVR / unlocks (no native setters; Phase 2 = memory edit).
//   - Load .ROS rosters (no loader exists).
//   - Change the shot meter (data-driven from gamedata.iff).
//
// Build: compile as a dynamic library (dylib) for arm64 iOS.
//   clang -arch arm64 -dynamiclib -framework UIKit -framework Foundation
//         -o XSSModMenu.dylib XSSModMenu.mm
//   (GitHub Actions macOS runner. See build-dylib.yml.)
// Inject: add LC_LOAD_DYLIB for @rpath/XSSModMenu.dylib, copy the dylib to
//   Payload/NBA 2K20.app/Frameworks/XSSModMenu.dylib.
//
// NOTE on return types: the GameData_Get* getters are tiny (~10-20 bytes) and
// take no parameters (mangled suffix 'v'). Their return type is assumed BOOL
// (rule flags are 0/1). If a getter returns int, the hook returning NO (0) is
// still correct for "disable this rule". Verified by disassembly before shipping.

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <substrate.h>

// ---------------------------------------------------------------------------
// Rule toggles — hook GameData_Get* getters
// ---------------------------------------------------------------------------
// Each getter takes no arguments and returns a rule flag (BOOL/int 0/1).
// When the toggle is ON, the hook forces NO (rule disabled).
// When OFF, it calls the original.

typedef BOOL (*RuleGetter)(void);

static BOOL gNoFatigue   = NO;
static BOOL gNoInjuries  = NO;
static BOOL gNoShotClock = NO;
static BOOL gNoGoaltending = NO;
static BOOL gNoTraveling = NO;
static BOOL gNoThreeSec  = NO;
static BOOL gNoCharging  = NO;
static BOOL gNoDoubleDribble = NO;

static RuleGetter orig_GetFatigue = NULL;
static RuleGetter orig_GetInjuries = NULL;
static RuleGetter orig_GetShotClock = NULL;
static RuleGetter orig_GetGoaltending = NULL;
static RuleGetter orig_GetTraveling = NULL;
static RuleGetter orig_GetThreeSecondsInKey = NULL;
static RuleGetter orig_GetChargingRule = NULL;
static RuleGetter orig_GetDoubleDribble = NULL;

static BOOL hooked_GetFatigue(void) {
    if (gNoFatigue) return NO;
    return orig_GetFatigue ? orig_GetFatigue() : YES;
}
static BOOL hooked_GetInjuries(void) {
    if (gNoInjuries) return NO;
    return orig_GetInjuries ? orig_GetInjuries() : YES;
}
static BOOL hooked_GetShotClock(void) {
    if (gNoShotClock) return NO;
    return orig_GetShotClock ? orig_GetShotClock() : YES;
}
static BOOL hooked_GetGoaltending(void) {
    if (gNoGoaltending) return NO;
    return orig_GetGoaltending ? orig_GetGoaltending() : YES;
}
static BOOL hooked_GetTraveling(void) {
    if (gNoTraveling) return NO;
    return orig_GetTraveling ? orig_GetTraveling() : YES;
}
static BOOL hooked_GetThreeSecondsInKey(void) {
    if (gNoThreeSec) return NO;
    return orig_GetThreeSecondsInKey ? orig_GetThreeSecondsInKey() : YES;
}
static BOOL hooked_GetChargingRule(void) {
    if (gNoCharging) return NO;
    return orig_GetChargingRule ? orig_GetChargingRule() : YES;
}
static BOOL hooked_GetDoubleDribble(void) {
    if (gNoDoubleDribble) return NO;
    return orig_GetDoubleDribble ? orig_GetDoubleDribble() : YES;
}

static void installRuleHooks(void) {
    // MSHookFunction lives in CydiaSubstrate. It must be resolved at runtime
    // and checked — calling a NULL function pointer would crash the game on
    // launch if Substrate is not loaded yet. If it is missing, skip all
    // hooks gracefully (menu still shows, toggles just do nothing).
    typedef void (*MSHookFunction_t)(void *symbol, void *hook, void **orig);
    MSHookFunction_t hookFn = (MSHookFunction_t)dlsym(RTLD_DEFAULT, "MSHookFunction");
    if (!hookFn) return;
    // Mangled C++ names (from the binary symtab, verified 2026-12-02).
    struct { const char *sym; void *hook; void **orig; } hooks[] = {
        { "_Z19GameData_GetFatiguev",          (void *)hooked_GetFatigue,          (void **)&orig_GetFatigue },
        { "_Z20GameData_GetInjuriesv",         (void *)hooked_GetInjuries,         (void **)&orig_GetInjuries },
        { "_Z21GameData_GetShotClockv",        (void *)hooked_GetShotClock,        (void **)&orig_GetShotClock },
        { "_Z23GameData_GetGoaltendingv",      (void *)hooked_GetGoaltending,      (void **)&orig_GetGoaltending },
        { "_Z21GameData_GetTravelingv",        (void *)hooked_GetTraveling,        (void **)&orig_GetTraveling },
        { "_Z29GameData_GetThreeSecondsInKeyv",(void *)hooked_GetThreeSecondsInKey,(void **)&orig_GetThreeSecondsInKey },
        { "_Z24GameData_GetChargingRulev",     (void *)hooked_GetChargingRule,     (void **)&orig_GetChargingRule },
        { "_Z25GameData_GetDoubleDribblev",    (void *)hooked_GetDoubleDribble,    (void **)&orig_GetDoubleDribble },
    };
    for (unsigned i = 0; i < sizeof(hooks)/sizeof(hooks[0]); i++) {
        void *sym = dlsym(RTLD_DEFAULT, hooks[i].sym);
        if (sym) {
            hookFn(sym, hooks[i].hook, hooks[i].orig);
        }
    }
}

// ---------------------------------------------------------------------------
// Scoreboard control — call Overlay / Scorebug primitives
// ---------------------------------------------------------------------------
// WARNING: the DirectorPrimitive calling convention (mangled suffix EPdi =
// pointer + int) is NOT yet confirmed. These are declared with the best-guess
// signature (void *ctx, int arg). If the buttons do nothing in-game, the
// parameters need runtime discovery. The rule toggles above are the v1 core;
// these buttons are best-effort.
typedef void (*DirectorPrimitiveFn)(void *, int);

static DirectorPrimitiveFn getPrimitive(const char *mangled) {
    return (DirectorPrimitiveFn)dlsym(RTLD_DEFAULT, mangled);
}

static void scoreboardDismissAll(void) {
    DirectorPrimitiveFn fn = getPrimitive(
        "_ZN19DIRECTOR_PRIMITIVES36DirectorPrimitive_Overlay_DismissAllEPdi");
    if (fn) fn(NULL, 0);
}
static void scoreboardShowStats(void) {
    DirectorPrimitiveFn fn = getPrimitive(
        "_ZN19DIRECTOR_PRIMITIVES36DirectorPrimitive_Scorebug_ShowStatsEPdi");
    if (fn) fn(NULL, 0);
}
static void scoreboardFlyout(void) {
    DirectorPrimitiveFn fn = getPrimitive(
        "_ZN19DIRECTOR_PRIMITIVES36DirectorPrimitive_Scorebug_FlyoutNewEPdi");
    if (fn) fn(NULL, 0);
}

// ---------------------------------------------------------------------------
// Menu UI — UIKit overlay window above the game view
// ---------------------------------------------------------------------------

@interface XSSMenuViewController : UIViewController
@end

@implementation XSSMenuViewController {
    NSMutableArray<UISwitch *> *_switches;
    NSArray<NSString *> *_titles;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.95];
    self.view.layer.cornerRadius = 12;
    self.view.layer.borderColor = [UIColor colorWithRed:0.85 green:0.14 blue:0.14 alpha:1.0].CGColor;
    self.view.layer.borderWidth = 2;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 12, 280, 28)];
    title.text = @"XSS MOD MENU";
    title.textColor = [UIColor colorWithRed:0.85 green:0.14 blue:0.14 alpha:1.0];
    title.font = [UIFont boldSystemFontOfSize:20];
    title.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:title];

    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(0, 40, 280, 16)];
    sub.text = @"NBA 2K20 iOS  •  by MAVS";
    sub.textColor = [UIColor lightGrayColor];
    sub.font = [UIFont systemFontOfSize:11];
    sub.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:sub];

    _titles = @[
        @"No Fatigue", @"No Injuries", @"No Shot Clock",
        @"No Goaltending", @"No Traveling", @"No 3-Second",
        @"No Charging", @"No Double Dribble",
    ];
    _switches = [NSMutableArray array];
    CGFloat y = 66;
    for (NSUInteger i = 0; i < _titles.count; i++) {
        UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(16, y, 190, 30)];
        lab.text = _titles[i];
        lab.textColor = [UIColor whiteColor];
        lab.font = [UIFont systemFontOfSize:15];
        [self.view addSubview:lab];

        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(216, y, 50, 30)];
        sw.tag = (NSInteger)i;
        sw.onTintColor = [UIColor colorWithRed:0.85 green:0.14 blue:0.14 alpha:1.0];
        [sw addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        [self.view addSubview:sw];
        [_switches addObject:sw];
        y += 38;
    }

    // Scoreboard buttons
    NSArray<NSString *> *btnTitles = @[@"Hide All Overlays", @"Show Stats", @"Scorebug Flyout"];
    for (NSUInteger i = 0; i < btnTitles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(16, y, 248, 34);
        [b setTitle:btnTitles[i] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        b.backgroundColor = [UIColor colorWithWhite:0.18 alpha:1.0];
        b.layer.cornerRadius = 8;
        b.tag = 100 + (NSInteger)i;
        [b addTarget:self action:@selector(buttonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:b];
        y += 42;
    }

    UILabel *note = [[UILabel alloc] initWithFrame:CGRectMake(16, y, 248, 30)];
    note.text = @"Scoreboard position cannot be moved (no function in app).";
    note.textColor = [UIColor grayColor];
    note.font = [UIFont systemFontOfSize:10];
    note.numberOfLines = 2;
    [self.view addSubview:note];

    self.preferredContentSize = CGSizeMake(280, y + 40);
}

- (void)toggleChanged:(UISwitch *)sw {
    BOOL on = sw.isOn;
    switch (sw.tag) {
        case 0: gNoFatigue = on; break;
        case 1: gNoInjuries = on; break;
        case 2: gNoShotClock = on; break;
        case 3: gNoGoaltending = on; break;
        case 4: gNoTraveling = on; break;
        case 5: gNoThreeSec = on; break;
        case 6: gNoCharging = on; break;
        case 7: gNoDoubleDribble = on; break;
        default: break;
    }
}

- (void)buttonTapped:(UIButton *)b {
    switch (b.tag) {
        case 100: scoreboardDismissAll(); break;
        case 101: scoreboardShowStats(); break;
        case 102: scoreboardFlyout(); break;
        default: break;
    }
}
@end

// Floating button + menu window
static UIWindow *gMenuWindow = nil;
static UIButton *gFloatButton = nil;

static void showMenu(void) {
    if (gMenuWindow && !gMenuWindow.hidden) return;
    CGRect screen = [UIScreen mainScreen].bounds;
    CGFloat w = 280, h = 480;
    gMenuWindow = [[UIWindow alloc] initWithFrame:CGRectMake((screen.size.width - w)/2,
                                                             (screen.size.height - h)/2, w, h)];
    gMenuWindow.windowLevel = UIWindowLevelAlert + 1;
    XSSMenuViewController *vc = [[XSSMenuViewController alloc] init];
    gMenuWindow.rootViewController = vc;
    gMenuWindow.hidden = NO;
}

static void hideMenu(void) {
    gMenuWindow.hidden = YES;
    gMenuWindow = nil;
}

static void floatTapped(void) {
    if (gMenuWindow && !gMenuWindow.hidden) hideMenu();
    else showMenu();
}

// Bridge so the C function can be a target-action (declared before use)
@interface XSSMenuUIBridge : NSObject
+ (void)floatTapped;
@end
@implementation XSSMenuUIBridge
+ (void)floatTapped { floatTapped(); }
@end

// Retry until the game has a key window (it may not exist 2s after load).
// Plain C function (no self-referential block) — a block that references
// itself without __block captures a garbage pointer and crashes.
static int gMenuUIAttempts = 0;
static void tryInstallMenuUI(void) {
    UIWindow *key = [UIApplication sharedApplication].keyWindow;
    if (key) {
        CGRect screen = [UIScreen mainScreen].bounds;
        gFloatButton = [UIButton buttonWithType:UIButtonTypeSystem];
        gFloatButton.frame = CGRectMake(screen.size.width - 64, 80, 52, 52);
        [gFloatButton setTitle:@"XSS" forState:UIControlStateNormal];
        [gFloatButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        gFloatButton.titleLabel.font = [UIFont boldSystemFontOfSize:14];
        gFloatButton.backgroundColor = [UIColor colorWithRed:0.85 green:0.14 blue:0.14 alpha:0.9];
        gFloatButton.layer.cornerRadius = 26;
        [gFloatButton addTarget:[XSSMenuUIBridge class]
                         action:@selector(floatTapped)
               forControlEvents:UIControlEventTouchUpInside];
        [key addSubview:gFloatButton];
        gMenuUIAttempts = 0;
        return;
    }
    if (++gMenuUIAttempts < 10) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            tryInstallMenuUI();
        });
    }
}

static void installMenuUI(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        tryInstallMenuUI();
    });
}

// ---------------------------------------------------------------------------
// Entry point — runs when the dylib is loaded
// ---------------------------------------------------------------------------
__attribute__((constructor))
static void XSSModMenuInit(void) {
    installRuleHooks();
    // Give the game a moment to create its window, then add the button.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        installMenuUI();
    });
}
