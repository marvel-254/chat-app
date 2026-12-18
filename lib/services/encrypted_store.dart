import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/export.dart';

/// AES-256-GCM helper for device-local caches, drafts and the outbox.
///
/// The random key lives in the platform secure store (Keychain / Keystore /
/// WebCrypto-backed storage) and never enters SharedPreferences. Test or
/// unsupported hosts fall back to an in-memory key so local state stays
/// encrypted at rest and simply expires with the process.
class EncryptedStore {
  EncryptedStore._();

  static const _secureKeyName = 'bro.local_cache_key.v1';
  static const _prefix = 'v1:';
  static const _fileMagic = [0x42, 0x52, 0x4f, 0x31]; // BRO1

  static const _secure = FlutterSecureStorage();
  static Future<Uint8List>? _keyFuture;

  static Uint8List _randomBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => random.nextInt(256)),
    );
  }

  static Future<Uint8List> _key() {
    final existing = _keyFuture;
    if (existing != null) return existing;
    final future = _loadKey();
    _keyFuture = future;
    return future;
  }

  static Future<Uint8List> _loadKey() async {
    try {
      final stored = await _secure.read(key: _secureKeyName);
      if (stored != null && stored.isNotEmpty) {
        final decoded = base64Decode(stored);
        if (decoded.length == 32) return Uint8List.fromList(decoded);
      }
      final generated = _randomBytes(32);
      await _secure.write(key: _secureKeyName, value: base64Encode(generated));
      return generated;
    } catch (e) {
      debugPrint(
          'EncryptedStore: secure key unavailable, using memory key: $e');
      return _randomBytes(32);
    }
  }

  static Future<String> encryptString(String plaintext, {String? aad}) async {
    final key = await _key();
    final iv = _randomBytes(12);
    final gcm = GCMBlockCipher(AESEngine())
      ..init(
        true,
        AEADParameters(
          KeyParameter(key),
          128,
          iv,
          aad == null ? Uint8List(0) : Uint8List.fromList(utf8.encode(aad)),
        ),
      );
    final encrypted = gcm.process(Uint8List.fromList(utf8.encode(plaintext)));
    return '$_prefix${base64Encode(iv)}:${base64Encode(encrypted)}';
  }

  static Future<String?> decryptString(String? payload, {String? aad}) async {
    if (payload == null || payload.isEmpty) return null;
    if (!payload.startsWith(_prefix)) return null;
    try {
      final parts = payload.substring(_prefix.length).split(':');
      if (parts.length != 2) return null;
      final iv = base64Decode(parts[0]);
      final encrypted = base64Decode(parts[1]);
      if (iv.length != 12 || encrypted.length < 16) return null;
      final key = await _key();
      final gcm = GCMBlockCipher(AESEngine())
        ..init(
          false,
          AEADParameters(
            KeyParameter(key),
            128,
            Uint8List.fromList(iv),
            aad == null ? Uint8List(0) : Uint8List.fromList(utf8.encode(aad)),
          ),
        );
      return utf8.decode(gcm.process(Uint8List.fromList(encrypted)));
    } catch (e) {
      debugPrint('EncryptedStore: decrypt failed: $e');
      return null;
    }
  }

  /// Encrypts raw bytes with a small versioned header, suitable for local
  /// staged media files.
  static Future<Uint8List> encryptBytes(Uint8List plaintext) async {
    final key = await _key();
    final iv = _randomBytes(12);
    final gcm = GCMBlockCipher(AESEngine())
      ..init(
        true,
        AEADParameters(KeyParameter(key), 128, iv, Uint8List(0)),
      );
    final encrypted = gcm.process(plaintext);
    final output = Uint8List(_fileMagic.length + iv.length + encrypted.length);
    output.setRange(0, _fileMagic.length, _fileMagic);
    output.setRange(_fileMagic.length, _fileMagic.length + iv.length, iv);
    output.setRange(_fileMagic.length + iv.length, output.length, encrypted);
    return output;
  }

  static Future<Uint8List?> decryptBytes(Uint8List payload) async {
    if (payload.length < _fileMagic.length + 12 + 16) return null;
    for (var i = 0; i < _fileMagic.length; i++) {
      if (payload[i] != _fileMagic[i]) return null;
    }
    try {
      final key = await _key();
      final iv = payload.sublist(_fileMagic.length, _fileMagic.length + 12);
      final encrypted = payload.sublist(_fileMagic.length + 12);
      final gcm = GCMBlockCipher(AESEngine())
        ..init(
          false,
          AEADParameters(
            KeyParameter(key),
            128,
            Uint8List.fromList(iv),
            Uint8List(0),
          ),
        );
      return gcm.process(Uint8List.fromList(encrypted));
    } catch (e) {
      debugPrint('EncryptedStore: byte decrypt failed: $e');
      return null;
    }
  }
}
