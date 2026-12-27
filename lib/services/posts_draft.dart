import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'offline_blob_store.dart';
import 'supabase.dart';

/// Encrypted, per-account local draft for the post composer.
///
/// Image bytes are stored via [OfflineBlobStore] (encrypted on disk /
/// localStorage); the manifest holds only caption, visibility, alt text and
/// blob ids. Drafts are cleared on successful publish or explicit discard.
abstract final class PostsDraftStore {
  static const _keyPrefix = 'bro.posts_draft.v1.';

  static String _key(String userId) => '$_keyPrefix$userId';

  /// Pure JSON encoding for unit tests.
  static String encodeManifest(PostsDraftManifest manifest) =>
      jsonEncode(manifest.toJson());

  static PostsDraftManifest? decodeManifest(String raw) {
    try {
      return PostsDraftManifest.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return null;
    }
  }

  static Future<PostsDraft?> load() async {
    final me = Supa.currentUser?.id;
    if (me == null) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(me));
      if (raw == null) return null;
      final manifest = decodeManifest(raw);
      if (manifest == null) return null;
      final images = <Uint8List>[];
      final names = <String>[];
      for (var i = 0; i < manifest.blobIds.length; i++) {
        final bytes = await OfflineBlobStore.read(manifest.blobIds[i]);
        if (bytes == null) {
          // A missing blob means a truncated draft: drop the whole draft rather
          // than restoring a post with missing photos.
          await clear();
          return null;
        }
        images.add(bytes);
        names.add(i < manifest.names.length ? manifest.names[i] : 'photo.jpg');
      }
      return PostsDraft(
        caption: manifest.caption,
        visibility: manifest.visibility,
        imageDescription: manifest.imageDescription,
        images: images,
        names: names,
      );
    } catch (e) {
      debugPrint('PostsDraftStore.load failed: $e');
      return null;
    }
  }

  // Serializes saves/clears so concurrent auto-saves and a clear() cannot
  // interleave: a new manifest must never be overwritten while another save
  // is still deleting the blobs the old manifest references.
  static Future<void> _lock = Future<void>.value();

  static Future<T> _serialized<T>(Future<T> Function() body) {
    final result = _lock.then((_) => body());
    // Keep the chain alive even if a previous body failed.
    _lock = result.then((_) {}, onError: (_) {});
    return result;
  }

  static Future<void> save({
    required String caption,
    required String visibility,
    required String imageDescription,
    required List<Uint8List> images,
    required List<String> names,
  }) =>
      _serialized(() => _save(
            caption: caption,
            visibility: visibility,
            imageDescription: imageDescription,
            images: images,
            names: names,
          ));

  static Future<void> _save({
    required String caption,
    required String visibility,
    required String imageDescription,
    required List<Uint8List> images,
    required List<String> names,
  }) async {
    final me = Supa.currentUser?.id;
    if (me == null) return;
    final hasContent = caption.trim().isNotEmpty ||
        imageDescription.trim().isNotEmpty ||
        images.isNotEmpty ||
        visibility != 'everyone';
    if (!hasContent) {
      // save() already holds the serialization lock. Calling clear() here
      // would enqueue behind this same operation and deadlock the draft chain.
      await _clear();
      return;
    }
    try {
      final blobIds = <String>[];
      for (var i = 0; i < images.length; i++) {
        final id = 'postdraft_${me}_${i}_${DateTime.now().microsecondsSinceEpoch}';
        final ok = await OfflineBlobStore.write(id, images[i]);
        if (!ok) {
          debugPrint('PostsDraftStore.save: blob write failed, skipping draft');
          return;
        }
        blobIds.add(id);
      }
      final manifest = PostsDraftManifest(
        caption: caption,
        visibility: visibility,
        imageDescription: imageDescription,
        blobIds: blobIds,
        names: names,
        savedAt: DateTime.now().toIso8601String(),
      );
      final prefs = await SharedPreferences.getInstance();
      // Remove the previous draft's blobs after writing the new manifest.
      final oldRaw = prefs.getString(_key(me));
      final old = oldRaw == null ? null : decodeManifest(oldRaw);
      await prefs.setString(_key(me), encodeManifest(manifest));
      if (old != null) {
        for (final id in old.blobIds) {
          if (!blobIds.contains(id)) await OfflineBlobStore.delete(id);
        }
      }
    } catch (e) {
      debugPrint('PostsDraftStore.save failed: $e');
    }
  }

  static Future<void> clear() =>
      _serialized(() => _clear());

  static Future<void> _clear() async {
    final me = Supa.currentUser?.id;
    if (me == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(me));
      final manifest = raw == null ? null : decodeManifest(raw);
      await prefs.remove(_key(me));
      if (manifest != null) {
        for (final id in manifest.blobIds) {
          await OfflineBlobStore.delete(id);
        }
      }
    } catch (_) {}
  }
}

@immutable
class PostsDraftManifest {
  const PostsDraftManifest({
    required this.caption,
    required this.visibility,
    required this.imageDescription,
    required this.blobIds,
    required this.names,
    required this.savedAt,
  });

  final String caption;
  final String visibility;
  final String imageDescription;
  final List<String> blobIds;
  final List<String> names;
  final String savedAt;

  Map<String, dynamic> toJson() => {
        'caption': caption,
        'visibility': visibility,
        'image_description': imageDescription,
        'blob_ids': blobIds,
        'names': names,
        'saved_at': savedAt,
      };

  factory PostsDraftManifest.fromJson(Map<String, dynamic> json) =>
      PostsDraftManifest(
        caption: json['caption'] as String? ?? '',
        visibility: json['visibility'] as String? ?? 'everyone',
        imageDescription: json['image_description'] as String? ?? '',
        blobIds: (json['blob_ids'] as List?)?.cast<String>() ?? const [],
        names: (json['names'] as List?)?.cast<String>() ?? const [],
        savedAt: json['saved_at'] as String? ?? '',
      );
}

@immutable
class PostsDraft {
  const PostsDraft({
    required this.caption,
    required this.visibility,
    required this.imageDescription,
    required this.images,
    required this.names,
  });

  final String caption;
  final String visibility;
  final String imageDescription;
  final List<Uint8List> images;
  final List<String> names;
}
