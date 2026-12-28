import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/profile.dart';
import 'encrypted_store.dart';

/// Device-local encrypted cache for conversation lists, recent messages and
/// drafts. Every key is scoped to the signed-in account so switching accounts
/// on a shared device cannot reveal another user's cached content.
class LocalCache {
  LocalCache._();

  static const _prefix = 'bro.cache.v1.';
  static const _maxConversations = 100;
  static const _maxMessages = 200;

  static String _conversationKey(String userId) => '$_prefix.conv.$userId';
  static String _messageKey(String userId, String conversationId) =>
      '$_prefix.msg.$userId.$conversationId';
  static String _draftKey(String userId, String conversationId) =>
      '$_prefix.draft.$userId.$conversationId';

  static Future<void> saveConversations(
    String userId,
    List<Conversation> conversations,
  ) async {
    try {
      final trimmed = conversations.take(_maxConversations).toList();
      final raw = jsonEncode(trimmed.map((c) => c.toJson()).toList());
      final encrypted = await EncryptedStore.encryptString(
        raw,
        aad: _conversationKey(userId),
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_conversationKey(userId), encrypted);
    } catch (e) {
      debugPrint('LocalCache.saveConversations failed: $e');
    }
  }

  static Future<List<Conversation>?> loadConversations(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = await EncryptedStore.decryptString(
        prefs.getString(_conversationKey(userId)),
        aad: _conversationKey(userId),
      );
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final conversations = <Conversation>[];
      for (final item in decoded.whereType<Map>()) {
        try {
          conversations.add(
            Conversation.fromJson(Map<String, dynamic>.from(item)),
          );
        } catch (e) {
          debugPrint('LocalCache skipped a malformed conversation: $e');
        }
      }
      if (decoded.isNotEmpty && conversations.isEmpty) return null;
      return conversations;
    } catch (e) {
      debugPrint('LocalCache.loadConversations failed: $e');
      return null;
    }
  }

  static Future<void> saveMessages(
    String userId,
    String conversationId,
    List<Message> messages,
  ) async {
    try {
      final trimmed = messages.length > _maxMessages
          ? messages.sublist(messages.length - _maxMessages)
          : messages;
      final key = _messageKey(userId, conversationId);
      final raw = jsonEncode(trimmed.map((m) => m.toJson()).toList());
      final encrypted = await EncryptedStore.encryptString(raw, aad: key);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, encrypted);
    } catch (e) {
      debugPrint('LocalCache.saveMessages failed: $e');
    }
  }

  static Future<List<Message>?> loadMessages(
    String userId,
    String conversationId,
  ) async {
    try {
      final key = _messageKey(userId, conversationId);
      final prefs = await SharedPreferences.getInstance();
      final raw = await EncryptedStore.decryptString(
        prefs.getString(key),
        aad: key,
      );
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final messages = <Message>[];
      for (final item in decoded.whereType<Map>()) {
        try {
          messages.add(Message.fromJson(Map<String, dynamic>.from(item)));
        } catch (e) {
          debugPrint('LocalCache skipped a malformed message: $e');
        }
      }
      if (decoded.isNotEmpty && messages.isEmpty) return null;
      return messages;
    } catch (e) {
      debugPrint('LocalCache.loadMessages failed: $e');
      return null;
    }
  }

  static Future<void> saveDraft(
    String userId,
    String conversationId,
    String text,
  ) async {
    try {
      final key = _draftKey(userId, conversationId);
      final prefs = await SharedPreferences.getInstance();
      final encrypted = await EncryptedStore.encryptString(text, aad: key);
      await prefs.setString(key, encrypted);
    } catch (e) {
      debugPrint('LocalCache.saveDraft failed: $e');
    }
  }

  static Future<String?> loadDraft(
    String userId,
    String conversationId,
  ) async {
    try {
      final key = _draftKey(userId, conversationId);
      final prefs = await SharedPreferences.getInstance();
      return await EncryptedStore.decryptString(
        prefs.getString(key),
        aad: key,
      );
    } catch (e) {
      debugPrint('LocalCache.loadDraft failed: $e');
      return null;
    }
  }

  static Future<void> clearDraft(
    String userId,
    String conversationId,
  ) async {
    await saveDraft(userId, conversationId, '');
  }

  /// Clears a sent draft only when it still contains the delivered text. A
  /// newer draft typed while the message was in flight must be preserved.
  static Future<void> clearDraftIfMatches(
    String userId,
    String conversationId,
    String text,
  ) async {
    final current = await loadDraft(userId, conversationId);
    if (current != null && current.trim() == text.trim()) {
      await clearDraft(userId, conversationId);
    }
  }

  static Future<void> clearUser(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final toRemove = prefs.getKeys().where((key) =>
          key == _conversationKey(userId) ||
          key.startsWith('$_prefix.msg.$userId.') ||
          key.startsWith('$_prefix.draft.$userId.'));
      await Future.wait(toRemove.map(prefs.remove));
    } catch (e) {
      debugPrint('LocalCache.clearUser failed: $e');
    }
  }
}
