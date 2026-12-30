import 'package:bro_chat/models/avatar_config.dart';
import 'package:bro_chat/models/group.dart';
import 'package:bro_chat/models/post.dart';
import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/screens/chat/widgets/avatar.dart';
import 'package:bro_chat/widgets/cached_image.dart';
import 'package:bro_chat/widgets/digital_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _digital = AvatarConfig(
  enabled: true,
  preset: 'cat',
  animationsEnabled: false,
);

Map<String, dynamic> _configJson() => _digital.toJson();

void main() {
  test('conversation config survives JSON and peer-profile conversion', () {
    final conversation = Conversation.fromJson({
      'id': 'c1',
      'created_at': '2026-01-01T00:00:00.000Z',
      'updated_at': '2026-01-01T00:00:00.000Z',
      'peer_id': 'u2',
      'peer_username': 'bob',
      'peer_avatar_url': 'https://example.invalid/bob.png',
      'peer_avatar_config': _configJson(),
    });

    expect(conversation.peerAvatarConfig, _digital);
    expect(conversation.toPeerProfile()?.avatarConfig, _digital);
    expect(
      Conversation.fromJson(conversation.toJson()).peerAvatarConfig,
      _digital,
    );
  });

  test('status and post models retain optional digital configs', () {
    final status = StatusPost.fromJson({
      'id': 's1',
      'user_id': 'u2',
      'created_at': '2026-01-01T00:00:00.000Z',
      'expires_at': '2026-01-02T00:00:00.000Z',
      'profiles': {
        'username': 'bob',
        'avatar_url': 'https://example.invalid/bob.png',
        'avatar_config': _configJson(),
      },
    });
    final post = BroPost.fromJson({
      'id': 'p1',
      'user_id': 'u2',
      'author_username': 'bob',
      'author_avatar_url': 'https://example.invalid/bob.png',
      'author_avatar_config': _configJson(),
      'created_at': '2026-01-01T00:00:00.000Z',
      'updated_at': '2026-01-01T00:00:00.000Z',
    });
    final comment = PostComment.fromJson({
      'id': 'c1',
      'post_id': 'p1',
      'user_id': 'u2',
      'content': 'Hello',
      'created_at': '2026-01-01T00:00:00.000Z',
      'author_avatar_config': _configJson(),
    });
    final reaction = PostReactionEntry.fromJson({
      'post_id': 'p1',
      'user_id': 'u2',
      'emoji': '🔥',
      'created_at': '2026-01-01T00:00:00.000Z',
      'avatar_config': _configJson(),
    });

    expect(status.userAvatarConfig, _digital);
    expect(post.author.avatarConfig, _digital);
    expect(comment.avatarConfig, _digital);
    expect(reaction.avatarConfig, _digital);
  });

  test('group member retains its optional digital config', () {
    final member = ChatGroupMember.fromJson({
      'user_id': 'u2',
      'display_name': 'Bob',
      'username': 'bob',
      'avatar_url': 'https://example.invalid/bob.png',
      'avatar_config': _configJson(),
      'joined_at': '2026-01-01T00:00:00.000Z',
      'role': 'member',
    });

    expect(member.avatarConfig, _digital);
  });

  testWidgets('enabled digital avatar keeps precedence over a photo',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Avatar(
            name: 'Bob',
            url: 'https://example.invalid/bob.png',
            digitalConfig: _digital,
            size: 40,
          ),
        ),
      ),
    );

    expect(find.byType(DigitalAvatar), findsOneWidget);
    expect(
      find.byWidgetPredicate((widget) => widget is CachedImage),
      findsNothing,
    );
  });

  testWidgets('disabled digital config leaves the photo active',
      (tester) async {
    const url = 'https://example.invalid/bob.png';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Avatar(
            name: 'Bob',
            url: url,
            digitalConfig: _digital.copyWith(enabled: false),
            size: 40,
          ),
        ),
      ),
    );

    expect(
      find.byWidgetPredicate(
        (widget) => widget is CachedImage && widget.url == url,
      ),
      findsOneWidget,
    );
  });
}
