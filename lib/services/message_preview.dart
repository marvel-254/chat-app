import 'dart:convert';

import 'legacy_message_codec.dart';

/// Human-readable text for message surfaces such as replies, search results,
/// and pinned messages. Structured payloads must never leak into these previews.
String messagePreviewText(
  String content, {
  String format = '',
  bool forwarded = false,
}) {
  if (format == LegacyMessageCodec.signal) {
    return '[Encrypted message from before encryption was disabled]';
  }
  if (format == LegacyMessageCodec.poll) {
    // A forwarded snapshot belongs to another message/conversation. Keep its
    // question and options out of previews in the destination conversation.
    if (forwarded) return 'Poll';
    // Older cached rows may already have been through displayContent.
    if (content == '📊 Poll') return 'Poll';
    final poll = _decodeObject(content);
    final question = poll?['question'];
    return question is String && question.trim().isNotEmpty
        ? 'Poll: ${_singleLine(question)}'
        : 'Poll unavailable';
  }
  if (content.startsWith('voice:')) {
    final voice = _decodeObject(content.substring('voice:'.length));
    final path = voice?['path'];
    return path is String && path.isNotEmpty
        ? 'Voice note'
        : 'Voice note unavailable';
  }
  for (final prefix in const ['attachment:', 'offline_attachment:']) {
    if (!content.startsWith(prefix)) continue;
    final attachment = _decodeObject(content.substring(prefix.length));
    if (attachment == null) return 'Attachment unavailable';
    final kind = attachment['kind'];
    if (kind == 'image') return 'Photo';
    if (kind == 'video') return 'Video';
    if (kind == 'audio') return 'Audio';
    final name = attachment['name'];
    return name is String && name.trim().isNotEmpty
        ? 'File: ${_singleLine(name)}'
        : 'Attachment';
  }
  if (format == LegacyMessageCodec.gameChallenge ||
      format == LegacyMessageCodec.watchParty) {
    return 'Shared app unavailable';
  }
  if (format.isNotEmpty &&
      format != LegacyMessageCodec.plaintext &&
      format != LegacyMessageCodec.unversioned) {
    return 'Unsupported message format';
  }
  final text = _singleLine(content);
  return text.isEmpty ? '[Empty message]' : text;
}

Map<String, dynamic>? _decodeObject(String value) {
  try {
    final decoded = jsonDecode(value);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return null;
}

String _singleLine(String value) => value.replaceAll(RegExp(r'\s+'), ' ').trim();
