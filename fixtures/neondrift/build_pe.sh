#!/usr/bin/env bash
# Builds the guest PE (32-bit Windows DLL) from neondrift.c with LLVM.
# Deterministic flags; no CRT, no SSE/x87, no jump tables.
set -euo pipefail
cd "$(dirname "$0")"
CC=${CC:-clang}
LINK=${LINK:-lld-link}
$CC --target=i686-pc-windows-msvc -O2 -ffreestanding -fno-builtin -fno-jump-tables \
    -mno-sse -mno-mmx -mno-80387 -fno-stack-protector -fno-asynchronous-unwind-tables \
    -c neondrift.c -o neondrift.obj
$LINK /dll /noentry /nodefaultlib /machine:x86 /base:0x00400000 /fixed /brepro \
    /out:neondrift.dll neondrift.obj
rm -f neondrift.obj neondrift.lib
