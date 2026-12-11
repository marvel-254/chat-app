/// Quick reply templates for declining calls.
enum QuickDeclineReply {
  busy('Can\'t talk right now'),
  callLater('I\'ll call you back'),
  inMeeting('In a meeting'),
  driving('Driving, can\'t answer'),
  sleeping('Sleeping');

  const QuickDeclineReply(this.template);
  final String template;
}

/// Reaction emojis available during calls.
enum CallReaction {
  thumbsUp('👍'),
  heart('❤️'),
  laugh('😂'),
  clap('👏'),
  fire('🔥'),
  crying('😭');

  const CallReaction(this.emoji);
  final String emoji;
}

/// In-call chat message.
class CallChatMessage {
  const CallChatMessage({
    required this.senderId,
    required this.content,
    required this.timestamp,
  });

  final String senderId;
  final String content;
  final DateTime timestamp;

  Map<String, dynamic> toJson() => {
        'sender_id': senderId,
        'content': content,
        'timestamp': timestamp.toUtc().toIso8601String(),
      };

  factory CallChatMessage.fromJson(Map<String, dynamic> json) => CallChatMessage(
        senderId: json['sender_id'] as String,
        content: json['content'] as String,
        timestamp: DateTime.parse(json['timestamp'] as String),
      );
}