import 'package:bro_chat/posts/screens/desktop_posts_screen.dart';
import 'package:bro_chat/posts/screens/posts_feed_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// `/posts` switches between the desktop rail+feed+discovery layout and the
/// compact feed by viewport width. We assert the switch and that neither path
/// throws on the scaffolds used in the app.
///
/// The screens read `Supa.currentUser` / fetch feed data, so Supabase must be
/// initialized before pumping. A dummy URL is enough: the layout assertions
/// don't depend on network results (the feed shows its skeleton/error state).
Future<void> setUpDummySupabase() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await Supabase.initialize(
    url: 'https://example.supabase.co',
    publishableKey: 'dummy-anon-key-for-tests',
  );
}
Future<void> pumpShell(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() => tester.view.reset());
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: PostsShell())),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(setUpDummySupabase);

  testWidgets('compact viewport renders the compact feed (no rail)', (tester) async {
    await pumpShell(tester, const Size(390, 844));
    expect(find.byType(PostsFeedScreen), findsOneWidget);
    expect(find.byType(DesktopPostsScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide viewport renders the desktop layout (feed embedded)',
      (tester) async {
    await pumpShell(tester, const Size(1440, 900));
    expect(find.byType(DesktopPostsScreen), findsOneWidget);
    // The desktop layout reuses the feed as its center column.
    expect(find.byType(PostsFeedScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tablet breakpoint (1023) stays compact', (tester) async {
    await pumpShell(tester, const Size(1023, 800));
    expect(find.byType(PostsFeedScreen), findsOneWidget);
    expect(find.byType(DesktopPostsScreen), findsNothing);
  });

  testWidgets('exactly 1024 flips to desktop', (tester) async {
    await pumpShell(tester, const Size(1024, 800));
    expect(find.byType(DesktopPostsScreen), findsOneWidget);
    expect(find.byType(PostsFeedScreen), findsOneWidget); // embedded feed
  });
}
