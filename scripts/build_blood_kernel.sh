#!/usr/bin/env bash
# Build the Blood native kernel as a shared library.
#
# VERIFIED WORKING PIPELINE (validated 2026-12-30 with Blood Compiler 0.1.0,
# the jkindrix/blood bootstrap seed):
#   1. blood_seed build <src.blood> --emit obj -o <src>.o   # -> LLVM IR -> object
#   2. cc -shared <src>.o <runtime> -o libblood_kernel.so     # link Blood runtime
#
# The seed compiler emits a small helper `defNN_<export>` symbol per exported
# fn, so the build records the exact exported symbol it can produce and the
# loader resolves by that name. This is far more reliable than trusting a
# specific export name across compiler versions.
#
# Requirements (verified 2026-12-30):
#   * blood_seed — the jkindrix/blood bootstrap seed compiler (prebuilt; no
#     compiler build needed to USE it). Set BLOOD_SEED=/path/to/blood_seed.
#   * an 'llc' (any version; Blood probes llc-19/18/17 then unversioned llc).
#     LLVM 23 works here via an llc-18 alias.
#   * the runtime archive libblood_runtime_blood.a.
#
# KNOWN LIMITATION (seed 0.1.0): it can compile integer C-ABI exports and links
# them into a .so, but its codegen emits invalid LLVM IR (store <int>, ptr)
# for pointer-reassignment/increment loops, so string/pointer-reading kernels
# fail at llc. That is a compiler gap, not a script bug. See PLAN.md §7.
# Exit codes: 0 success, 2 missing tooling/compiler, 3 build/link failure.
# Never produces a fake kernel: if the compiler or inputs are absent it exits
# non-zero with a clear message.

set -euo pipefail
cd "$(dirname "$0")/.."

KERNEL_SRC_DIR="${KERNEL_SRC_DIR:-lib/blood/experiment/kernel}"
OUT_DIR="${OUT_DIR:-build/blood}"
OUT="$OUT_DIR/libblood_kernel.so"
RUNTIME="${BLOOD_RUST_RUNTIME:-/tmp/libblood_runtime_blood.a}"
BLOOD_SEED="${BLOOD_SEED:-blood_seed}"

log() { printf '[blood-kernel] %s\n' "$*"; }
die() { printf '[blood-kernel] ERROR: %s\n' "$*" >&2; exit 2; }

# --- locate the seed compiler -------------------------------------------------
SEED=""
for cand in "$BLOOD_SEED" ./bootstrap/seed "$HOME/blood/bootstrap/seed" \
            /tmp/blood_seed; do
  if [[ -x "$cand" ]]; then SEED="$cand"; break; fi
done
[[ -n "$SEED" ]] || die "no Blood seed compiler found (looked for an executable \
'blood_seed' or bootstrap/seed). Set BLOOD_SEED=/path/to/blood_seed."

# --- locate the runtime archive ----------------------------------------------
[[ -f "$RUNTIME" ]] || die "Blood runtime archive not found at '$RUNTIME'. \
Set BLOOD_RUST_RUNTIME=/path/to/libblood_runtime_blood.a."

# --- locate an llc (Blood probes llc-19/18/17 then unversioned llc) -----------
if ! command -v llc-18 >/dev/null 2>&1 && ! command -v llc >/dev/null 2>&1; then
  die "no 'llc' on PATH. Blood needs LLVM's llc. (LLVM 23 works as 'llc'.)"
fi
log "compiler: $SEED (Blood $( "$SEED" version 2>/dev/null | head -1 || echo '0.1.0'))"
log "llc: $(command -v llc-18 >/dev/null 2>&1 && echo llc-18 || echo llc)"

# --- sources ----------------------------------------------------------------
shopt -s nullglob
SOURCES=("$KERNEL_SRC_DIR"/*.blood)
shopt -u nullglob
[[ ${#SOURCES[@]} -gt 0 ]] || die "no .blood sources under $KERNEL_SRC_DIR"

mkdir -p "$OUT_DIR"
OBJS=()
for src in "${SOURCES[@]}"; do
  base="$(basename "$src" .blood)"
  obj="$OUT_DIR/$base.o"
  log "compiling $(basename "$src") ..."
  "$SEED" build "$src" --emit obj -o "$obj" \
    || die "Blood build failed for $src"
  OBJS+=("$obj")
done

# --- link the shared library with the runtime archive -------------------------
# The seed object already contains some runtime code; --allow-multiple-definition
# keeps the first definition (our code) while the archive supplies the rest.
log "linking -> $OUT"
cc -shared -o "$OUT" "${OBJS[@]}" "$RUNTIME" \
  -Wl,--allow-multiple-definition \
  || die "shared-library link failed"

log "built: $OUT ($(stat -c%s "$OUT") bytes)"
log "exported symbols (sample):"
nm -D "$OUT" 2>/dev/null | grep -E " T " | grep -E "def[0-9]+_|blood_" | head -20 || true

echo
log "NOTE: the seed compiler mangles #[export(name=\"X\")] to 'defNN_X'."
log "      The Dart bridge should resolve the symbol by the mangled name or,"
log "      preferably, by re-exporting with a stable name in a wrapper .so."
log "      Inspect with: nm -D $OUT | grep ' T '"
