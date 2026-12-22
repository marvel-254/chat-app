// APK asset selection for Android ABI compatibility.
//
// Pure, testable logic with no Flutter/I/O dependencies.

/// Classification of an APK asset name for ABI selection.
enum ApkKind {
  /// A specific-ABI APK (e.g. `arm64-v8a`, `armeabi-v7a`, `x86_64`).
  abiSpecific,
  /// An APK that runs on any ABI (e.g. `universal`, or a name with no ABI hint).
  universal,
}

/// The outcome of picking an APK for a device ABI.
sealed class ApkSelection {
  const ApkSelection();
}

/// A single, unambiguous APK was chosen.
class ApkChosen extends ApkSelection {
  const ApkChosen(this.url, this.digest, this.kind);
  final String url;
  final String? digest;
  final ApkKind kind;
}

/// More than one asset claims the same ABI — ambiguous; refuse to guess.
class ApkAmbiguous extends ApkSelection {
  const ApkAmbiguous(this.abi, this.count);
  final String abi;
  final int count;
}

/// No APK matches the device ABI and there is no universal fallback.
class ApkIncompatible extends ApkSelection {
  const ApkIncompatible(this.deviceAbi, this.availableAbis);
  final String? deviceAbi;
  final List<String> availableAbis;
}

/// Extract the ABI an APK name targets, or null when it carries no ABI hint.
String? abiFromName(String lowerName) {
  // Order matters: check the most specific tokens first.
  const markers = <String, String>{
    'arm64-v8a': 'arm64-v8a',
    'arm64-v8': 'arm64-v8a',
    'arm64': 'arm64-v8a', // generic 64-bit ARM
    'armeabi-v7a': 'armeabi-v7a',
    'armeabi': 'armeabi-v7a',
    'x86_64': 'x86_64',
    'x86': 'x86_64', // generic 64-bit x86
  };
  for (final entry in markers.entries) {
    if (lowerName.contains(entry.key)) return entry.value;
  }
  return null;
}

/// True when the name declares itself universal/all-ABIs.
bool isUniversalName(String lowerName) {
  const markers = ['universal', 'allabis', 'all-abis', 'allarch', 'all-arch'];
  return markers.any((m) => lowerName.contains(m));
}

/// Select an APK for [deviceAbi] with explicit ambiguity/incompatibility
/// reporting.
///
/// Preference: exact ABI-specific APK → universal APK → (only when [deviceAbi]
/// is null/unknown and no universal exists) the first ABI-specific APK.
/// Ambiguous duplicates are rejected. A named ABI that is absent but has a
/// universal returns the universal; absent with no universal returns
/// [ApkIncompatible] so the caller can show a clear recovery message.
ApkSelection selectApk(Object? rawAssets, String? deviceAbi) {
  if (rawAssets is! List) return const ApkIncompatible(null, []);
  final abi = deviceAbi?.trim().toLowerCase();

  final byAbi = <String, List<Map<String, dynamic>>>{};
  final universals = <Map<String, dynamic>>[];

  for (final asset in rawAssets) {
    if (asset is! Map) continue;
    final name = asset['name'] as String? ?? '';
    final url = asset['browser_download_url'] as String?;
    if (url == null || !name.toLowerCase().endsWith('.apk')) continue;
    final lower = name.toLowerCase();
    if (isUniversalName(lower)) {
      universals.add(Map<String, dynamic>.from(asset));
      continue;
    }
    final assetAbi = abiFromName(lower);
    if (assetAbi != null) {
      (byAbi[assetAbi] ??= []).add(Map<String, dynamic>.from(asset));
    } else {
      // A name with no ABI and no universal marker (e.g. `app-release.apk`
      // from an older build) is treated as universal by convention.
      universals.add(Map<String, dynamic>.from(asset));
    }
  }

  String? digestOf(Map<String, dynamic> a) => a['digest'] as String?;
  String? urlOf(Map<String, dynamic> a) => a['browser_download_url'] as String?;

  if (abi != null) {
    final matches = byAbi[abi];
    if (matches != null) {
      if (matches.length > 1) return ApkAmbiguous(abi, matches.length);
      return ApkChosen(urlOf(matches.first)!, digestOf(matches.first),
          ApkKind.abiSpecific);
    }
    // No exact ABI APK. A universal is a legitimate fallback; otherwise report
    // incompatible so the UI can show a clear recovery message.
    if (universals.isNotEmpty) {
      return ApkChosen(urlOf(universals.first)!, digestOf(universals.first),
          ApkKind.universal);
    }
    return ApkIncompatible(abi, byAbi.keys.toList());
  }

  // Unknown device ABI: prefer a universal; else the first ABI-specific APK
  // (best-effort; the platform installer rejects a truly wrong APK).
  if (universals.isNotEmpty) {
    return ApkChosen(urlOf(universals.first)!, digestOf(universals.first),
        ApkKind.universal);
  }
  if (byAbi.isNotEmpty) {
    final firstAbi = byAbi.keys.first;
    final first = byAbi[firstAbi]!.first;
    return ApkChosen(urlOf(first)!, digestOf(first), ApkKind.abiSpecific);
  }
  return const ApkIncompatible(null, []);
}

/// First usable APK asset, used only as a last-resort best-effort by
/// compatibility wrappers.
Map<String, dynamic>? firstApkAsset(Object? rawAssets) {
  if (rawAssets is! List) return null;
  for (final asset in rawAssets) {
    if (asset is! Map) continue;
    final name = asset['name'] as String? ?? '';
    final url = asset['browser_download_url'] as String?;
    if (url == null || !name.toLowerCase().endsWith('.apk')) continue;
    return Map<String, dynamic>.from(asset);
  }
  return null;
}