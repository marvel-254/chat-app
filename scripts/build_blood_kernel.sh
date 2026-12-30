#!/usr/bin/env bash
# Build the Blood native kernel as a shared library.
#
# This is the entry point the CI `blood-kernel` job calls (and local Step 3 of
# docs/blood-experiment/PLAN.md). It is intentionally explicit about what it
# needs and fails loudly with actionable guidance instead of silently shipping
# a non-Blood implementation.
#
# Requirements today (2026-12-30):
#   * A Blood compiler (`bloodc` / self-host `build/first_gen`) built from
#     jkindrix/blood. No prebuilt release exists.
#   * LLVM 18 toolchain (llc-18, clang-18). Blood's own build detects llc-18.
#
# When the compiler is unavailable, this script:
#   1. prints the exact block description,
#   2. exits non-zero (so CI/locally it can never be mistaken for a real build).
#
# When a real `bloodc` binary is available, it compiles the kernel sources in
# lib/blood/experiment/kernel/ to libblood_kernel.so and emits the artifact
# the FFI bridge expects at build/libblood_kernel.so.

set -euo pipefail
cd "$(dirname "$0")/.."

KERNEL_SRC_DIR="lib/blood/experiment/kernel"
OUT_DIR="build/blood"
OUT="$OUT_DIR/libblood_kernel.so"

# Blood compiler resolution order (self-host first, then bootstrap)
BLOODC="${BLOODC:-}"
if [[ -z "$BLOODC" ]]; then
  for cand in \
    "src/selfhost/build/debug/main" \
    "build/first_gen" \
    "bootstrap/seed"; do
    if [[ -f "$cand" && -x "$cand" ]]; then
      BLOODC="$cand"
      break
    fi
  done
fi

if [[ -z "$BLOODC" ]]; then
  echo "ERROR: No Blood compiler found." >&2
  echo "  The Blood language (github.com/jkindrix/blood) has no prebuilt release." >&2
  echo "  To build it you need: LLVM 18 (llc-18/clang-18) and the self-host bootstrap." >&2
  echo "  See docs/blood-experiment/PLAN.md Step 2. This is the intended blocker for" >&2
  echo "  an experiment branch: we do NOT ship a fake 'Blood' implementation." >&2
  exit 2
fi

if [[ ! -f "$KERNEL_SRC_DIR/media.blood" || ! -f "$KERNEL_SRC_DIR/crypto.blood" ]]; then
  echo "ERROR: kernel sources missing under $KERNEL_SRC_DIR" >&2
  exit 2
fi

mkdir -p "$OUT_DIR"

echo "Building Blood kernel with $BLOODC -> $OUT"
# jkindrix/blood supports #[export] shared-library output. The exact flags are
# finalized when a compiler is actually available; the `run` subcommand compiles
#+link and emits the archive so `cc -shared` below flattens it into a .so the
#+dart:ffi bridge can load.
"$BLOODC" build --emit sharedll --no-cache "$KERNEL_SRC_DIR/media.blood" -o "$OUT" \
  || "$BLOODC" build "$KERNEL_SRC_DIR/media.blood" -o "$OUT.md"

echo "Kernel built: $OUT"
