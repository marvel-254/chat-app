import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/services/presence.dart';

void main() {
  test('Conversation reads the latest-message fields from its RPC row', () {
    final conversation = Conversation.fromJson({
      'id': 'conversation-1',
      'created_at': '2026-10-30T10:00:00.000Z',
      'updated_at': '2026-10-30T10:05:00.000Z',
      'peer_id': 'user-maya',
      'peer_username': 'maya',
      'peer_display_name': 'Maya',
      'peer_avatar_url': 'https://example/maya.png',
      'last_message': 'See you soon',
      'last_message_at': '2026-10-30T10:05:00.000Z',
      'unread_count': 1,
    });

    expect(conversation.lastMessage, 'See you soon');
    expect(
        conversation.lastMessageAt, DateTime.parse('2026-10-30T10:05:00.000Z'));
    expect(conversation.peerId, 'user-maya');
    expect(conversation.toPeerProfile()?.avatarUrl, 'https://example/maya.png');
    expect(conversation.toPeerProfile()?.label, 'Maya');
  });

  test('Profile parses autoLockTimer correctly', () {
    final profile = Profile.fromJson({
      'id': 'user-1',
      'username': 'testuser',
      'display_name': 'Test User',
      'avatar_url': null,
      'chat_background': 'default',
      'chat_background_image_path': null,
      'created_at': '2026-10-30T10:00:00.000Z',
      'updated_at': '2026-10-30T10:00:00.000Z',
      'about': 'Test bio',
      'photo_visibility': 'everyone',
      'status_visibility': 'everyone',
      'about_visibility': 'everyone',
      'last_seen_at': '2026-10-30T10:00:00.000Z',
      'read_receipts_enabled': true,
      'default_message_expiry': '1 day',
      'auto_lock_timer': '00:05:00', // format: HH:MM:SS
    });

    expect(profile.autoLockTimer, const Duration(minutes: 5));
  });

  test('Profile parses profile theme fields safely', () {
    final profile = Profile.fromJson({
      'id': 'user-theme',
      'username': 'themeuser',
      'created_at': '2026-10-30T10:00:00.000Z',
      'updated_at': '2026-10-30T10:00:00.000Z',
      'profile_color': '#123ABC',
      'cover_image_path': 'user-theme/cover.png',
      'profile_music_path': 'user-theme/profile-music.mp3',
      'profile_music_name': 'Night Drive',
      'profile_status': 'Heads down, building.',
    });

    expect(profile.theme.colorHex, '#123ABC');
    expect(profile.theme.coverImagePath, 'user-theme/cover.png');
    expect(profile.theme.musicName, 'Night Drive');
    expect(profile.theme.musicPath, 'user-theme/profile-music.mp3');
    expect(profile.theme.statusMessage, 'Heads down, building.');
  });

  test('Profile parses avatar_config from the visible_profiles view', () {
    final profile = Profile.fromJson({
      'id': 'user-avatar',
      'username': 'avataruser',
      'created_at': '2026-11-18T10:00:00.000Z',
      'updated_at': '2026-11-18T10:00:00.000Z',
      'avatar_config': {
        'enabled': true,
        'preset': 'robot',
        'body_hex': '#D4FF00',
        'expression': 'happy',
        'accessory': 'shades',
        'aura_hex': '#22C55E',
        'reaction': 'heart',
        'animations_enabled': true,
      },
    });

    expect(profile.avatarConfig, isNotNull);
    expect(profile.avatarConfig!.enabled, isTrue);
    expect(profile.avatarConfig!.preset, 'robot');
    expect(profile.avatarConfig!.expression, 'happy');
  });

  test('Profile leaves avatarConfig null when hidden or absent', () {
    final profile = Profile.fromJson({
      'id': 'user-no-avatar',
      'username': 'plainuser',
      'created_at': '2026-11-18T10:00:00.000Z',
      'updated_at': '2026-11-18T10:00:00.000Z',
      'avatar_config': null,
    });
    expect(profile.avatarConfig, isNull);
  });

  test('formatPresenceLabel treats a fresh ping as online', () {
    final now = DateTime.utc(2026, 11, 13, 12, 0);
    expect(
      formatPresenceLabel(now.subtract(const Duration(seconds: 20)), now: now),
      'online',
    );
    // onlineFor is 60s, so anything under a minute still reads as online.
    expect(
      formatPresenceLabel(now.subtract(const Duration(seconds: 50)), now: now),
      'online',
    );
    expect(
      formatPresenceLabel(now.subtract(const Duration(seconds: 61)), now: now),
      'last seen 1m ago',
    );
    expect(
      formatPresenceLabel(now.subtract(const Duration(minutes: 8)), now: now),
      'last seen 8m ago',
    );
  });

  test('Poll parses from JSON with options and vote counts', () {
    final poll = Poll.fromJson({
      'id': 'poll-1',
      'message_id': 'msg-1',
      'conversation_id': 'conv-1',
      'creator_id': 'user-1',
      'question': 'Favorite color?',
      'allows_multiple': false,
      'expires_at': '2026-12-25T12:00:00.000Z',
      'created_at': '2026-12-20T10:00:00.000Z',
      'options': [
        {
          'id': 'opt-1',
          'text': 'Red',
          'position': 1,
          'vote_count': 3,
          'voted_by_me': true
        },
        {
          'id': 'opt-2',
          'text': 'Blue',
          'position': 2,
          'vote_count': 2,
          'voted_by_me': false
        },
      ],
      'total_votes': 5,
    });

    expect(poll.id, 'poll-1');
    expect(poll.messageId, 'msg-1');
    expect(poll.question, 'Favorite color?');
    expect(poll.allowsMultiple, false);
    expect(poll.expiresAt, DateTime.parse('2026-12-25T12:00:00.000Z'));
    expect(poll.createdAt, DateTime.parse('2026-12-20T10:00:00.000Z'));
    expect(poll.options.length, 2);
    expect(poll.options[0].text, 'Red');
    expect(poll.options[0].voteCount, 3);
    expect(poll.options[0].votedByMe, true);
    expect(poll.options[1].text, 'Blue');
    expect(poll.options[1].voteCount, 2);
    expect(poll.options[1].votedByMe, false);
    expect(poll.totalVotes, 5);
  });

  test('PollOption parses from JSON with defaults', () {
    final opt =
        PollOption.fromJson({'id': 'opt-1', 'text': 'Yes', 'position': 1});
    expect(opt.id, 'opt-1');
    expect(opt.text, 'Yes');
    expect(opt.position, 1);
    expect(opt.voteCount, 0);
    expect(opt.votedByMe, false);
  });

  test('Poll hasExpired returns true for past expiration', () {
    final poll = Poll.fromJson({
      'id': 'poll-1',
      'message_id': 'msg-1',
      'conversation_id': 'conv-1',
      'creator_id': 'user-1',
      'question': 'Test?',
      'allows_multiple': false,
      'expires_at': '2020-01-01T00:00:00.000Z',
      'created_at': '2019-01-01T00:00:00.000Z',
      'options': [],
      'total_votes': 0,
    });
    expect(poll.hasExpired, true);
  });

  test('Poll hasExpired returns false for future expiration', () {
    final poll = Poll.fromJson({
      'id': 'poll-1',
      'message_id': 'msg-1',
      'conversation_id': 'conv-1',
      'creator_id': 'user-1',
      'question': 'Test?',
      'allows_multiple': false,
      'expires_at': '2099-01-01T00:00:00.000Z',
      'created_at': '2026-01-01T00:00:00.000Z',
      'options': [],
      'total_votes': 0,
    });
    expect(poll.hasExpired, false);
  });
}
