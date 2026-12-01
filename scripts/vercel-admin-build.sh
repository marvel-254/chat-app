#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ -z "${SUPABASE_URL:-}" || -z "${SUPABASE_ANON_KEY:-}" ]]; then
  echo 'SUPABASE_URL and SUPABASE_ANON_KEY must be configured for the admin build.' >&2
  exit 1
fi
if [[ "${VERCEL_ENV:-}" == production ]]; then
  test "$SUPABASE_URL" = 'https://dbfgyehzgrmsajpwydps.supabase.co' || {
    echo 'BRO production must point to the nyx Supabase project.' >&2
    exit 1
  }
fi

FLUTTER_VERSION="${FLUTTER_VERSION:-3.47.7}"
CACHE_ROOT="${VERCEL_CACHE_DIR:-$ROOT/.vercel/cache}"
FLUTTER_SDK="$CACHE_ROOT/flutter-$FLUTTER_VERSION"
export PUB_CACHE="${PUB_CACHE:-$CACHE_ROOT/pub-cache}"

if [[ ! -x "$FLUTTER_SDK/bin/flutter" ]] ||
  ! git -C "$FLUTTER_SDK" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if [[ -e "$FLUTTER_SDK" ]]; then
    rm -rf -- "$FLUTTER_SDK"
  fi
  mkdir -p "$CACHE_ROOT"
  echo "Cloning Flutter $FLUTTER_VERSION..."
  git clone --depth 1 --branch "$FLUTTER_VERSION" \
    https://github.com/flutter/flutter.git "$FLUTTER_SDK"
fi

export PATH="$FLUTTER_SDK/bin:$PATH"
flutter config --no-analytics >/dev/null
flutter precache --web
flutter --version

export ADMIN_BASE_HREF="${ADMIN_BASE_HREF:-/}"
export ADMIN_OUTPUT_DIR="${ADMIN_OUTPUT_DIR:-$ROOT/admin-console/dist}"
./scripts/build.sh admin-web
test -s "$ADMIN_OUTPUT_DIR/index.html"
echo '✅ BRO operator console is ready for deployment'