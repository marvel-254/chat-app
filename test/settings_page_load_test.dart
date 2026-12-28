import 'dart:async';

import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/screens/settings/chats_settings_screen.dart';
import 'package:bro_chat/screens/settings/privacy_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Profile _chatProfile({
  Duration? defaultMessageExpiry,
  String chatBackground = 'default',
  String? chatBackgroundImagePath,
}) =>
    Profile(
      id: 'user-1',
      username: 'testuser',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      photoVisibility: 'everyone',
      statusVisibility: 'everyone',
      aboutVisibility: 'everyone',
      readReceiptsEnabled: true,
      defaultMessageExpiry: defaultMessageExpiry,
      chatBackground: chatBackground,
      chatBackgroundImagePath: chatBackgroundImagePath,
    );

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

  testWidgets('chat settings render a saved non-preset expiry and background',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: ChatsSettingsScreen(
          loadProfile: () async => _chatProfile(
            defaultMessageExpiry: const Duration(days: 1),
            chatBackground: 'ocean',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final dropdown = tester.widget<DropdownButtonFormField<Duration?>>(
      find.byType(DropdownButtonFormField<Duration?>),
    );
    expect(dropdown.initialValue, const Duration(days: 1));
    expect(
      dropdown.items!.map((item) => item.value),
      contains(const Duration(days: 1)),
    );
    expect(find.text('Ocean'), findsOneWidget);
    expect(find.text('Could not load your chat settings'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('chat settings profile timeout offers retry', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final profile = Completer<Profile?>();

    await tester.pumpWidget(
      MaterialApp(
        home: ChatsSettingsScreen(loadProfile: () => profile.future),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 8));

    expect(find.text('Could not load your chat settings'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    profile.complete(null);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom background URL does not block chat settings',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final imageUrl = Completer<String>();

    await tester.pumpWidget(
      MaterialApp(
        home: ChatsSettingsScreen(
          loadProfile: () async => _chatProfile(
            chatBackground: 'custom',
            chatBackgroundImagePath: 'user-1/background.jpg',
          ),
          loadChatBackgroundUrl: (path) {
            expect(path, 'user-1/background.jpg');
            return imageUrl.future;
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Message expiry'), findsOneWidget);
    expect(find.text('Could not load your chat settings'), findsNothing);
    expect(tester.takeException(), isNull);

    imageUrl.completeError(StateError('storage unavailable'));
    await tester.pump();
    expect(find.text('Message expiry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
