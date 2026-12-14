import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/supabase.dart';

/// Downloads, saves and shares message attachments while preserving the
/// original file name where available. Media is pulled from Supabase storage
/// through the same signed URLs the chat uses, so conversation membership and
/// message-visibility rules continue to apply.
class AttachmentMedia {
  static const _maxBytes = 64 * 1024 * 1024;

  /// Resolve a signed URL, download the bytes, and persist them to a
  /// platform cache directory so native share/save flows can use them.
  /// Returns the local file path.
  static Future<File> download(String objectPath, String fileName) async {
    final url = await Supa.attachmentUrl(objectPath);
    final response = await http.get(Uri.parse(url)).timeout(
          const Duration(seconds: 30),
        );
    if (response.statusCode != 200) {
      throw AttachmentError(
        "We couldn't download this file (${response.statusCode}).",
      );
    }
    if (response.bodyBytes.isEmpty) {
      throw const AttachmentError("This file appears to be empty.");
    }
    if (response.bodyBytes.length > _maxBytes) {
      throw const AttachmentError("This file is too large to download.");
    }
    final dir = await getTemporaryDirectory();
    final safeName = _safeFileName(fileName);
    final file = File('${dir.path}/$safeName');
    await file.writeAsBytes(response.bodyBytes, flush: true);
    return file;
  }

  /// Save the bytes to the device photo gallery (images/videos on mobile).
  /// Returns an error string when saving is unsupported or denied.
  static Future<String?> saveToGallery(Uint8List bytes, String fileName) async {
    if (kIsWeb) {
      return "Saving to the gallery isn't available on the web. "
          'Use Download instead.';
    }
    try {
      final isVideo =
          fileName.toLowerCase().endsWith('.mp4') ||
          fileName.toLowerCase().endsWith('.mov') ||
          fileName.toLowerCase().endsWith('.webm');
      if (isVideo && !await Gal.hasAccess(toAlbum: true)) {
        await Gal.requestAccess(toAlbum: true);
      } else if (!await Gal.hasAccess()) {
        await Gal.requestAccess();
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(bytes, flush: true);
      if (isVideo) {
        await Gal.putVideo(file.path, album: 'BRO');
      } else {
        await Gal.putImage(file.path, album: 'BRO');
      }
      return null;
    } on GalException catch (e) {
      return 'Saving was denied. You can download the file instead. '
          '(${e.type.name.toLowerCase()})';
    } catch (_) {
      return "We couldn't save this to the gallery.";
    }
  }

  /// Open the platform share sheet with the downloaded attachment.
  static Future<void> share(String objectPath, String fileName) async {
    final file = await download(objectPath, fileName);
    final result = await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path, mimeType: _mimeFor(fileName))]),
    );
    if (result.status == ShareResultStatus.dismissed) {
      return;
    }
  }

  static String _safeFileName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[^\w.\-]+'), '_');
    return cleaned.isEmpty ? 'attachment' : cleaned;
  }

  static String _mimeFor(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.mp4')) return 'video/mp4';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    if (lower.endsWith('.webm')) return 'video/webm';
    if (lower.endsWith('.mp3')) return 'audio/mpeg';
    if (lower.endsWith('.wav')) return 'audio/wav';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.zip')) return 'application/zip';
    return 'application/octet-stream';
  }
}

class AttachmentError implements Exception {
  const AttachmentError(this.message);
  final String message;
  @override
  String toString() => message;
}
