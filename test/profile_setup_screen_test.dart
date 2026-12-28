import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/models/avatar_config.dart';
import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/screens/auth/profile_setup_screen.dart';
import 'package:bro_chat/services/profile_setup.dart';

Profile _profile({String? avatarUrl}) => Profile(
      id: 'user-1',
      username: 'brian',
      displayName: 'Brian',
      avatarUrl: avatarUrl,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      photoVisibility: 'everyone',
      statusVisibility: 'everyone',
      aboutVisibility: 'everyone',
      readReceiptsEnabled: true,
    );

void main() {
  setUp(() => resetProfileSetupStatusForTests());

  testWidgets('requires an avatar choice and saves a digital avatar',
      (tester) async {
    AvatarConfig? savedConfig;
    String? savedUsername;
    var setupCompleted = false;
    var completed = false;

    await tester.pumpWidget(MaterialApp(
      home: ProfileSetupScreen(
        userId: 'user-1',
        loadProfile: (_) async => _profile(),
        loadDigitalAvatar: (_) async =>
            const AvatarConfig(animationsEnabled: false),
        saveDigitalAvatar: (config) async {
          savedConfig = config;
        },
        updateProfile: ({
          required String username,
          required String displayName,
        }) async {
          savedUsername = username;
        },
        completeSetup: () async {
          setupCompleted = true;
        },
        onCompleted: () => completed = true,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Set up your profile'), findsOneWidget);
    final finish = find.widgetWithText(FilledButton, 'Finish setup');
    expect(tester.widget<FilledButton>(finish).onPressed, isNull);

    await tester.tap(find.text('Digital avatar'));
    await tester.pump();
    expect(tester.widget<FilledButton>(finish).onPressed, isNotNull);

    await tester.ensureVisible(finish);
    await tester.pump();
    await tester.tap(finish);
    await tester.pumpAndSettle();

    expect(savedConfig?.enabled, isTrue);
    expect(savedUsername, 'brian');
    expect(setupCompleted, isTrue);
    expect(completed, isTrue);
  });

  testWidgets('keeps an uploaded photo active over an old digital avatar',
      (tester) async {
    AvatarConfig? savedConfig;
    var completed = false;

    await tester.pumpWidget(MaterialApp(
      home: ProfileSetupScreen(
        userId: 'user-1',
        loadProfile: (_) async =>
            _profile(avatarUrl: 'https://example.com/photo.jpg'),
        loadDigitalAvatar: (_) async =>
            const AvatarConfig(enabled: true, animationsEnabled: false),
        saveDigitalAvatar: (config) async {
          savedConfig = config;
        },
        updateProfile: ({
          required String username,
          required String displayName,
        }) async {},
        completeSetup: () async {},
        onCompleted: () => completed = true,
      ),
    ));
    // Avoid waiting on the remote image in this widget test; all injected
    // profile and save callbacks complete immediately.
    await tester.pump();
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('Upload a photo'));
    await tester.pump();
    final finish = find.widgetWithText(FilledButton, 'Finish setup');
    expect(tester.widget<FilledButton>(finish).onPressed, isNotNull);
    await tester.ensureVisible(finish);
    await tester.pump();
    await tester.tap(finish);
    await tester.pump();
    await tester.pump();

    expect(savedConfig?.enabled, isFalse);
    expect(completed, isTrue);
  });

  testWidgets('does not allow an invalid username to finish setup',
      (tester) async {
    var saveCalled = false;

    await tester.pumpWidget(MaterialApp(
      home: ProfileSetupScreen(
        userId: 'user-1',
        loadProfile: (_) async => _profile(),
        loadDigitalAvatar: (_) async =>
            const AvatarConfig(animationsEnabled: false),
        saveDigitalAvatar: (_) async {
          saveCalled = true;
        },
        updateProfile: ({
          required String username,
          required String displayName,
        }) async {
          saveCalled = true;
        },
        onCompleted: () {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, 'x');
    await tester.tap(find.text('Digital avatar'));
    await tester.pump();

    final finish = find.widgetWithText(FilledButton, 'Finish setup');
    expect(tester.widget<FilledButton>(finish).onPressed, isNull);
    expect(saveCalled, isFalse);
  });
}
