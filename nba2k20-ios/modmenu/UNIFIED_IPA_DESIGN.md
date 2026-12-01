# Unified Modded IPA — Design (v1)

**Goal:** One complete modded NBA 2K20 iOS IPA. Mavs installs ONE file and everything works.
No more separate .iff installs. The mod menu dylib is built in.

**Date:** 2026-12-02
**Status:** Design. Dylib code in progress. GitHub Actions compile blocked on mavs uploading the workflow file.

---

## 1. The .iff mods (built into the IPA's Payload/NBA 2K20.app/)

These are data replacements. They go into the IPA as files, same as the base IPA layout.
All are texture replacements (same pattern as the proven courts) unless noted.

| # | File | What it is | Status |
|---|------|-----------|--------|
| 1 | `f000.iff` – `f029.iff` (30 courts) | Courts v5 — solid team color + logo | **PROVEN** (Raptors red, Pacers navy phone-tested) |
| 2 | `gooeyfrontend.iff` | Main menu background — new 2K27 dark arena (118a899f, RGB565) | Built, NOT phone-tested |
| 3 | `newscorebug.iff` | Scoreboard fix4 — dark panel, labels removed | Built, NOT phone-tested |
| 4 | `png1612.iff` | Curry fixed face (Adler-32 4-byte patch) | Built, NOT phone-tested |
| 5 | `png1396.iff` | Castle converted face (DAT → iOS, editor v1.9) | Built, NOT phone-tested |
| 6 | `sfx_inside.iff` | Modded sounds (name table appended) | Built, NOT phone-tested |
| 7 | `gamedata.iff` | **EXCLUDED from v1** — pending textures-only test result | See §4 |

**Install method for the user:** Delete old app → install the unified IPA via Scarlet/ESign → open.
No per-file copying.

**Note on "back to zero":** Nothing is deleted. The .iff mods above are CONSOLIDATED
into one IPA instead of being delivered as separate files. The work stands.

---

## 2. The mod menu dylib (XSS Mod Menu v1)

**File:** `Payload/NBA 2K20.app/Frameworks/XSSModMenu.dylib`
**Injection:** New `LC_LOAD_DYLIB` load command pointing at `@rpath/XSSModMenu.dylib`.
CydiaSubstrate is already bundled in the app, so `MSHookFunction` is available.
No new dependency.

**UI:** UIKit overlay `UIWindow` above the game's `VCBoot_GlView`, with a small
floating button (top-right) to open/close the menu. Toggles + buttons, red/dark
XSS theme. Proven pattern: iOSGods `IGMenu 1.0` / `APMenu` does exactly this.

### 2a. Rule toggles — hook `GameData_Get*` getters (PRIMARY, v1)

These 49 getters are defined, tiny, exported, named functions. Each reads a global
rule flag. Hooking a getter to force a return value changes the rule.
Return type: assumed BOOL (to be confirmed by disassembly — each getter is ~10–20
bytes; if any returns int, the hook returns 0/1 accordingly).

| Toggle | Hook target | Forced value | Effect |
|--------|-------------|-------------|--------|
| No Fatigue | `GameData_GetFatigue` | false | Players never get tired |
| No Injuries | `GameData_GetInjuries` | false | No injuries |
| No Shot Clock | `GameData_GetShotClock` | false | No shot-clock violation |
| No Goaltending | `GameData_GetGoaltending` | false | Goaltending allowed |
| No Traveling | `GameData_GetTraveling` | false | Traveling allowed |
| No 3-Second | `GameData_GetThreeSecondsInKey` | false | No 3-sec violation |
| No Charging | `GameData_GetChargingRule` | false | No charging fouls |
| No Double Dribble | `GameData_GetDoubleDribble` | false | Double dribble allowed |
| No Shot Clock (alt) | `GameData_GetShotClock` | — | (same as above) |
| No Timeouts limit | `GameData_GetTimeouts` | false | — |

(Full list of 49 getters is in the binary analysis report. v1 ships the 8 above;
the rest are one-line additions once the pattern is proven.)

**Implementation:** `MSHookFunction(GameData_GetFatigue, hooked_GetFatigue, &orig_GetFatigue)`
where the hook returns `NO` when the toggle is on, else calls the original.
Each toggle is independent.

### 2b. Scoreboard control — call `Overlay` / `Scorebug` primitives (v1)

| Button | Mechanism | Evidence |
|--------|-----------|----------|
| Hide Scoreboard | Call `DirectorPrimitive_Overlay_Dismiss` on the scorebug overlay | Named primitive, addr known |
| Show Scoreboard | Call `DirectorPrimitive_Overlay_Create` / `Scorebug_FlyoutNew` | Named primitive |
| Dismiss All Overlays | Call `DirectorPrimitive_Overlay_DismissAll` | Named primitive |
| Show Stats | Call `DirectorPrimitive_Scorebug_ShowStats` | Named primitive |

**Note:** The exact overlay handle/ID for the scorebug must be found at runtime
(the primitives take parameters whose format needs the script-VM calling
convention — see Open Questions). v1 may ship with Hide/Show wired to the
contest `Scorebug_Hide/Show` variants first (DunkContest/ThreePtShootout have
explicit Hide/Show), then the main scorebug once the handle is confirmed.

### 2c. NOT in v1 (with reason)

| Feature | Why not | Path (if any) |
|---------|---------|---------------|
| Move scoreboard to bottom-center | No position function in the binary (confirmed 3×) | None — closed |
| Load .ROS roster from menu | No roster-file loader exists | None — roster stays file-based (`roster.iff`) |
| Change shot meter via menu | No shot-meter function; it's `gamedata.iff` data | .iff route only |
| Set OVR / attributes via hook | Attribute functions are reads only | Memory edit (Phase 2) |
| Unlimited VC via hook | No VC spend/balance/grant function | Memory edit (Phase 2, DLGMemor-style) |
| Grant badges / unlocks via hook | No grant/unlock native function | Memory edit or script patch (Phase 2+) |

### 2d. Phase 2 (after v1 proves the hook pattern)

- **Memory editor** (DLGMemor-style): runtime search + edit for VC balance,
  player attributes / OVR, unlock flags. Needs live memory addresses — found
  at runtime, not from the binary.
- **Script-variable tweaks** via `DirectorPrimitive_Variable_Set/AddValue` —
  unproven which game values live in script variables; needs runtime inspection.

---

## 3. Build pipeline

1. **Assemble .iff mods** into a copy of the base IPA (`Payload/NBA 2K20.app/`).
   Replace the 6 files above (courts, gooeyfrontend, newscorebug, png1612,
   png1396, sfx_inside). Keep everything else byte-identical to base.
2. **Write the dylib** (`XSSModMenu.mm`, Objective-C++). See `XSSModMenu.mm`.
3. **Compile the dylib** — GitHub Actions, free macOS runner.
   **BLOCKED:** the GitHub token lacks `workflow` scope, so mavs must upload
   `.github/workflows/build-dylib.yml` himself from his phone via the GitHub
   website, then run Actions → Run workflow. The workflow file will be
   provided to him. (Same blocker as Karinderya's build-ipa.yml.)
4. **Inject the dylib** into the IPA: add `LC_LOAD_DYLIB` (via `insert_dylib`
   or a Python Mach-O edit), copy the compiled dylib to
   `Payload/NBA 2K20.app/Frameworks/XSSModMenu.dylib`.
5. **Deliver the unified IPA** (unsigned) for Scarlet/ESign install.
   Size estimate: base 3.08 GB + dylib (~200 KB) — the .iff mods replace
   files in place, so no significant growth.

---

## 4. Gamedata decision (pending)

The v1.11-converted gamedata crashes at match start (user report 2026-12-02).
A textures-only diagnostic (`gamedata-textures-only.iff`) was delivered and is
awaiting mavs's test.

- **If textures-only does NOT crash:** include it in the unified IPA (2K27
  visuals, no mesh/layout changes). The crash is then isolated to meshes/layout.
- **If textures-only DOES crash:** EXCLUDE gamedata from v1 (ship stock
  gamedata). The DAT gamedata content itself is iOS-incompatible; fixing it
  becomes a separate track (identify the crashing texture or the new file).

---

## 5. Open questions (need disassembly / runtime, not symbols)

1. Exact return types of the `GameData_Get*` getters (bool vs int).
2. `DirectorPrimitive` calling convention (mangled suffix `EPdi`) — needed to
   CALL Overlay/Scorebug primitives from the dylib.
3. The scorebug overlay handle/ID at runtime.
4. Where the VC balance sits in memory at runtime (Phase 2 memory editor).

---

## 6. Source evidence

- Binary analysis report (subagent, 2026-12-02): symbols, strings, primitives,
  ObjC names, iOSGods/DLGMemor strings in `/tmp/modmenu/`.
- Parser: `/tmp/modmenu/macho_parse.py`. Symbol dump: `/tmp/modmenu/symbols.txt`.
- Full primitive list: `/tmp/modmenu/director_primitives.txt`.
