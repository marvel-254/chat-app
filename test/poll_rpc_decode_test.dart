import 'dart:convert';

import 'package:bro_chat/services/supabase.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final payload = <String, dynamic>{
    'id': 'poll-1',
    'message_id': 'message-1',
    'conversation_id': 'conversation-1',
    'creator_id': 'user-1',
    'question': 'Tea or coffee?',
    'allows_multiple': false,
    'expires_at': null,
    'created_at': '2026-12-18T10:00:00.000Z',
    'total_votes': 2,
    'options': [
      {
        'id': 'option-1',
        'text': 'Tea',
        'position': 0,
        'vote_count': 1,
        'voted_by_me': true,
      },
      {
        'id': 'option-2',
        'text': 'Coffee',
        'position': 1,
        'vote_count': 1,
        'voted_by_me': false,
      },
    ],
  };

  test('parses a JSONB map returned by Supabase RPC', () {
    final poll = Supa.parsePollResults(payload);
    expect(poll.id, 'poll-1');
    expect(poll.question, 'Tea or coffee?');
    expect(poll.conversationId, 'conversation-1');
    expect(poll.totalVotes, 2);
    expect(poll.options.first.votedByMe, isTrue);
  });

  test('keeps compatibility with JSON string RPC results', () {
    final poll = Supa.parsePollResults(jsonEncode(payload));
    expect(poll.id, 'poll-1');
    expect(poll.creatorId, 'user-1');
    expect(poll.options.last.text, 'Coffee');
  });
}
