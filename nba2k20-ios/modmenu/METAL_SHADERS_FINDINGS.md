# NBA 2K20 iOS — Metal shader reverse-engineering findings (2026-12-03)

Binary analysed: `/tmp/base-check/NBA 2K20` (original, unmodified, 25,832,880 B,
Mach-O arm64, from `NBA-2K20-base.ipa`). `__TEXT.__text` @ 0x1000079f0, size 0xd33728.
Disassembler: Capstone 5.0.7 (pip). Stub resolution: dyld lazy-bind opcodes.
Selref resolution: `__objc_selrefs` @ 0x101014a90.

## Verdict

**Static extraction of a .metallib is NOT possible.** There is no Metal shader
data anywhere in the game, statically. The shaders are compiled at runtime
from data generated/decompressed in memory. The only way to obtain them is
runtime capture on a real iPhone — see `XSSMetalCapture.mm` (hook dylib).

## Evidence that no static shader data exists

- `MTLB` magic: **0 hits** in the binary, **0 hits** in all 6,856 `.iff` files.
- LLVM bitcode magic `42 43 C0 DE`: **0 hits** in the binary; 1 hit in `s028.iff`
  (offset 1932594 / ~0xd7d72) already established as a false positive (random data,
  no AIR structure, no `air.`/`metalfe`/`MTL` markers).
- Metal shader source tokens in the whole binary: **0** for `texture2d`,
  `stage_in`, `[[vertex]]`, `[[fragment]]`, `float4x4`, `metal::`,
  `#include <metal`, `kernel void`, `using namespace metal`.
- Same tokens in all 6,856 `.iff` files: **0** (also `xlatMtlMain`: 0).
- No HLSL/DXBC strings anywhere (`DXBC`, `vs_5_0`, `ps_5_0`, `SV_Position`,
  `cbuffer`, `RDEF`, `SHDR`, `SHEX`): **0**.
- Only shader-related strings in the entire binary:
  - `xlatMtlMain` (1 hit, `__cstring` 0x100d45fa0) — function name only.
  - `>> ERROR: Could not compile shader` (CFString 0x100ff6a78, len 0x22).
- `.iff` internal name-hash (CRC32) scan for shader/metal/air/metallib/etc:
  only 3 hits, all judged CRC32 false positives (`AIR` in `ua003.iff`,
  `fragment` in `singleplayerdrillsscorebug2.iff`, `shaderlib` in `png2879.iff`
  — a cyberface texture file).
- `newLibraryWithFile:` / `newDefaultLibrary` / `newLibraryWithURL:`: **0**
  references anywhere. Only `newLibraryWithData:` and `newLibraryWithSource:`
  exist (each referenced exactly once, see below).
- `Metal.framework` is linked **weak** (`LC_LOAD_WEAK_DYLIB` 0x80000018,
  ordinal 11). `CAMetalLayer` is from QuartzCore. No OpenGL ES symbols,
  no `EAGLContext`, no GLSL keywords — Metal-only renderer.

## The two (and only two) library-creation call sites

Selrefs: `newLibraryWithSource:options:error:` @ selref 0x101018090
(string 0x100d56932); `newLibraryWithData:error:` @ selref 0x101018098
(string 0x100d56956). Each referenced exactly once in `__objc_selrefs`.
Full `__text` scan (3,424,128 real instructions) confirms exactly 2 genuine
call sites (an earlier `adrp`-only scan gave a false positive at 0x1000826fc,
which loads selector `bounds` from selref 0x101017098, not a library call).

### Site 1 — newLibraryWithSource:options:error: @ 0x100091d74
In function **0x100091cf4** (unnamed; takes `const char *source` in x0):
```
0x100091d08  x0 = [class @ global 0x101019528]        ; MTLCompileOptions class (lazy-bound, 0 in file)
0x100091d14  x1 = selref 0x101014f00  -> 'alloc'
0x100091d18  bl _objc_msgSend
0x100091d20  x1 = selref 0x101014e98  -> 'init'
0x100091d24  bl _objc_msgSend                          ; options = [[MTLCompileOptions alloc] init]
0x100091d2c  x1 = selref 0x1010186e8  -> 'autorelease'
0x100091d30  bl _objc_msgSend
0x100091d34  mov x20, x0                               ; x20 = options
0x100091d3c  x1 = selref 0x101018088  -> 'setFastMathEnabled:'
0x100091d40  mov w2, #1
0x100091d44  bl _objc_msgSend                          ; [options setFastMathEnabled:YES]
0x100091d4c  x0 = [class @ global 0x101018fa8]         ; NSString class (lazy-bound, 0 in file)
0x100091d54  x1 = selref 0x101016ff0  -> 'stringWithUTF8String:'
0x100091d58  mov x2, x19                               ; x19 = incoming const char * source
0x100091d5c  bl _objc_msgSend                          ; source NSString
0x100091d60  mov x2, x0
0x100091d6c  x0 = [device global @ 0x10155dd98]        ; MTLDevice (bss global, runtime-init)
0x100091d74  x1 = selref 0x101018090  -> 'newLibraryWithSource:options:error:'
0x100091d78  x4 = sp+8  (NSError **)
0x100091d7c  mov x3, x20                               ; options
0x100091d80  bl _objc_msgSend
0x100091d88  cbnz x19, ok
0x100091d90  x0 = CFString 0x100ff6a78 (">> ERROR: Could not compile shader")
0x100091d94  bl _NSLog
```
So: **source is a runtime `const char*` compiled with fastMath, function
fetched afterwards is named `xlatMtlMain`** (CFString 0x100ff6a98, len 0xb,
via wrapper 0x100091e2c: `[library newFunctionWithName:@"xlatMtlMain"]`).

### Site 2 — newLibraryWithData:error: @ 0x100091df8
In function **0x100091dac** (unnamed; takes `(void *buffer, int length)`):
```
0x100091dbc  mov x19, x1          ; length
0x100091dc0  mov x20, x0          ; buffer
0x100091dc4  mov x0, #0 ; mov x1, #0
0x100091dcc  bl _dispatch_get_global_queue
0x100091dd0  mov x2, x0
0x100091dd4  sxtw x1, w19
0x100091dd8  mov x0, x20
0x100091ddc  mov x3, #0
0x100091de0  bl _dispatch_data_create   ; dispatch_data_t(buffer, length, queue, NULL)
0x100091de4  mov x2, x0                       ; NSData (toll-free bridged dispatch data, zero-copy)
0x100091df0  x0 = [device global @ 0x10155dd98]
0x100091df8  x1 = selref 0x101018098 -> 'newLibraryWithData:error:'
0x100091dfc  x3 = sp+8 (NSError **)
0x100091e00  bl _objc_msgSend
0x100091e08  cbnz x19, ok  /  else NSLog ">> ERROR: Could not compile shader"
```

## Call chain (who calls the two wrappers)

- **Shader loader 0x1000da990** (unnamed, takes two shader-struct pointers
  x0/x1). Per struct: `+0x8` = source ptr / data buffer; `+0x20` = u32
  length (data path); `+0x27` = flags byte, **bit 2 selects the path**
  (clear = source, set = data); `+0x28`/`+0x2c` = u32 cache keys;
  `+0x40` = cached MTLFunction*; `+0x48` = cached MTLLibrary*;
  `+0x54` = retry counter (gives up after >3). Note: for the second
  shader it re-reads the flag from the FIRST struct's +0x27 (0x1000daa14).
  On success it also fetches `xlatMtlMain` via 0x100091e2c into +0x40.
- **Cache, source path — 0x1000875b4** (entries 0x1000875a8 flag=1,
  0x10008769c flag=0): 1024-entry table of 0x18-byte entries in bss
  (base 0x10152ea80; tables at +0xc188 / +0x12188), keyed by the two u32s;
  on miss calls funcA (0x100091cf4) with the struct's +0x8 source string.
- **Cache, data path — 0x1000876b4** (entries 0x1000876a8 flag=1,
  0x1000877a8 flag=0): 1024-entry table of 0x20-byte entries in bss
  (tables at +0x18190 / +0x20190); on miss calls funcB (0x100091dac)
  with (buffer, length).
- **Loader callers (2):** 0x1000db168 (render-pipeline setup in the big
  render-command processor starting 0x1000daa7c; after loading it calls
  0x100086c7c to build the render pipeline state from the two functions)
  and 0x1000e4184 (second command processor case).
- **Loader's callers' callers:** the render-command processors take shader
  structs from command nodes; the structs are created by the scene/material
  system from game data. The +0x8 pointer is set at struct-creation time
  (not traced further — see verdict; the bytes do not exist statically).
- **Device:** bss global @ 0x10155dd98 (in `__bss`, zero in file), filled at
  runtime; lazy getter 0x100091ca0 (called from 0x10009220c). Sibling
  wrappers 0x100091e40 / 0x100091ea8 / 0x100091f10 call
  `setVertexBuffer:offset:atIndex:` (selref 0x1010180a8) /
  `setFragmentBuffer:offset:atIndex:` (0x1010180b0) on the cached library.

## Stub resolutions used (dyld lazy bind, 345 entries)

- `bl 0x100d3bd24` = `_objc_msgSend` (libobjc.A)
- `bl 0x100d3bd30` = `_objc_msgSendSuper2`
- `bl 0x100d3b9d0` = `_dispatch_get_global_queue` (libSystem.B)
- `bl 0x100d3b9c4` = `_dispatch_data_create` (libSystem.B)
- `bl 0x100d3b6a0` = `_NSLog` (Foundation)
- `bl 0x100d3b91c` = `_bzero`, `bl 0x100d3bc10` = `_memset`

## Single most promising next step

**Runtime capture on the real iPhone with `XSSMetalCapture.mm`** (in this
same directory): inject it like `XSSModMenu.dylib` (LC_LOAD_DYLIB into
`Frameworks/`), launch the game, play a match (so the renderer compiles
shaders), then pull `Documents/mtl_source_NNN.metal` (full Metal source, if
the source path is used) and/or `Documents/mtl_data_NNN.bin` (raw library
bytes — check first 4 bytes for `MTLB` magic to confirm a real metallib).
If `mtl_data_*.bin` files contain `MTLB` data, those bytes ARE the game's
metallib and can be saved as `nba2k20-metallib-extracted.metallib`. No
further static work is expected to yield the shaders.
