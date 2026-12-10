import 'package:bro_chat/screens/settings/chats_settings_screen.dart';
import 'package:bro_chat/screens/settings/privacy_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('privacy settings retry after a failed profile load', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var attempts = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: PrivacySettingsScreen(
          loadProfile: () async {
            attempts++;
            if (attempts == 1) throw StateError('temporary failure');
            return null;
          },
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Could not load your privacy settings'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(attempts, 2);
    expect(find.text('Profile visibility'), findsOneWidget);
  });

  testWidgets('chat settings retry after a failed profile load',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var attempts = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: ChatsSettingsScreen(
          loadProfile: () async {
            attempts++;
            if (attempts == 1) throw StateError('temporary failure');
            return null;
          },
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Could not load your chat settings'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(attempts, 2);
    expect(find.text('Message expiry'), findsOneWidget);
  });
}
