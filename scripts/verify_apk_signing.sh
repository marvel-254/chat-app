#!/usr/bin/env bash
# Verify that every produced release APK is signed with the release keystore.
#
# - Locates a current apksigner (build-tools 35.x) in the Android SDK.
# - Derives the expected signer fingerprint from the installed keystore (the
#   same key the build signed with), so the check is self-consistent.
# - Enforces RELEASE_CERT_FINGERPRINT (when set) against that keystore.
# - Runs apksigner verify on each *-release.apk and compares its signer
#   certificate fingerprint to the keystore fingerprint.
#
# Exit 0 only if every APK is validly signed by the release key.
set -euo pipefail

: "${EXPECTED_CERT_FINGERPRINT:?missing RELEASE_CERT_FINGERPRINT secret}"
: "${KEY_ALIAS:?missing KEY_ALIAS}"
: "${KEYSTORE_PASSWORD:?missing KEYSTORE_PASSWORD}"

KEYSTORE="android/app/release.keystore"
APK_GLOB="build/app/outputs/flutter-apk/*-release.apk"

# --- locate apksigner (prefer build-tools 35.x) ---
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
APKSIGNER=""
for candidate in \
  "$SDK/build-tools/35.0.0/apksigner" \
  "$(ls -1d "$SDK"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -1 || true)" \
  "$(command -v apksigner 2>/dev/null || true)"
do
  if [[ -n "$candidate" && -x "$candidate" ]]; then APKSIGNER="$candidate"; break; fi
done
: "${APKSIGNER:?could not locate apksigner in the Android SDK}"
echo "Using apksigner: $APKSIGNER"
"$APKSIGNER" version || true

# --- expected fingerprint from the installed keystore ---
KEYSTORE_FP="$(
  keytool -list -v -keystore "$KEYSTORE" \
    -alias "$KEY_ALIAS" -storepass "$KEYSTORE_PASSWORD" 2>/dev/null \
  | grep -m1 'SHA256:' | awk '{print $2}' | tr -d ':' | tr 'a-f' 'A-F'
)"
: "${KEYSTORE_FP:?could not read the release keystore certificate}"
echo "Keystore (expected) SHA-256: $KEYSTORE_FP"

# --- pinned fingerprint (when provided) must match the keystore ---
if [[ -n "${EXPECTED_CERT_FINGERPRINT:-}" ]]; then
  PINNED="$(echo "$EXPECTED_CERT_FINGERPRINT" | tr -d ':' | tr 'a-f' 'A-F')"
  if [[ "$PINNED" != "$KEYSTORE_FP" ]]; then
    echo "::error::RELEASE_CERT_FINGERPRINT does not match the release keystore in use"
    echo "pinned:   $PINNED"
    echo "keystore: $KEYSTORE_FP"
    exit 1
  fi
fi

# --- verify each APK ---
shopt -s nullglob
apks=( $APK_GLOB )
if (( ${#apks[@]} == 0 )); then
  echo "::error::No release APKs produced (glob: $APK_GLOB)"
  exit 1
fi

status=0
for apk in "${apks[@]}"; do
  echo "== Verifying $apk =="
  # NOTE: do not pass --enable-native-access; some build-tools apksigner
  # builds (e.g. 35.0.0 on the runner) reject that flag.
  if ! "$APKSIGNER" verify --verbose --print-certs "$apk" > apksigner.out 2>&1; then
    echo "::error::$apk failed signature verification"
    cat apksigner.out || true
    status=1
    continue
  fi
  # Always print apksigner output so a mismatch is diagnosable.
  cat apksigner.out
  # apksigner prints: "Signer #1 certificate SHA-256 digest: <hex>"
  actual="$(
    grep -iE 'certificate SHA-256 digest:' apksigner.out \
      | head -1 \
      | sed -E 's/.*SHA-256 digest:[[:space:]]*//' \
      | tr -d ':[:space:]' \
      | tr 'a-f' 'A-F'
  )"
  echo "  extracted signer fingerprint: ${actual:-<none found>}"
  if [[ -z "$actual" || "$actual" != "$KEYSTORE_FP" ]]; then
    echo "::error::$apk signer fingerprint does not match the release key"
    echo "expected: $KEYSTORE_FP"
    echo "actual:   ${actual:-<none found>}"
    status=1
    continue
  fi
  echo "OK: $apk signed with release key ($actual)"
done

rm -f apksigner.out
if (( status != 0 )); then
  echo "::error::One or more APKs failed signing verification"
  exit 1
fi
echo "All release APKs verified with the release key."
