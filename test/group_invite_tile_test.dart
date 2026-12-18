import 'package:bro_chat/models/group.dart';
import 'package:bro_chat/widgets/group_invite_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ChatGroup parses role, count and timestamps', () {
    final group = ChatGroup.fromJson({
      'id': 'g1',
      'name': 'Crew',
      'description': 'Close friends',
      'avatar_path': 'groups/g1/a.png',
      'owner_id': 'u1',
      'created_at': '2026-12-01T10:00:00Z',
      'updated_at': '2026-12-02T10:00:00Z',
      'member_count': 4,
      'my_role': 'admin',
      'conversation_id': 'c1',
    });
    expect(group.isAdmin, isTrue);
    expect(group.isOwner, isFalse);
    expect(group.memberCount, 4);
    expect(group.conversationId, 'c1');
    expect(group.createdAt, DateTime.utc(2026, 12, 1, 10));
  });

  test('ChatGroup member and invite parse fallbacks', () {
    final member = ChatGroupMember.fromJson({
      'user_id': 'u2',
      'role': 'owner',
      'joined_at': '2026-12-01T10:00:00Z',
    });
    expect(member.displayName, 'Member');
    expect(member.isOwner, isTrue);
    final invite = GroupInvite.fromJson({
      'invite_id': 'i1',
      'group_id': 'g1',
      'group_name': 'Crew',
      'inviter_name': null,
    });
    expect(invite.inviterName, 'Someone');
  });

  testWidgets('GroupInviteTile joins and declines', (tester) async {
    var accepted = 0;
    var declined = 0;
    final invite = GroupInvite(
      id: 'i1',
      groupId: 'g1',
      groupName: 'Crew',
      inviterName: 'Alice',
      createdAt: DateTime.utc(2026),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GroupInviteTile(
          invite: invite,
          onAccept: () => accepted++,
          onDecline: () => declined++,
        ),
      ),
    ));
    expect(find.text('Crew'), findsOneWidget);
    expect(find.text('From Alice'), findsOneWidget);
    await tester.tap(find.text('Join'));
    await tester.tap(find.text('Decline'));
    expect(accepted, 1);
    expect(declined, 1);
  });
}
