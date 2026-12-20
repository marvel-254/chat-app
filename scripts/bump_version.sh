#!/usr/bin/env bash
# Compute the next BRO version and write it to pubspec.yaml.
#
# Version scheme:  CORE+BUILD   e.g. 1.9.2+2126
#   CORE = semver major.minor.patch  (what the in-app updater compares)
#   BUILD= monotonic counter (Android versionCode, never decreases)
#
# Rules (simple, by design):
#   - Every build gets a fresh, monotonically increasing BUILD number.
#   - CORE only changes when a "meaningful" release is requested via the
#     BUMP argument: patch -> 1.9.2, minor -> 1.10.0, major -> 2.0.0.
#     With no BUMP (default) the core is left untouched and only the build
#     counter advances.
#
# Usage: scripts/bump_version.sh [none|patch|minor|major]
# Prints the resulting full version (e.g. 1.9.2+2127) to stdout.
set -euo pipefail

cd "$(dirname "$0")/.."

BUMP="${1:-none}"
PUB="pubspec.yaml"

if [[ ! -f "$PUB" ]]; then
  echo "::error::pubspec.yaml not found" >&2
  exit 1
fi

# Current "X.Y.Z+N" from pubspec.
current_line="$(grep -m1 '^version:' "$PUB" | awk '{print $2}')"
if [[ -z "$current_line" ]]; then
  echo "::error::Could not read version from pubspec.yaml" >&2
  exit 1
fi

core="${current_line%%+*}"
if [[ "$current_line" == *+* ]]; then
  build="${current_line##*+}"
else
  build=0
fi

if ! [[ "$core" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "::error::Unexpected core version '$core' (expected X.Y.Z)" >&2
  exit 1
fi
if ! [[ "$build" =~ ^[0-9]+$ ]]; then
  echo "::error::Unexpected build number '$build'" >&2
  exit 1
fi

IFS=. read -r major minor patch <<< "$core"

case "$BUMP" in
  none)
    # Core untouched; build increments.
    ;;
  patch)
    patch=$((patch + 1))
    ;;
  minor)
    minor=$((minor + 1))
    patch=0
    ;;
  major)
    major=$((major + 1))
    minor=0
    patch=0
    ;;
  *)
    echo "::error::Unknown bump '$BUMP' (expected none|patch|minor|major)" >&2
    exit 1
    ;;
esac

# Build counter is monotonic: never reuse or decrease a published number.
# When a meaningful release resets the core, continue the build counter from
# the current value so versionCode never regresses across the core bump.
build=$((build + 1))

new_core="${major}.${minor}.${patch}"
new_version="${new_core}+${build}"

# Write back to pubspec.yaml (preserve the rest of the file).
sed -i -E "s/^version:.*/version: ${new_version}/" "$PUB"

echo "$new_version"
