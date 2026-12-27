import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bro_chat/chat/widgets.dart';
import 'package:bro_chat/widgets/cached_image.dart';
import 'package:bro_chat/widgets/digital_avatar.dart';

void main() {
  group('bubble avatar visibility', () {
    bool visible({
      bool mine = false,
      bool groupedNext = false,
      String? peerId = 'peer-1',
      String senderId = 'peer-1',
    }) =>
        showMessageBubbleAvatar(
          mine: mine,
          groupedNext: groupedNext,
          peerId: peerId,
          senderId: senderId,
        );

    test('last inbound bubble from the peer shows an avatar', () {
      expect(visible(), isTrue);
    });

    test('grouped, own and unknown-sender bubbles do not', () {
      expect(visible(groupedNext: true), isFalse);
      expect(visible(mine: true), isFalse);
      expect(visible(peerId: null), isFalse);
      expect(visible(senderId: 'someone-else'), isFalse);
    });
  });

  group('MessageBubbleAvatar', () {
    testWidgets('renders a photo when a peer URL is available', (tester) async {
      const url = 'https://example.invalid/peer.png';
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: MessageBubbleAvatar(name: 'A', url: url),
        ),
      ));

      expect(
        find.byWidgetPredicate(
          (widget) => widget is CachedImage && widget.url == url,
        ),
        findsOneWidget,
      );
    });

    testWidgets('uses a digital avatar instead of initials without a URL',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: MessageBubbleAvatar(name: 'A')),
      ));

      expect(find.byType(DigitalAvatar), findsOneWidget);
      expect(find.text('A'), findsNothing);
    });
  });
}
