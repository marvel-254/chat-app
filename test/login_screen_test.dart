import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:bro_chat/screens/auth/login_screen.dart';

Finder _fieldWithHint(String hint) => find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.hintText == hint,
    );

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
}

Future<void> _tapCta(WidgetTester tester) =>
    _tapVisible(tester, find.byKey(const Key('auth-cta')));

Widget _app({
  bool disableAnimations = false,
  Future<void> Function(String email, String password)? onSignIn,
  Future<bool> Function(String password)? onLeakedCheck,
}) =>
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      home: LoginScreen(
        onSignIn: onSignIn,
        onLeakedCheck: onLeakedCheck,
      ),
    );

Widget _routerApp({
  required Future<bool> Function(String, String, String) onSignUp,
}) =>
    MaterialApp.router(
      routerConfig: GoRouter(
        initialLocation: '/login',
        routes: [
          GoRoute(
            path: '/login',
            builder: (_, __) => LoginScreen(
              onSignUp: onSignUp,
              onLeakedCheck: (_) async => false,
            ),
          ),
          GoRoute(
            path: '/conversations',
            builder: (_, __) => const Scaffold(
              body: Center(child: Text('conversations-destination')),
            ),
          ),
          GoRoute(
            path: '/confirm',
            builder: (_, state) =>
                Scaffold(body: Center(child: Text('confirm:${state.extra}'))),
          ),
        ],
      ),
    );

void main() {
  testWidgets('renders the sign-in form by default', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    expect(find.text('Good to see you, Bro.'), findsOneWidget);
    expect(find.text('EMAIL'), findsOneWidget);
    expect(find.text('PASSWORD'), findsOneWidget);
    expect(find.text('WHAT THEY CALL YOU'), findsNothing);
    expect(find.byKey(const Key('auth-cta')), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
  });

  testWidgets('create-account toggle reveals the username field',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    await tester.tap(find.text('Create Account'));
    await tester.pump();

    expect(find.text('WHAT THEY CALL YOU'), findsOneWidget);
    // Toggle + CTA both read "Create Account" now.
    expect(find.text('Create Account'), findsNWidgets(2));
    expect(find.text('Forgot password?'), findsNothing);
  });

  testWidgets('invalid email shows an inline error under the field',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    await tester.enterText(_fieldWithHint('you@bro.network'), 'not-an-email');
    await _tapCta(tester);
    await tester.pump();

    expect(
      find.text("That email doesn't look quite right."),
      findsOneWidget,
    );
  });

  testWidgets('forgot password requires a valid email first', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    await tester.enterText(_fieldWithHint('you@bro.network'), 'nope');
    await _tapVisible(tester, find.text('Forgot password?'));
    await tester.pump();

    expect(
      find.text("That email doesn't look quite right."),
      findsOneWidget,
    );
  });

  testWidgets('short password shows an inline error', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    await tester.enterText(
        _fieldWithHint('you@bro.network'), 'bro@example.com');
    await tester.enterText(_fieldWithHint('••••••••'), '123');
    await _tapCta(tester);
    await tester.pump();

    expect(
      find.text('Use at least 6 characters for your password.'),
      findsOneWidget,
    );
  });

  testWidgets('reduce-motion build disables the hero loop', (tester) async {
    await tester.pumpWidget(_app(disableAnimations: true));
    await tester.pumpAndSettle();

    expect(find.text('Good to see you, Bro.'), findsOneWidget);
    expect(find.byKey(const Key('auth-cta')), findsOneWidget);
  });

  testWidgets('sign-up mode shows live password strength meter',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    await tester.tap(find.text('Create Account'));
    await tester.pump();

    await tester.enterText(_fieldWithHint('••••••••'), 'abc');
    await tester.pump();
    expect(find.text('Weak'), findsOneWidget);

    await tester.enterText(_fieldWithHint('••••••••'), 'brochat1');
    await tester.pump();
    expect(find.text('Weak'), findsOneWidget);

    await tester.enterText(_fieldWithHint('••••••••'), 'BroChat1');
    await tester.pump();
    expect(find.text('Fair'), findsOneWidget);

    await tester.enterText(_fieldWithHint('••••••••'), 'BroChat!2026');
    await tester.pump();
    expect(find.text('Strong'), findsOneWidget);
  });

  testWidgets('sign-in enforces cooldown after 3 consecutive failures',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(_app(
      onSignIn: (_, __) async {
        attempts += 1;
        throw StateError('Invalid credentials');
      },
    ));
    await tester.pump();

    await tester.enterText(
        _fieldWithHint('you@bro.network'), 'bro@example.com');
    await tester.enterText(_fieldWithHint('••••••••'), 'wrongpass1');

    for (var i = 0; i < 3; i++) {
      await _tapCta(tester);
      await tester.pump();
    }

    expect(attempts, 3);
    expect(find.text('Too many attempts. Try again in 5s.'), findsOneWidget);
    expect(find.text('Wait 5s'), findsOneWidget);

    // Advance past the 5-second cooldown so no pending timer remains.
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Sign In'), findsWidgets);
  });

  testWidgets('offers email/password and X, Google, GitHub auth options',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    expect(find.text('Continue with X'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with GitHub'), findsOneWidget);
    expect(find.text('or continue with'), findsOneWidget);
    expect(find.text('By stepping in, you rep the Bro Code.'), findsOneWidget);
    expect(_fieldWithHint('you@bro.network'), findsOneWidget);
    expect(_fieldWithHint('••••••••'), findsOneWidget);
    expect(find.byKey(const Key('auth-cta')), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('auth-cta'))).dy,
      lessThan(tester.getTopLeft(find.text('Continue with Google')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Continue with X')).dy,
      lessThan(tester
          .getTopLeft(find.text('By stepping in, you rep the Bro Code.'))
          .dy),
    );
  });

  testWidgets('mode stays stable while a sign-in request is in flight',
      (tester) async {
    final pending = Completer<void>();
    await tester.pumpWidget(_app(
      onSignIn: (_, __) => pending.future,
    ));
    await tester.pump();

    await tester.enterText(
        _fieldWithHint('you@bro.network'), 'bro@example.com');
    await tester.enterText(_fieldWithHint('••••••••'), 'password1');
    await _tapCta(tester);
    await tester.pump();

    await _tapVisible(tester, find.text('Create Account'));
    await tester.pump();
    expect(find.text('WHAT THEY CALL YOU'), findsNothing);
    expect(find.text('Good to see you, Bro.'), findsOneWidget);

    pending.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('email sign-up continues when a session is created',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? capturedEmail;
    String? capturedUsername;
    await tester.pumpWidget(_routerApp(
      onSignUp: (email, password, username) async {
        capturedEmail = email;
        capturedUsername = username;
        return true;
      },
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    await tester.enterText(_fieldWithHint('alex_vance'), 'bro_tester');
    await tester.enterText(
        _fieldWithHint('you@bro.network'), 'tester@example.com');
    await tester.enterText(_fieldWithHint('••••••••'), 'BroTest123');
    await _tapCta(tester);
    await tester.pumpAndSettle();

    expect(capturedEmail, 'tester@example.com');
    expect(capturedUsername, 'bro_tester');
    expect(find.text('conversations-destination'), findsOneWidget);
  });

  testWidgets('email sign-up routes to confirmation when email is unverified',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_routerApp(
      onSignUp: (_, __, ___) async => false,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    await tester.enterText(_fieldWithHint('alex_vance'), 'bro_tester');
    await tester.enterText(
        _fieldWithHint('you@bro.network'), 'tester@example.com');
    await tester.enterText(_fieldWithHint('••••••••'), 'BroTest123');
    await _tapCta(tester);
    await tester.pumpAndSettle();

    expect(
      find.text('confirm:tester@example.com'),
      findsOneWidget,
    );
  });
}
