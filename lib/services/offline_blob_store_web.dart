import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'encrypted_store.dart';

/// Web fallback for staged attachment bytes (SharedPreferences/localStorage),
/// still encrypted by [EncryptedStore].
class OfflineBlobStore {
  OfflineBlobStore._();

  static const _prefix = 'bro.media_blob.v1.';

  static Future<bool> write(String id, Uint8List bytes) async {
    try {
      final encrypted =
          await EncryptedStore.encryptString(base64Encode(bytes), aad: id);
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString('$_prefix$id', encrypted);
    } catch (e) {
      debugPrint('OfflineBlobStore.write failed: $e');
      return false;
    }
  }

  static Future<Uint8List?> read(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefix$id');
      final decoded = await EncryptedStore.decryptString(raw, aad: id);
      if (decoded == null) return null;
      return Uint8List.fromList(base64Decode(decoded));
    } catch (e) {
      debugPrint('OfflineBlobStore.read failed: $e');
      return null;
    }
  }

  static Future<void> delete(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_prefix$id');
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where((k) => k.startsWith(_prefix))) {
        await prefs.remove(key);
      }
    } catch (_) {}
  }
}
