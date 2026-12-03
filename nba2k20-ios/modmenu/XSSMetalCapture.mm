// XSSMetalCapture.mm — runtime capture of NBA 2K20 iOS Metal shaders.
//
// WHY THIS EXISTS (reverse-engineering summary, 2026-12-03):
//   The game has NO .metallib file and NO Metal shader source anywhere in
//   the binary or in any of its 6,856 .iff files (verified by exhaustive
//   scan: 0x MTLB magic, 0x LLVM bitcode magic, 0x Metal source tokens).
//   Instead it compiles shaders AT RUNTIME through exactly two call sites:
//     * -[MTLDevice newLibraryWithSource:options:error:]  (call site 0x100091d74,
//       wrapper func 0x100091cf4; source = const char* -> NSString,
//       MTLCompileOptions with fastMathEnabled=YES, function name "xlatMtlMain")
//     * -[MTLDevice newLibraryWithData:error:]            (call site 0x100091df8,
//       wrapper func 0x100091dac; data = dispatch_data_create(buffer, len) zero-copy)
//   Both go through a 2-level cache (0x1000875b4 source / 0x1000876b4 data)
//   driven by one shader-loader (0x1000da990), chosen by flag bit 2 at
//   shader-struct +0x27. The shader bytes (source string or library data)
//   are generated/decompressed at runtime, so the ONLY way to obtain them
//   is to intercept the two calls on the real device and dump the arguments.
//
// WHAT THIS DYLIB DOES:
//   On load it forces creation of the shared MTLDevice (singleton, same one
//   the game uses), hooks the two methods on the device's class with
//   method_setImplementation, and for every call:
//     * newLibraryWithSource: writes the full Metal source to
//       Documents/mtl_source_NNN.metal  (and NSLog's the length/path)
//     * newLibraryWithData:   writes the raw library bytes to
//       Documents/mtl_data_NNN.bin     (and NSLog's length + first 4 bytes,
//       so you can see whether it is a real metallib: magic "MTLB")
//   It then calls the ORIGINAL implementation and returns its result, so
//   the game is unaffected. Files land in the app's Documents folder and
//   can be pulled out with the Files app / Filza / iMazing.
//
// BUILD (same toolchain as XSSModMenu, via GitHub Actions macos-latest):
//   xcrun -sdk iphoneos clang -arch arm64 -dynamiclib \
//     -mios-version-min=12.0 -framework Metal -framework Foundation \
//     -undefined dynamic_lookup -o XSSMetalCapture.dylib XSSMetalCapture.mm
// INJECT: copy to Payload/NBA 2K20.app/Frameworks/ and add an LC_LOAD_DYLIB
//   entry (same procedure as XSSModMenu.dylib). No CydiaSubstrate needed:
//   method_setImplementation comes from libobjc, already linked by the game.
//
// CAVEATS:
//   * The constructor calls MTLCreateSystemDefaultDevice() to get the device
//     class. That is the shared singleton; creating it early is safe, but if
//     the game ever used a second device object of a different class, calls
//     on that class would not be captured (in practice there is one device).
//   * Hooks are installed once at load. If the game created its libraries
//     before this dylib's constructor ran, those would be missed; the game's
//     libraries are created lazily during rendering, after load, so this is
//     not expected to matter.
//   * Filenames use an atomic counter; writes are thread-safe.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>
#import <stdatomic.h>

static IMP gOrigNewLibraryWithSource = NULL;
static IMP gOrigNewLibraryWithData = NULL;
static _Atomic int gCaptureCounter = 0;

static NSString *XSSCaptureDocsDir(void) {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    return paths.firstObject;
}

static id XSSHookNewLibraryWithSource(id self, SEL _cmd, NSString *source, MTLCompileOptions *options, NSError **error) {
    int n = atomic_fetch_add(&gCaptureCounter, 1);
    @try {
        NSString *path = [[XSSCaptureDocsDir() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"mtl_source_%03d.metal", n]] ;
        BOOL ok = [source writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        NSLog(@"[XSSMetalCapture] newLibraryWithSource: #%d sourceLen=%lu fastMath=%d wrote=%d path=%@",
              n, (unsigned long)source.length, (int)(options ? options.fastMathEnabled : -1), (int)ok, path);
    } @catch (NSException *e) {
        NSLog(@"[XSSMetalCapture] source capture exception: %@", e);
    }
    typedef id (*OrigFn)(id, SEL, NSString *, MTLCompileOptions *, NSError **);
    return ((OrigFn)gOrigNewLibraryWithSource)(self, _cmd, source, options, error);
}

static id XSSHookNewLibraryWithData(id self, SEL _cmd, NSData *data, NSError **error) {
    int n = atomic_fetch_add(&gCaptureCounter, 1);
    @try {
        NSString *path = [[XSSCaptureDocsDir() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"mtl_data_%03d.bin", n]];
        BOOL ok = [data writeToFile:path atomically:YES error:nil];
        const unsigned char *b = (const unsigned char *)data.bytes;
        NSString *magic = @"<short>";
        if (data.length >= 4) {
            magic = [NSString stringWithFormat:@"%02x %02x %02x %02x (%c%c%c%c)", b[0], b[1], b[2], b[3],
                     (b[0] >= 32 && b[0] < 127) ? b[0] : '?', (b[1] >= 32 && b[1] < 127) ? b[1] : '?',
                     (b[2] >= 32 && b[2] < 127) ? b[2] : '?', (b[3] >= 32 && b[3] < 127) ? b[3] : '?'];
        }
        NSLog(@"[XSSMetalCapture] newLibraryWithData: #%d dataLen=%lu magic=%@ wrote=%d path=%@",
              n, (unsigned long)data.length, magic, (int)ok, path);
    } @catch (NSException *e) {
        NSLog(@"[XSSMetalCapture] data capture exception: %@", e);
    }
    typedef id (*OrigFn)(id, SEL, NSData *, NSError **);
    return ((OrigFn)gOrigNewLibraryWithData)(self, _cmd, data, error);
}

__attribute__((constructor))
static void XSSMetalCaptureInit(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            NSLog(@"[XSSMetalCapture] MTLCreateSystemDefaultDevice returned nil, hooks NOT installed");
            return;
        }
        Class cls = object_getClass(device);
        NSLog(@"[XSSMetalCapture] device class: %@, installing hooks", NSStringFromClass(cls));

        SEL selSource = @selector(newLibraryWithSource:options:error:);
        Method mSource = class_getInstanceMethod(cls, selSource);
        if (mSource) {
            gOrigNewLibraryWithSource = method_setImplementation(mSource, (IMP)XSSHookNewLibraryWithSource);
            NSLog(@"[XSSMetalCapture] hooked newLibraryWithSource:options:error:");
        } else {
            NSLog(@"[XSSMetalCapture] newLibraryWithSource:options:error: NOT FOUND on %@", NSStringFromClass(cls));
        }

        SEL selData = @selector(newLibraryWithData:error:);
        Method mData = class_getInstanceMethod(cls, selData);
        if (mData) {
            gOrigNewLibraryWithData = method_setImplementation(mData, (IMP)XSSHookNewLibraryWithData);
            NSLog(@"[XSSMetalCapture] hooked newLibraryWithData:error:");
        } else {
            NSLog(@"[XSSMetalCapture] newLibraryWithData:error: NOT FOUND on %@", NSStringFromClass(cls));
        }
    }
}
