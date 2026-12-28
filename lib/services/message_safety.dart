import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/profile.dart';
import 'legacy_message_codec.dart';

/// Message validation, rate limiting, and send operations.
///
/// Handles anti-spam checks (rate limits, suspicious links, max length)
/// and the actual message insert with optional reply-to and expiry.
class MessageSafety {
  MessageSafety._();

  static SupabaseClient get _client => Supabase.instance.client;
  static User? get _currentUser => _client.auth.currentUser;

  // Client-side anti-spam guard. This is ADVISORY ONLY — it lives in process
  // memory and can be bypassed by a modified client or app restart. The
  // authoritative, un-bypassable limit is enforced server-side by
  // public.check_message_rate() via the guard_message_insert trigger.
  static DateTime? _lastMessageTime;
  static int _messageCountInWindow = 0;
  static const int _maxMessagesPerMinute = 30;
  static const int _maxMessageLength = 4000;
  static const int _maxMessageEnvelopeLength = 1000000;

  static bool _checkRateLimit() {
    final now = DateTime.now();
    if (_lastMessageTime == null ||
        now.difference(_lastMessageTime!).inMinutes >= 1) {
      _lastMessageTime = now;
      _messageCountInWindow = 1;
      return true;
    }
    if (_messageCountInWindow >= _maxMessagesPerMinute) {
      return false;
    }
    _messageCountInWindow++;
    return true;
  }

  static bool _containsSuspiciousLinks(String content) {
    final suspiciousPatterns = [
      r'bit\.ly',
      r'tinyurl\.com',
      r't\.co',
      r'goo\.gl',
      r'is\.gd',
      r'v\.gd',
      r'ow\.ly',
      r'buff\.ly',
      r'adf\.ly',
      r'bc\.vc',
      r'cutt\.ly',
      r'shorte\.st',
      r'clicky\.me',
      r'tr\.im',
    ];
    for (final pattern in suspiciousPatterns) {
      if (RegExp(pattern, caseSensitive: false).hasMatch(content)) {
        return true;
      }
    }
    return false;
  }

  /// Returns an error message if the content is invalid, or [null] if OK.
  /// Offline enqueue uses [checkRateLimit] false because delivery will perform
  /// the authoritative rate-limit check again when connectivity returns.
  static String? validateContent(
    String content, {
    bool checkRateLimit = true,
  }) {
    if (content.trim().isEmpty) {
      return 'Write a little something before sending.';
    }
    if (content.length > _maxMessageLength) {
      return "That's a bit long — try shortening it to $_maxMessageLength characters.";
    }
    if (checkRateLimit && !_checkRateLimit()) {
      return "You're sending a bit fast. Take a breath and try again in a moment.";
    }
    if (_containsSuspiciousLinks(content)) {
      return "That message looks like it might be unsafe, so we held it back.";
    }
    return null;
  }

  /// Validate the stored payload separately from its plaintext validation
  /// input. Encrypted envelopes can be larger than the plaintext message while
  /// remaining within the database's 1,000,000-character envelope limit.
  static String? validateEnvelope(String content) {
    if (content.runes.length > _maxMessageEnvelopeLength) {
      return 'That message is too large to send.';
    }
    return null;
  }

  /// Send a message with optional reply-to and expiry.
  /// Throws [StateError] if content fails validation.
  /// Messages are stored as server-readable plaintext rows.
  static Future<Message> send({
    required String conversationId,
    required String content,
    String? messageId,
    String? validationContent,
    String contentFormat = LegacyMessageCodec.plaintext,
    String? replyToId,
    Duration? expiry,
    String? expectedSenderId,
  }) async {
    final me = _currentUser;
    if (me == null || (expectedSenderId != null && me.id != expectedSenderId)) {
      throw StateError('The sender is no longer signed in.');
    }
    final envelopeError = validateEnvelope(content);
    if (envelopeError != null) {
      throw StateError(envelopeError);
    }
    final validationError = validateContent(validationContent ?? content);
    if (validationError != null) {
      throw StateError(validationError);
    }
    final now = DateTime.now().toUtc();

    final insert = {
      if (messageId != null) 'id': messageId,
      'conversation_id': conversationId,
      'sender_id': me.id,
      'content': content,
      'content_format': contentFormat,
      'created_at': now.toIso8601String(),
      if (replyToId != null) 'reply_to_id': replyToId,
      if (expiry != null && expiry > Duration.zero)
        'expires_at': now.add(expiry).toIso8601String(),
    };

    final res = await _client.from('messages').insert(insert).select().single();

    // Conversation activity is maintained by the database trigger. Avoid a
    // second client write so request state and conversation settings have one
    // authoritative write path.
    return Message.fromJson(res);
  }

  /// Fetch the preview of a replied-to message.
  static Future<Message?> getReplyPreview(String messageId) async {
    final res = await _client
        .from('messages')
        .select(
            'id,content,content_format,sender_id,conversation_id,created_at,forward_from_id')
        .eq('id', messageId)
        .maybeSingle();
    if (res == null) return null;
    return Message.fromJson(res);
  }
}
