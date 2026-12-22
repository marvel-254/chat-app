import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pointycastle/digests/sha256.dart';

/// Outcome of a download attempt.
sealed class DownloadOutcome {
  const DownloadOutcome();
}

/// The APK was downloaded, verified (digest + ZIP header) and renamed to its
/// final path.
class DownloadCompleted extends DownloadOutcome {
  const DownloadCompleted(this.finalPath, this.totalBytes);
  final String finalPath;
  final int totalBytes;
}

/// The download failed but the partial file is preserved and safe to resume
/// (e.g. transient network error, timeout, connection reset).
class DownloadResumableFailure extends DownloadOutcome {
  const DownloadResumableFailure(this.message);
  final String message;
}

/// The download failed permanently for this attempt and the partial must be
/// discarded (e.g. digest mismatch, corrupt data, server error). Retrying will
/// start clean.
class DownloadFailed extends DownloadOutcome {
  const DownloadFailed(this.message, {this.discardPartial = true});
  final String message;
  final bool discardPartial;
}

/// Hard ceiling on a single update APK, well above any realistic BRO split APK
/// but far below "unbounded". ~2 GB.
const int kMaxDownloadBytes = 2 * 1024 * 1024 * 1024;

/// Default per-chunk idle timeout; a stalled connection raises rather than
/// hanging forever.
const Duration kDownloadIdleTimeout = Duration(seconds: 60);

/// Downloads `uri` into [partPath], resuming from any existing partial, and
/// on success moves it to [finalPath] after verifying the ZIP header and
/// SHA-256 [expectedSha256].
///
/// The partial file lifecycle is deterministic:
/// * A 206 with a matching `Content-Range` appends.
/// * A 200 while a partial exists means the server ignored Range → restart.
/// * A 416 means the partial is longer than the resource → discard and signal
///   a clean restart.
/// * Transient transport errors preserve the partial for the next attempt.
///
/// [expectedSha256] must be a `sha256:<hex>` string. When null, only the ZIP
/// header is checked (the caller is responsible for enforcing digest policy).
Future<DownloadOutcome> downloadApk({
  required http.Client client,
  required Uri uri,
  required String partPath,
  required String finalPath,
  required void Function(double progress, int downloaded, int total) onProgress,
  String? expectedSha256,
  Duration connectTimeout = const Duration(seconds: 30),
  Duration idleTimeout = kDownloadIdleTimeout,
  int maxBytes = kMaxDownloadBytes,
  Map<String, String> extraHeaders = const {},
}) async {
  final part = File(partPath);
  final existing = await part.exists() ? await part.length() : 0;

  final request = http.Request('GET', uri)
    ..headers['User-Agent'] = 'BRO-chat-app'
    ..headers.addAll(extraHeaders);
  if (existing > 0) {
    request.headers[HttpHeaders.rangeHeader] = 'bytes=$existing-';
  }

  try {
    final streamed = client.send(request).timeout(connectTimeout);
    final sent = await streamed;
    final finalUrl = sent.request?.url ?? uri;
    if (finalUrl.scheme != 'https' ||
        !_isTrustedDownloadHost(finalUrl.host)) {
      return const DownloadFailed('The update was redirected to an untrusted host.');
    }

    if (sent.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
      // The stored partial is beyond the resource length (e.g. server replaced
      // the file). Discard it so the next attempt starts clean.
      await _safeDelete(part);
      return const DownloadFailed(
        'The partial update is out of date. Starting the download again.',
        discardPartial: true,
      );
    }

    if (sent.statusCode == HttpStatus.ok) {
      // Server ignored the Range request (or there was no partial). Restart
      // from zero so we never append to a stale file.
      if (existing > 0) await _safeDelete(part);
      return await _consume(
        client: client,
        streamed: sent,
        part: part,
        start: 0,
        expectedSha256: expectedSha256,
        onProgress: onProgress,
        idleTimeout: idleTimeout,
        maxBytes: maxBytes,
        partPath: partPath,
        finalPath: finalPath,
      );
    }

    if (sent.statusCode != HttpStatus.partialContent) {
      await _safeDelete(part);
      return DownloadFailed('The update server returned HTTP ${sent.statusCode}.');
    }

    // 206: validate the Content-Range actually matches our requested offset.
    final contentRange = _header(sent.headers, contentRangeHeader);
    final expectedRange = 'bytes $existing-';
    if (contentRange == null ||
        !contentRange.toLowerCase().startsWith(expectedRange.toLowerCase())) {
      await _safeDelete(part);
      return const DownloadFailed(
        'The server returned an unexpected range. Starting the download again.',
        discardPartial: true,
      );
    }

    // Content-Range end / total can give us the true total for progress.
    final total = _parseTotalFromContentRange(contentRange) ?? -1;
    if (total > maxBytes) {
      await _safeDelete(part);
      return const DownloadFailed('The update is too large to download.');
    }

    return await _consume(
      client: client,
      streamed: sent,
      part: part,
      start: existing,
      expectedSha256: expectedSha256,
      onProgress: onProgress,
      idleTimeout: idleTimeout,
      maxBytes: maxBytes,
      partPath: partPath,
      finalPath: finalPath,
      resumeTotalOverride: total,
    );
  } on TimeoutException {
    // Preserve the partial so the next attempt resumes.
    return const DownloadResumableFailure(
        'The update download timed out. It will resume where it left off.');
  } on SocketException {
    return const DownloadResumableFailure(
        'The update network connection was lost. It will resume automatically.');
  } on http.ClientException {
    return const DownloadResumableFailure(
        'The update network connection was lost. It will resume automatically.');
  } on HandshakeException {
    return const DownloadResumableFailure(
        'The update server certificate could not be verified. Check your connection and try again.');
  } catch (e) {
    // Unexpected: preserve partial but flag for a clean retry if it looks
    // like a filesystem/HTTP protocol issue.
    return DownloadResumableFailure('The update download failed: $e');
  }
}

Future<DownloadOutcome> _consume({
  required http.Client client,
  required http.StreamedResponse streamed,
  required File part,
  required int start,
  required String? expectedSha256,
  required void Function(double, int, int) onProgress,
  required Duration idleTimeout,
  required int maxBytes,
  required String partPath,
  required String finalPath,
  int? resumeTotalOverride,
}) async {
  final contentLength = streamed.contentLength;
  final int total;
  if (resumeTotalOverride != null) {
    total = resumeTotalOverride;
  } else if (contentLength == null) {
    total = -1;
  } else {
    total = start + contentLength;
  }

  if (total > maxBytes && total > 0) {
    await _safeDelete(part);
    return const DownloadFailed('The update is too large to download.');
  }

  final digest = SHA256Digest();
  if (start > 0) {
    // Hash the existing partial so the final digest covers the whole file.
    await for (final chunk in part.openRead()) {
      digest.update(Uint8List.fromList(chunk), 0, chunk.length);
    }
  }

  final sink = part.openWrite(
    mode: start > 0 ? FileMode.append : FileMode.write,
  );
  var downloaded = start;
  try {
    await for (final chunk in streamed.stream.timeout(idleTimeout)) {
      sink.add(chunk);
      digest.update(Uint8List.fromList(chunk), 0, chunk.length);
      downloaded += chunk.length;
      if (downloaded > maxBytes) {
        await sink.close();
        await _safeDelete(part);
        return const DownloadFailed('The update is too large to download.');
      }
      onProgress(
        total > 0 ? (downloaded / total).clamp(0.0, 1.0) : -1.0,
        downloaded,
        total,
      );
    }
    await sink.close();
  } catch (e) {
    try {
      await sink.close();
    } catch (_) {}
    // Preserve the partial; the caller can resume.
    return DownloadResumableFailure('The update download was interrupted: $e');
  }

  final digestBytes = Uint8List(digest.digestSize);
  digest.doFinal(digestBytes, 0);
  final actualHex =
      digestBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  final headerBytes = await _readHead(part, 4);
  final headerError = verifyApkHeaderBytes(headerBytes);
  if (headerError != null) {
    await _safeDelete(part);
    return DownloadFailed(headerError);
  }

  if (expectedSha256 != null) {
    final digestError = verifySha256Hex(actualHex, expectedSha256);
    if (digestError != null) {
      await _safeDelete(part);
      return DownloadFailed(digestError);
    }
  }

  // Atomic-ish move: remove any stale final then rename the verified part.
  final finalFile = File(finalPath);
  if (await finalFile.exists()) await _safeDelete(finalFile);
  await part.rename(finalPath);
  onProgress(1.0, downloaded, downloaded > 0 ? downloaded : (total > 0 ? total : downloaded));
  return DownloadCompleted(finalPath, downloaded);
}

const String contentRangeHeader = 'Content-Range';

/// Header lookup that tolerates any casing (proxies/clients are not guaranteed
/// to canonicalize response header names).
String? _header(Map<String, String> headers, String name) {
  final direct = headers[name];
  if (direct != null) return direct;
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == name.toLowerCase()) return entry.value;
  }
  return null;
}

int? _parseTotalFromContentRange(String contentRange) {
  // e.g. "bytes 1024-2047/12345"
  final slash = contentRange.indexOf('/');
  if (slash < 0) return null;
  return int.tryParse(contentRange.substring(slash + 1).trim());
}

Future<void> _safeDelete(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } catch (_) {}
}

Future<List<int>> _readHead(File file, int bytes) async {
  final r = await file.open();
  try {
    return await r.read(bytes);
  } finally {
    await r.close();
  }
}

bool _isTrustedDownloadHost(String host) {
  final h = host.toLowerCase();
  return h == 'github.com' ||
      h == 'api.github.com' ||
      h.endsWith('.github.com') ||
      h.endsWith('.githubusercontent.com');
}

/// Wraps `AppUpdate.verifyApkHeader` for reuse in the downloader (kept here to
/// avoid a circular import; identical behaviour).
String? verifyApkHeaderBytes(List<int> bytes) {
  if (bytes.length < 4) return 'The downloaded file is empty.';
  const signature = [0x50, 0x4B, 0x03, 0x04];
  for (var i = 0; i < 4; i++) {
    if (bytes[i] != signature[i]) {
      return 'The downloaded file is not an Android package.';
    }
  }
  return null;
}

/// Verifies a hex digest string of the form `sha256:<64 hex>`.
/// Returns null on success, or a human-readable error.
String? verifySha256Hex(String actualHex, String? expectedDigest) {
  final expected = expectedDigest?.trim().toLowerCase();
  if (expected == null || !expected.startsWith('sha256:') ||
      expected.length != 71) {
    // Missing/malformed digest: the caller decides whether that is fatal for
    // this asset. Here we treat an unusable digest as a hard failure so a
    // corrupt/absent checksum can never silently pass.
    return 'The release is missing a valid SHA-256 checksum.';
  }
  final announced = expected.substring(7);
  if (RegExp(r'^[0-9a-f]{64}$').hasMatch(announced) && actualHex == announced) {
    return null;
  }
  return 'The update did not match the checksum published on GitHub.';
}

/// Convenience: decode a JSON asset digest field (`sha256:...`) to the same
/// format, or null when absent/malformed.
String? normalizeAssetDigest(Object? digest) {
  if (digest is! String) return null;
  final trimmed = digest.trim().toLowerCase();
  if (!trimmed.startsWith('sha256:')) return null;
  final hex = trimmed.substring(7);
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hex)) return null;
  return trimmed;
}