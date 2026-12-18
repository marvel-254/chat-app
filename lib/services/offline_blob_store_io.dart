import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'encrypted_store.dart';

/// Stores staged attachment bytes on disk, encrypted with [EncryptedStore].
class OfflineBlobStore {
  OfflineBlobStore._();

  static Future<File> _file(String id) async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/media_outbox');
    if (!await dir.exists()) await dir.create(recursive: true);
    final safe = id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return File('${dir.path}/$safe.bin');
  }

  static Future<bool> write(String id, Uint8List bytes) async {
    try {
      final file = await _file(id);
      final encrypted = await EncryptedStore.encryptBytes(bytes);
      await file.writeAsBytes(encrypted, flush: true);
      return true;
    } catch (e) {
      debugPrint('OfflineBlobStore.write failed: $e');
      return false;
    }
  }

  static Future<Uint8List?> read(String id) async {
    try {
      final file = await _file(id);
      if (!await file.exists()) return null;
      return await EncryptedStore.decryptBytes(await file.readAsBytes());
    } catch (e) {
      debugPrint('OfflineBlobStore.read failed: $e');
      return null;
    }
  }

  static Future<void> delete(String id) async {
    try {
      final file = await _file(id);
      if (await file.exists()) await file.delete();
    } catch (e) {
      debugPrint('OfflineBlobStore.delete failed: $e');
    }
  }

  static Future<void> clear() async {
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/media_outbox');
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}
