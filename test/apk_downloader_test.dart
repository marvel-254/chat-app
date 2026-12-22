import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/digests/sha256.dart';
import 'package:bro_chat/services/apk_downloader.dart';

/// Minimal "APK" bytes: just the ZIP signature plus a body so the header check
/// and digest logic can be exercised without a real package.
Uint8List _apkBytes(int length) {
  final bytes = Uint8List(4 + length)
    ..setRange(0, 4, const [0x50, 0x4b, 0x03, 0x04]);
  for (var i = 4; i < bytes.length; i++) {
    bytes[i] = i % 251;
  }
  return bytes;
}

String _sha256Hex(List<int> bytes) {
  // Use the downloader's own helper via a tiny local implementation so the
  // test is independent of the code under test.
  final digest = SHA256Digest();
  final out = Uint8List(digest.digestSize);
  final input = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  digest.update(input, 0, input.length);
  digest.doFinal(out, 0);
  return out.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// Mock client that serves a fixed payload, honouring Range for resume.
class _RangeClient extends http.BaseClient {
  _RangeClient(this.payload, {this.statusForRange = HttpStatus.partialContent});

  final Uint8List payload;
  final int statusForRange;
  int requestedFrom = -1;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final range = request.headers[HttpHeaders.rangeHeader];
    if (range == null) {
      requestedFrom = 0;
      return _stream(200, payload);
    }
    if (statusForRange == HttpStatus.ok) {
      // Server ignored Range and sent the full representation.
      return _stream(HttpStatus.ok, payload);
    }
    final match = RegExp(r'bytes=(\d+)-').firstMatch(range);
    if (match == null) return _stream(416, <int>[]);
    final start = int.parse(match.group(1)!);
    requestedFrom = start;
    if (start >= payload.length) return _stream(416, <int>[]);
    final chunk = payload.sublist(start);
    return _stream(statusForRange, chunk, total: payload.length, start: start);
  }

  http.StreamedResponse _stream(
      int status, List<int> body, {int? total, int? start}) {
    final headers = <String, String>{'content-type': 'application/octet-stream'};
    if (total != null) {
      headers['content-range'] =
          start == null ? 'bytes 0-${body.length - 1}/$total' : 'bytes $start-${start + body.length - 1}/$total';
    }
    return http.StreamedResponse(
      Stream.value(Uint8List.fromList(body)),
      status,
      headers: headers,
      contentLength: body.length,
    );
  }
}

void main() {
  late Directory tmp;

  setUp(() async => tmp = await Directory.systemTemp.createTemp('apk_dl_'));
  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('downloads fully, verifies header+digest, and renames', () async {
    final payload = _apkBytes(512);
    final digest = 'sha256:${_sha256Hex(payload)}';
    final part = '${tmp.path}/x.part';
    final finalPath = '${tmp.path}/x.apk';
    final progress = <double>[];

    final outcome = await downloadApk(
      client: _RangeClient(payload),
      uri: Uri.parse('https://github.com/a/b.apk'),
      partPath: part,
      finalPath: finalPath,
      expectedSha256: digest,
      onProgress: (p, _, __) => progress.add(p),
    );

    expect(outcome, isA<DownloadCompleted>());
    expect(File(finalPath).existsSync(), isTrue);
    expect(File(part).existsSync(), isFalse);
    expect(progress.last, 1.0);
  });

  test('rejects a digest mismatch and discards the partial', () async {
    final payload = _apkBytes(256);
    final part = '${tmp.path}/bad.part';
    final finalPath = '${tmp.path}/bad.apk';

    final outcome = await downloadApk(
      client: _RangeClient(payload),
      uri: Uri.parse('https://github.com/a/b.apk'),
      partPath: part,
      finalPath: finalPath,
      expectedSha256: 'sha256:${'f' * 64}',
      onProgress: (_, __, ___) {},
    );

    expect(outcome, isA<DownloadFailed>());
    expect(File(part).existsSync(), isFalse);
    expect(File(finalPath).existsSync(), isFalse);
  });

  test('resumes from a partial with a valid 206 and correct digest', () async {
    final payload = _apkBytes(400);
    final digest = 'sha256:${_sha256Hex(payload)}';
    final part = '${tmp.path}/resume.part';
    final finalPath = '${tmp.path}/resume.apk';
    // Seed a valid partial containing the first 150 bytes.
    await File(part).writeAsBytes(payload.sublist(0, 150));

    final outcome = await downloadApk(
      client: _RangeClient(payload),
      uri: Uri.parse('https://github.com/a/b.apk'),
      partPath: part,
      finalPath: finalPath,
      expectedSha256: digest,
      onProgress: (_, __, ___) {},
    );

    expect(outcome, isA<DownloadCompleted>());
    expect(File(finalPath).readAsBytesSync(), equals(payload));
  });

  test('restarts when the server ignores Range and returns 200', () async {
    final payload = _apkBytes(300);
    final digest = 'sha256:${_sha256Hex(payload)}';
    final part = '${tmp.path}/ignore.part';
    final finalPath = '${tmp.path}/ignore.apk';
    // A stale/short partial that the server says to ignore via 200.
    await File(part).writeAsBytes(payload.sublist(0, 40));

    final outcome = await downloadApk(
      client: _RangeClient(payload, statusForRange: HttpStatus.ok),
      uri: Uri.parse('https://github.com/a/b.apk'),
      partPath: part,
      finalPath: finalPath,
      expectedSha256: digest,
      onProgress: (_, __, ___) {},
    );

    expect(outcome, isA<DownloadCompleted>());
    expect(File(finalPath).readAsBytesSync(), equals(payload));
  });

  test('discards the partial on 416 and reports a clean restart', () async {
    final payload = _apkBytes(100);
    final part = '${tmp.path}/stale.part';
    final finalPath = '${tmp.path}/stale.apk';
    // Seed a partial longer than the resource so the Range start is past EOF
    // and the server must answer 416.
    await File(part).writeAsBytes(List.filled(500, 7));

    final outcome = await downloadApk(
      client: _RangeClient(payload),
      uri: Uri.parse('https://github.com/a/b.apk'),
      partPath: part,
      finalPath: finalPath,
      expectedSha256: 'sha256:${_sha256Hex(payload)}',
      onProgress: (_, __, ___) {},
    );

    expect(outcome, isA<DownloadFailed>());
    expect(File(part).existsSync(), isFalse);
  });

  test('rejects downloads larger than the size cap', () async {
    final payload = _apkBytes(1024);
    final part = '${tmp.path}/big.part';
    final finalPath = '${tmp.path}/big.apk';

    final outcome = await downloadApk(
      client: _RangeClient(payload),
      uri: Uri.parse('https://github.com/a/b.apk'),
      partPath: part,
      finalPath: finalPath,
      expectedSha256: 'sha256:${_sha256Hex(payload)}',
      maxBytes: 100,
      onProgress: (_, __, ___) {},
    );

    expect(outcome, isA<DownloadFailed>());
    expect(File(part).existsSync(), isFalse);
  });

  test('requires a valid sha256:<hex> digest', () async {
    final payload = _apkBytes(64);
    final part = '${tmp.path}/strict.part';
    final finalPath = '${tmp.path}/strict.apk';

    // Malformed digest -> hard failure (Phase 6 strictness).
    final bad = await downloadApk(
      client: _RangeClient(payload),
      uri: Uri.parse('https://github.com/a/b.apk'),
      partPath: part,
      finalPath: finalPath,
      expectedSha256: 'sha256:not-a-hex-digest',
      onProgress: (_, __, ___) {},
    );
    expect(bad, isA<DownloadFailed>());
    expect(File(part).existsSync(), isFalse);
  });

  test('normalizeAssetDigest accepts sha256:<64hex> and rejects others', () {
    expect(
      normalizeAssetDigest('sha256:${'a' * 64}'),
      'sha256:${'a' * 64}',
    );
    expect(normalizeAssetDigest('sha256:${'A' * 64}'),
        'sha256:${'a' * 64}'); // normalized lowercase
    expect(normalizeAssetDigest('sha256:short'), isNull);
    expect(normalizeAssetDigest('sha512:${'a' * 128}'), isNull);
    expect(normalizeAssetDigest(null), isNull);
  });
}