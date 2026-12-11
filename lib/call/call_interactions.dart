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
