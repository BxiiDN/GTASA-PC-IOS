#!/usr/bin/env bash
# Static checks on the built .app: arm64 iOS Mach-O, no embedded PE/EXE/DLL,
# no known emulator/JIT/translation-layer libraries. Static checks cannot
# prove the absence of every interpreter; they catch accidental inclusion.
set -euo pipefail
APP="$1"
BIN="$APP/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Info.plist")"
echo "binary: $BIN"
lipo -archs "$BIN"
vtool -show-build "$BIN" | grep -E "platform|minos|sdk" || otool -l "$BIN" | grep -A4 LC_BUILD_VERSION
fail=0
if find "$APP" -type f \( -iname '*.exe' -o -iname '*.dll' -o -iname '*.asi' -o -iname '*.img' -o -iname '*.gxt' \) | grep .; then
  echo "ERROR: Windows binaries or game assets inside the app bundle"; fail=1
fi
for f in $(find "$APP" -type f -perm -u+x -o -type f -name '*.dylib'); do
  if file "$f" | grep -q "PE32"; then echo "ERROR: PE file $f"; fail=1; fi
done
if otool -L "$BIN" | grep -iE "wine|box64|fex|qemu|unicorn|dynarmic|moltenvk" ; then
  echo "ERROR: forbidden runtime library linked"; fail=1
fi
if nm -u "$BIN" 2>/dev/null | grep -E "_mprotect|_pthread_jit_write_protect_np|_sys_icache_invalidate|_vm_protect$"; then
  echo "WARNING: symbols associated with runtime code generation are imported (review)"; fi
if codesign -d --entitlements :- "$APP" 2>/dev/null | grep -E "dynamic-codesigning|allow-jit"; then
  echo "ERROR: JIT entitlement present"; fail=1
fi
exit $fail
