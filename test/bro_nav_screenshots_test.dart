// Screenshot harness for the immersive navigation redesign.
//
// Renders the redesigned compact (Android) shell into PNG files under
// docs/navigation-redesign/screenshots/ so the visual result is verifiable
// without a device. Run with:
//   flutter test test/bro_nav_screenshots_test.dart
//
// Files are written, not compared: this is a visual deliverable, not a
// golden gate.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bro_chat/navigation/app_destinations.dart';
import 'package:bro_chat/screens/navigation/nav_sidebar.dart';
import 'package:bro_chat/services/nav_badges.dart';
import 'package:bro_chat/theme/app_colors.dart' as app_colors;
import 'package:bro_chat/widgets/responsive_app_shell.dart';

final _boundaryKey = GlobalKey();

Future<void> _savePng(WidgetTester tester, String filename) async {
  // Let indicator/badge animations settle before capture.
  await tester.pump(const Duration(milliseconds: 600));
  // Image encoding and file I/O are real async work: they must run inside
  // runAsync or the fake-async test zone starves them (10-minute stall).
  await tester.runAsync(() async {
    final boundary = _boundaryKey.currentContext!.findRenderObject()
        as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('docs/navigation-redesign/screenshots/$filename');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes!
        .buffer
        .asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
    // ignore: avoid_print
    print('screenshot: ${file.absolute.path}');
  });
}

Widget _themeWrap({required Widget child, bool light = false}) {
  final lightScheme = ColorScheme.light(
    primary: app_colors.P.lightPrimary,
    onPrimary: app_colors.P.lightOnVolt,
    surface: app_colors.P.lightSurface,
    onSurface: app_colors.P.lightText,
    onSurfaceVariant: app_colors.P.lightMuted,
    surfaceContainerHighest: app_colors.P.lightSurfaceHigh,
  );
  final darkScheme = ColorScheme.dark(
    primary: app_colors.volt,
    onPrimary: app_colors.darkOnVolt,
    surface: app_colors.surface,
    onSurface: app_colors.text,
    onSurfaceVariant: app_colors.muted,
    surfaceContainerHighest: app_colors.surfaceHigh,
  );
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    themeMode: light ? ThemeMode.light : ThemeMode.dark,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: 'Space Grotesk',
      scaffoldBackgroundColor: app_colors.P.lightBg,
      colorScheme: lightScheme,
    ),
    darkTheme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'Space Grotesk',
      scaffoldBackgroundColor: app_colors.bg,
      colorScheme: darkScheme,
    ),
    home: child,
  );
}

class _FakeChatsBody extends StatelessWidget {
  const _FakeChatsBody();
  @override
  Widget build(BuildContext context) {
    final rows = [
      ('Zuri A.', 'Hey! Are we still on for tomorrow?', '2', true),
      ('Otieno K.', 'Photo from the trip looks great', '09:41', false),
      ('Wanjiru M.', 'Thanks for the notes!', 'Yesterday', false),
      ('Njeri C.', 'Let me know when you land', 'Yesterday', false),
      ('Kip M.', 'The game was a blast', 'Monday', false),
    ];
    return ListView.builder(
      padding: const EdgeInsets.only(top: 8),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final (name, preview, time, unread) = rows[i];
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: Theme.of(context)
                .colorScheme
                .primary
                .withValues(alpha: .15),
            child: Text(
              name[0],
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          title: Text(name,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: unread
                    ? Theme.of(context).colorScheme.onSurface
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              )),
          trailing: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(time,
                  style: const TextStyle(fontSize: 11)),
              if (unread) ...[
                const SizedBox(height: 4),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text('2',
                      style:
                          TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

Widget _androidShell({
  required int index,
  required List<int> badges,
  bool light = false,
}) {
  NavBadges.instance.debugSet(NavBadgeData(
    unreadChats: badges.isNotEmpty ? badges[0] : 0,
    pendingGroupInvites: badges.length > 1 ? badges[1] : 0,
    missedCalls: badges.length > 2 ? badges[2] : 0,
    unreadNotifications: badges.length > 3 ? badges[3] : 0,
  ));
  return _themeWrap(
    light: light,
    child: ResponsiveAppShell(
      title: AppNav.destination(index).label,
      subtitle: index == AppNav.calls ? 'Your recent calls' : 'Your conversations and new contacts',
      navIndex: index,
      body: const _FakeChatsBody(),
    ),
  );
}

void main() {
  setUp(() {
    NavBadges.instance.debugSet(NavBadgeData.zero);
  });

  testWidgets('screenshot: dock dark, chats selected', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(RepaintBoundary(
      key: _boundaryKey,
      child: _androidShell(
          index: AppNav.chats, badges: [3, 0, 0, 0]),
    ));
    await _savePng(tester, '01_dock_dark_chats.png');
  });

  testWidgets('screenshot: dock dark, calls selected, multi badges',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(RepaintBoundary(
      key: _boundaryKey,
      child: _androidShell(
          index: AppNav.calls, badges: [3, 2, 1, 4]),
    ));
    await _savePng(tester, '02_dock_dark_calls_badges.png');
  });

  testWidgets('screenshot: dock light theme', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(RepaintBoundary(
      key: _boundaryKey,
      child: _androidShell(
          index: AppNav.chats, badges: [3, 0, 0, 0], light: true),
    ));
    await _savePng(tester, '03_dock_light_chats.png');
  });

  testWidgets('screenshot: small screen 320x568', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(RepaintBoundary(
      key: _boundaryKey,
      child: _androidShell(
          index: AppNav.chats, badges: [12, 0, 0, 0]),
    ));
    await _savePng(tester, '04_dock_small_screen.png');
  });

  testWidgets('screenshot: desktop sidebar with new icon language',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final shell = _themeWrap(
      child: Scaffold(
        backgroundColor: app_colors.bg,
        body: Row(
          children: [
            const NavSidebar(),
            const Expanded(child: SizedBox.shrink()),
          ],
        ),
      ),
    );
    await tester.pumpWidget(RepaintBoundary(
      key: _boundaryKey,
      child: shell,
    ));
    await _savePng(tester, '05_desktop_sidebar.png');
  });
}
