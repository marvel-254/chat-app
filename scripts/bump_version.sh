#!/usr/bin/env bash
# Compute the next BRO version and write it to pubspec.yaml.
#
# Version scheme:  X.Y.Z  (plain semver, e.g. 1.9.3)
#   No +BUILD suffix. The patch/minor/major digits ARE the release version.
#
# Rules:
#   - Every release advances the version. Default (BUMP=none) auto-increments
#     patch: 1.9.2 -> 1.9.3 -> ... -> 1.9.9 -> 2.0.0.
#   - patch/minor/major force a specific bump type.
#   - Components stay single-digit: 9 -> 0 and carry into the next place,
#     so 1.9.9 -> 2.0.0 (not 1.10.0).
#
# Usage: scripts/bump_version.sh [none|patch|minor|major]
# Prints the resulting full version (e.g. 1.9.3) to stdout.
set -euo pipefail

cd "$(dirname "$0")/.."

BUMP="${1:-none}"
PUB="pubspec.yaml"

if [[ ! -f "$PUB" ]]; then
  echo "::error::pubspec.yaml not found" >&2
  exit 1
fi

# Current "X.Y.Z" from pubspec. Tolerate a legacy "X.Y.Z+N" by using the core.
current_line="$(grep -m1 '^version:' "$PUB" | awk '{print $2}')"
if [[ -z "$current_line" ]]; then
  echo "::error::Could not read version from pubspec.yaml" >&2
  exit 1
fi

core="${current_line%%+*}"

if ! [[ "$core" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "::error::Unexpected core version '$core' (expected X.Y.Z)" >&2
  exit 1
fi

IFS=. read -r major minor patch <<< "$core"

# Increment the patch digit with carry into minor and then major.
bump_patch() {
  local m=$1 n=$2 p=$3
  p=$(( p + 1 ))
  if (( p > 9 )); then
    p=0
    n=$(( n + 1 ))
    if (( n > 9 )); then
      n=0
      m=$(( m + 1 ))
    fi
  fi
  NEW_MAJOR=$m NEW_MINOR=$n NEW_PATCH=$p
}

case "$BUMP" in
  none|patch)
    bump_patch "$major" "$minor" "$patch"
    ;;
  minor)
    NEW_MAJOR=$major
    NEW_MINOR=$(( minor + 1 ))
    NEW_PATCH=0
    if (( NEW_MINOR > 9 )); then
      NEW_MINOR=0
      NEW_MAJOR=$(( major + 1 ))
    fi
    ;;
  major)
    NEW_MAJOR=$(( major + 1 ))
    NEW_MINOR=0
    NEW_PATCH=0
    ;;
  *)
    echo "::error::Unknown bump '$BUMP' (expected none|patch|minor|major)" >&2
    exit 1
    ;;
esac

new_version="${NEW_MAJOR}.${NEW_MINOR}.${NEW_PATCH}"
sed -i -E "s/^version:.*/version: ${new_version}/" "$PUB"
echo "$new_version"
