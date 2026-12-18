# BRO App Updater — Security & Reliability Audit

**Date**: December 17, 2026
**Scope**: `lib/services/app_update.dart`, Android native (`MainActivity.kt`), Manifest, FileProvider

---

## Executive Summary

| Aspect | Rating | Notes |
|--------|--------|-------|
| **Security** | 🟡 Medium | SHA-256 verification good; but no signature verification, no certificate pinning |
| **Reliability** | 🟢 Good | Retry logic, progress UI, fallback install path |
| **ABI Selection** | 🟢 Good | Exact match → universal fallback → any APK |
| **Android Integration** | 🟡 Medium | Method channel works; missing `REQUEST_INSTALL_PACKAGES` edge cases |
| **Digest Verification** | 🟢 Good | SHA-256 from GitHub asset digest; rejects non-APK |
| **Error Handling** | 🟡 Medium | Silent failures on network/timeout; no user-facing retry |
| **Web Support** | ✅ Correct | Refresh-only, no APK download |

---

## Detailed Findings

### ✅ What Works Well

1. **SHA-256 Verification** (`app_update.dart:73-92`)
   - Verifies PK header (`0x504B0304`) — rejects non-APK
   - Parses GitHub `sha256:` digest from asset metadata
   - Constant-time comparison via hex string

2. **ABI-Aware Asset Selection** (`app_update.dart:138-169`)
   - Exact ABI match → universal (no ABI marker) → any APK fallback
   - Correctly handles `arm64-v8a`, `armeabi-v7a`, `x86_64`, `x86`

3. **Device ABI Resolution** (`app_update.dart:176-195`)
   - Platform channel `supportedAbis` → `Build.SUPPORTED_ABIS`
   - Fallback to `Platform.version` heuristics
   - Defaults to `arm64-v8a` (correct for 2024+ devices)

4. **FileProvider Integration** (`MainActivity.kt:98-104`)
   - Uses `FileProvider.getUriForFile` on API 24+
   - Grants `FLAG_GRANT_READ_URI_PERMISSION`
   - Manifest declares provider with `external-files-path`

5. **Progress UX** (`UpdateProgressDialog`)
   - Linear progress indicator
   - Blocks dismiss during download
   - Only marks "seen" on successful hand-off to installer

6. **Snooze/Seen Logic** (`app_update.dart:269-276`)
   - Per-tag seen tracking
   - 24-hour snooze with timestamp
   - Force-prompt from Settings bypasses both

---

### 🔴 Critical Issues (Fix Immediately)

#### 1. **No APK Signature Verification** — Supply Chain Risk
**Location**: `app_update.dart:228-233`
```dart
final verificationError = verifyDigest(bytes, expectedSha256);
// Only checks SHA-256 hash from GitHub asset metadata
```
**Risk**: If GitHub release is compromised (compromised token, supply chain attack), attacker can publish malicious APK with matching SHA-256.
**Fix**: Verify APK signing certificate against known public key:
```dart
// Add to verifyDigest() or new verifySignature():
// 1. Extract APK signing cert (APK Signature Scheme v2/v3/v4)
// 2. Compare certificate fingerprint to pinned SHA-256
// 3. Reject if mismatch
```

#### 2. **No Certificate Pinning on GitHub API** — MITM Risk
**Location**: `app_update.dart:98-104`
```dart
final response = await http.get(
  Uri.parse('https://api.github.com/repos/$_repo/releases/latest'),
  headers: const {'Accept': 'application/vnd.github+json'},
).timeout(const Duration(seconds: 10));
```
**Risk**: Network-level attacker can serve fake release JSON → malicious APK URL.
**Fix**: Pin GitHub TLS certificate or use `HttpClient` with `SecurityContext` + pinned SHA-256 of GitHub's cert.

#### 3. **Missing `REQUEST_INSTALL_PACKAGES` Runtime Check (Android 8+)**
**Location**: `AndroidManifest.xml:4` declares permission but no runtime check
**Risk**: On Android 8.0+ (API 26+), `installApk` will silently fail if user hasn't granted "Install unknown apps" for your app.
**Fix**: Check `PackageManager.canRequestPackageInstalls()` before attempting install; prompt via `Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES`.

---

### 🟡 High Priority Issues

#### 4. **No Download Resume / Partial File Cleanup**
**Location**: `app_update.dart:216-235`
```dart
final file = File(filePath);
if (await file.exists()) await file.delete(); // Overwrites only
```
**Risk**: Failed 200MB download leaves partial file; no resume capability on retry.
**Fix**:
- Write to `.part` file, rename on success
- Support `Range` header for resume
- Cleanup on app start for orphaned `.part` files

#### 5. **Silent Failure on Network Errors**
**Location**: `app_update.dart:127-129`, `253-256`
```dart
} catch (_) { return null; } // Swallows all exceptions
```
**Risk**: User sees "up to date" when check actually failed (timeout, DNS, rate limit).
**Fix**: Distinguish error types; surface retryable errors to user; exponential backoff.

#### 6. **No Rate Limit Handling for GitHub API**
**Location**: `app_update.dart:98-104`
**Risk**: Unauthenticated requests: 60/hr. Background checks (6h) + manual checks + CI = easy 403.
**Fix**:
- Use authenticated requests (GitHub App token or PAT) → 5000/hr
- Respect `X-RateLimit-Remaining` header
- Cache release info locally with TTL

#### 7. **FileProvider Path Mismatch Risk**
**Location**: `file_paths.xml:3-7` grants `external-path` + `external-files-path` root
**Risk**: APK saved to `getApplicationDocumentsDirectory()` (internal) but FileProvider includes `external-path` — unnecessary exposure.
**Fix**: Restrict to only needed paths:
```xml
<files-path name="documents" path="." />
<!-- Remove external-path, external-files-path, cache-path -->
```

#### 8. **Version Parsing Edge Cases**
**Location**: `app_update.dart:29-46`
```dart
final parts = core.split(RegExp(r'[.-]'));
// "1.0.0-beta.2" → [1, 0, 0, beta, 2] → parseVersion returns null on "beta"
```
**Risk**: Pre-release tags (`v1.0.0-beta.1`, `v1.0.0-rc.1`) treated as invalid → skipped.
**Fix**: Use `pub_semver` package or stricter semver parsing that ignores pre-release suffix for comparison.

---

### 🟢 Medium Priority

#### 9. **No Foreground Service for Large Downloads**
**Risk**: Android 12+ kills background downloads >10 min. APKs can be 100MB+.
**Fix**: Wrap download in `ForegroundService` with progress notification.

#### 10. **Install Intent Doesn't Handle `INSTALL_FAILED_VERSION_DOWNGRADE`**
**Location**: `MainActivity.kt:106-113`
```kotlin
val installIntent = Intent(Intent.ACTION_VIEW).apply { ... }
startActivity(installIntent)
```
**Risk**: User on newer version taps "Update" → silent fail, no feedback.
**Fix**: Use `PackageInstaller.Session` API (API 21+) for programmatic install with callbacks.

#### 11. **No Delta Updates / Incremental Delivery**
**Opportunity**: GitHub releases full APK each time. Consider `Google Play In-App Updates` or custom delta patching for bandwidth savings.

#### 12. **Web "Refresh" Logic Fragile**
**Location**: `app_update.dart:335-341`
```dart
final reloaded = await launchUrl(Uri.base, webOnlyWindowName: '_self');
```
**Risk**: `Uri.base` may not be correct in iframe/PWA context; no service worker cache bust.
**Fix**: Use `window.location.reload()` via `js` interop; append cache-bust param.

---

## Android Manifest / Build Config Audit

| Item | Status | Notes |
|------|--------|-------|
| `REQUEST_INSTALL_PACKAGES` | ✅ Declared | Missing runtime check |
| `FileProvider` authority | ✅ `${applicationId}.fileprovider` | Correct |
| `file_paths.xml` | ⚠️ Overly permissive | Remove `external-*` paths |
| `usesCleartextTraffic` | ❌ Not set | OK (HTTPS only) |
| `networkSecurityConfig` | ❌ Not set | Add for cert pinning |
| `android:allowBackup` | ❌ Default true | Set `false` for security |
| `extractNativeLibs` | ❌ Default true | Set `false` (APK smaller, faster install) |

---

## Recommended Fix Priority Order

| Sprint | Fix | Effort |
|--------|-----|--------|
| **1** | APK signature verification + GitHub cert pinning | Medium |
| **1** | `REQUEST_INSTALL_PACKAGES` runtime check | Low |
| **2** | Download resume + `.part` cleanup | Medium |
| **2** | Rate limit handling + authenticated GitHub API | Low |
| **3** | FileProvider path tightening | Low |
| **3** | Version parsing for pre-release tags | Low |
| **4** | Foreground service for downloads | Medium |
| **4** | PackageInstaller.Session API | High |

---

## Code Snippets for Critical Fixes

### 1. APK Signature Verification (Add to `app_update.dart`)
```dart
import 'package:archive/archive.dart';

static bool verifyApkSignature(List<int> bytes, String expectedCertSha256) {
  // Extract APK signing block (APK Signature Scheme v2/v3)
  // See: https://source.android.com/docs/security/apksigning/v2
  final archive = ZipDecoder().decodeBytes(bytes);
  for (final file in archive) {
    if (file.name.startsWith('META-INF/') && file.name.endsWith('.RSA')) {
      // Parse PKCS#7, extract certificate chain, compute SHA-256 of leaf cert
      // Compare to expectedCertSha256 (pinned at build time)
      // For production: use `apksig` or custom ASN.1 parser
      return certSha256 == expectedCertSha256;
    }
  }
  return false;
}
```

### 2. GitHub API Certificate Pinning
```dart
// In a new HttpClient wrapper:
static SecurityContext _pinnedContext() {
  final context = SecurityContext(withTrustedRoots: false);
  // Pin GitHub's current TLS cert (rotate annually)
  context.setTrustedCertificatesBytes(githubCertDer);
  return context;
}

static final _httpClient = HttpClient(context: _pinnedContext());
```

### 3. Install Permission Check (Android Native)
```kotlin
// In MainActivity.kt installApk():
private fun installApk(filePath: String) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        val pm = packageManager
        if (!pm.canRequestPackageInstalls()) {
            // Launch settings for "Install unknown apps"
            val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES)
                .setData(Uri.parse("package:$packageName"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            throw SecurityException("Install unknown apps not allowed")
        }
    }
    // ... existing install logic
}
```

### 4. Download Resume with `.part` File
```dart
static Future<String?> downloadAndInstall(...) async {
  final partFile = File('$filePath.part');
  int startByte = 0;
  if (await partFile.exists()) {
    startByte = await partFile.length();
  }

  final request = http.Request('GET', Uri.parse(apkUrl))
    ..headers.addAll({
      'User-Agent': 'BRO-chat-app',
      if (startByte > 0) 'Range': 'bytes=$startByte-',
    });

  final streamed = await _httpClient.send(request);
  // ... append to partFile, rename on success
}
```

---

## Verdict

**The updater is functionally solid but cryptographically incomplete.**

| Priority | Blockers for Production |
|----------|------------------------|
| 🔴 **P0** | APK signature verification, GitHub cert pinning, install permission check |
| 🟡 **P1** | Download resume, rate limiting, FileProvider tightening |
| 🟢 **P2** | Foreground service, delta updates, pre-release version parsing |

**Estimated effort to P0**: ~2-3 days (1 day native, 1 day Dart, 1 day testing)

---

*Report generated by autonomous analysis. No code changes made.*