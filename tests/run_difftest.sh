#!/usr/bin/env bash
# Builds and runs the differential test on the current host (x86_64 Linux,
# or arm64 macOS on GitHub Actions — the latter is a native ARM64 run).
set -euo pipefail
cd "$(dirname "$0")/.."
CC=${CC:-clang}
mkdir -p build
$CC -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-label -Wno-unused-function -D_POSIX_C_SOURCE=200809L \
    -Iruntime tests/difftest_neondrift.c runtime/rx_runtime.c \
    generated/neondrift/neondrift_code.c generated/neondrift/neondrift_data.c -o build/difftest_neondrift
file build/difftest_neondrift || true
./build/difftest_neondrift "${1:-20000}"
$CC -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-label -Wno-unused-function \
    -Iruntime tests/difftest_semantics.c runtime/rx_runtime.c \
    generated/semantics/semantics_code.c generated/semantics/semantics_data.c -o build/difftest_semantics
./build/difftest_semantics
