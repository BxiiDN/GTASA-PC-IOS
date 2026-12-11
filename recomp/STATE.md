# RecompiOS state

- **Phase / status:** P4–P5. Launcher + pipeline built. GTA SA: NOT_STARTED (no translated module). Neon Drift fixture: BUILT_UNSIGNED; simulator run recorded; physical device not yet.
- **Workspace:** GitHub `BxiiDN/GTASA-PC-IOS`; Linux cloud workspace for lifter work; GitHub Actions `macos-15` (arm64) for Xcode.
- **Host / Xcode / SDK:** Xcode 16.4, iOS SDK 18.5 (runner image macos-15-arm64 20261207). Lifter host: clang 18.1.3 + lld-link (Ubuntu), Python 3.13, capstone 5.0.9.
- **Target iPhone / iOS:** iPhone (primary), iPad allowed; deployment target iOS 17.0; arm64 only.
- **Game / build / SHA-256 / authorized input:** GTA SA PC: not provided to the build environment; no hash recorded. Fixture `neondrift.dll` SHA-256 `6ed0f122d655ad31c0abbd9a93a69f1142cff502e30fb8a377b092805c037b28` (original code).
- **Pinned upstream revisions and licenses:** capstone 5.0.9 (BSD-3). No PCRecomp/Ghidra code vendored. XcodeGen 2.49.0 (MIT) at build time.
- **AOT coverage / unsupported instructions:** fixtures 100% (neondrift 749 insns / 9 functions; semantics 269 / 13). Unsupported by design today: x87, SSE/MMX, segment-prefixed (fs: SEH/TLS), indirect call/jmp without target table, 8/16-bit mul/div.
- **Win32 imports implemented / unresolved:** none needed by fixtures (no imports). GTA SA: D3D9, DirectInput8, DirectSound/EAX, Win32 file/thread/registry: all unresolved.
- **Graphics / audio / input:** Metal instanced quads + backdrop pass; AVAudioEngine source-node synth with interruption/route handling; touch overlay, GameController extended gamepad, GCKeyboard.
- **Registry / data validation / saves:** compile-time registry (2 entries). Import: required-file check (case-insensitive), symlink and traversal rejection, executable skip list, size/count limits, free-space check, staged copy, size verification, swap with rollback. Saves: slot files with .bak on overwrite; GTA SA `GTASAsf[1-8].b` import with name and size limits.
- **Build command / exit code / artifact:** `xcodebuild … -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO archive` → exit 0 → `GTASAPC-unsigned.ipa` (Mach-O arm64, platform IOS, minos 17.0, sdk 18.5).
- **Signing route (no secrets):** `ci/sign_and_export.sh` with user secrets (BUILD_CERTIFICATE_BASE64, P12_PASSWORD, BUILD_PROVISION_PROFILE_BASE64, TEAM_ID). Not exercised: no secrets configured.
- **Physical-device evidence:** none yet.
- **Simulator evidence:** branch `ci-evidence`, screenshots + notes per commit (iPhone 16 Pro Max simulator, iOS 18.5).
- **Failures / attempts / root cause:**
  1. Export table parse used 10 fields instead of 11 → fixed.
  2. `shld`/`shrd` unsupported (from 64-bit shifts) → implemented, verified by semantics test.
  3. Simulator run 1: HUD + 56–60 FPS, but no quads visible and touch overlay absent. Diagnostics showed drawable `inf×inf` (scale taken from MTKView.contentScaleFactor) and a virtual "Gamepad" reported by the simulator. Fixed: scale from screen.nativeScale with finite/size guards; overlay hides only after real pad input.
  4. Simulator run 3: drawable 2868×1320, 20 quads, 555 ticks, score 14 with touch fire held, pause/quit OK. All 3 UI tests pass.
- **Measurements:** Apple Silicon runner, fixture: native 143 ns/tick, translated 414 ns/tick (≈2.9×). Simulator frame pacing is not device evidence.
- **Next independent action / blockers:** obtain `gta_sa.exe` (user-owned) and run `tools/gtasa/check_install.py`; add x87/SSE lifting; vtable target recovery; D3D9→Metal adapter; install signed build on a physical iPhone and record a session.
