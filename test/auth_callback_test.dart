import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bro_chat/screens/auth/auth_callback_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('AuthCallbackScreen', () {
    testWidgets('shows confirming message by default', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AuthCallbackScreen(
            onProcessCallback: () async => null, // Simulate no session
          ),
          routes: {
            '/login': (context) => const Scaffold(body: Center(child: Text('login'))),
          },
        ),
      );

      expect(find.text('Confirming your email...'), findsOneWidget);
    });

    testWidgets('shows error when callback returns null session', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AuthCallbackScreen(
            onProcessCallback: () async => null, // Simulate no session
          ),
          routes: {
            '/login': (context) => const Scaffold(body: Center(child: Text('login'))),
          },
        ),
      );

      // Pump to run the widget, then pump again to let async complete
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Without a valid session, should show error
      expect(find.text("We couldn't confirm your email. The link may have expired."), findsOneWidget);
    });

    testWidgets('shows back to sign in button on error', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AuthCallbackScreen(
            onProcessCallback: () async => null,
          ),
          routes: {
            '/login': (context) => const Scaffold(body: Center(child: Text('login'))),
          },
        ),
      );

      // Pump to run the async process
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show the button to go back to login
      expect(find.text('Back to Sign In'), findsOneWidget);
    });

    testWidgets('calls onCallbackComplete when session is valid', (tester) async {
      var callbackCalled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: AuthCallbackScreen(
            onProcessCallback: () async => _createTestSession(),
            onCallbackComplete: () {
              callbackCalled = true;
            },
          ),
          routes: {
            '/conversations': (context) => const Scaffold(body: Text('conversations')),
          },
        ),
      );

      // Pump to run the async process
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(callbackCalled, isTrue);
    });

    testWidgets('shows error message on exception', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AuthCallbackScreen(
            onProcessCallback: () async {
              throw StateError('Token expired');
            },
          ),
          routes: {
            '/login': (context) => const Scaffold(body: Center(child: Text('login'))),
          },
        ),
      );

      // Pump to run the widget
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show error message (derived from the StateError)
      expect(find.textContaining('Token expired'), findsOneWidget);
    });
  });
}

/// Helper to create a test session for unit tests
Session _createTestSession() {
  return Session(
    accessToken: 'test-token',
    tokenType: 'bearer',
    expiresIn: 3600,
    user: const User(
      id: 'test-id',
      appMetadata: {},
      userMetadata: null,
      aud: 'authenticated',
      createdAt: '2024-01-01T00:00:00Z',
      email: 'test@example.com',
    ),
  );
}