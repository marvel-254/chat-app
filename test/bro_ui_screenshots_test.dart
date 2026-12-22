// Screenshot harness for the Groups/Profile design-system surfaces.
//
// Renders the shared group-invite tile, a group list in the app's card
// language, and a profile composition (status ring avatar + stats) into PNGs
// under docs/ui-polish/screenshots/ so the refined visual result is verifiable
// without a device or live backend. Files are written, not compared: this is a
// visual deliverable, not a golden gate.
//
// Run with:
//   flutter test test/bro_ui_screenshots_test.dart

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bro_chat/models/group.dart';
import 'package:bro_chat/theme/app_colors.dart' as app_colors;
import 'package:bro_chat/widgets/group_invite_tile.dart';
import 'package:bro_chat/widgets/status_ring_avatar.dart';

final _boundaryKey = GlobalKey();

Future<void> _savePng(WidgetTester tester, String filename) async {
  await tester.pump(const Duration(milliseconds: 600));
  final boundary = _boundaryKey.currentContext!
      .findRenderObject() as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer
        .asUint8List(data.offsetInBytes, data.lengthInBytes);
  });
  if (bytes == null) {
    fail('Failed to capture screenshot $filename');
  }
  // Written synchronously after the async capture: the flutter_tester event
  // loop must stay unblocked between runAsync returning and the file write,
  // otherwise the write can stall behind the pending microtask queue.
  final dir = Directory('docs/ui-polish/screenshots');
  dir.createSync(recursive: true);
  final file = File('${dir.path}/$filename');
  file.writeAsBytesSync(bytes);
  // ignore: avoid_print
  print('screenshot: ${file.absolute.path}');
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

// Mirrors the refined _GroupCard visual language (shared surface, component
// radius, primary/secondary text, role chip) so the screenshot shows the real
// design tokens rather than a placeholder.
class _GroupCardMock extends StatelessWidget {
  const _GroupCardMock({
    required this.name,
    required this.description,
    required this.members,
    required this.role,
    required this.accent,
  });

  final String name;
  final String description;
  final int members;
  final String role;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = app_colors.componentRadius(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Text(
                  name.isNotEmpty ? name[0].toUpperCase() : 'G',
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        '$members members',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          role,
                          style: TextStyle(
                            color: scheme.onPrimaryContainer,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupsScreenMock extends StatelessWidget {
  const _GroupsScreenMock({required this.light});

  final bool light;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final invites = [
      GroupInvite(
        id: 'i1',
        groupId: 'g1',
        groupName: 'Weekend Crew',
        inviterName: 'Zuri A.',
        createdAt: now,
      ),
      GroupInvite(
        id: 'i2',
        groupId: 'g2',
        groupName: 'Design Squad',
        inviterName: 'Otieno K.',
        createdAt: now,
      ),
    ];
    return _themeWrap(
      light: light,
      child: Scaffold(
        appBar: AppBar(title: const Text('Groups')),
        body: ListView(
          children: [
            const _StarterBanner(),
            for (final inv in invites)
              GroupInviteTile(
                invite: inv,
                onAccept: () {},
                onDecline: () {},
              ),
            const _DividerMock(),
            _GroupCardMock(
              name: 'Crew',
              description: 'Close friends and weekly plans',
              members: 6,
              role: 'Admin',
              accent: Theme.of(context).colorScheme.primary,
            ),
            _GroupCardMock(
              name: 'Design Squad',
              description: 'Typography, motion, and craft',
              members: 12,
              role: 'Owner',
              accent: Theme.of(context).colorScheme.tertiary,
            ),
            _GroupCardMock(
              name: 'Game Night',
              description: 'Saturday sessions',
              members: 4,
              role: 'Member',
              accent: Theme.of(context).colorScheme.secondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _StarterBanner extends StatelessWidget {
  const _StarterBanner();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(app_colors.componentRadius(context)),
          border: Border.all(color: scheme.primary.withValues(alpha: 0.2)),
        ),
        child: Row(
          children: [
            Icon(Icons.groups_outlined, color: scheme.onPrimaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Start your first group',
                      style: TextStyle(
                          color: scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w700)),
                  Text('Invite the people who matter',
                      style: TextStyle(
                          color: scheme.onPrimaryContainer.withValues(alpha: 0.8),
                          fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DividerMock extends StatelessWidget {
  const _DividerMock();

  @override
  Widget build(BuildContext context) =>
      const Divider(height: 24, indent: 16, endIndent: 16);
}

class _ProfileMock extends StatelessWidget {
  const _ProfileMock({required this.light});

  final bool light;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _themeWrap(
      light: light,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Profile'),
          actions: [
            IconButton(onPressed: () {}, icon: const Icon(Icons.more_vert)),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              // Cover (solid gradient stand-in for the themed cover image).
              Container(
                height: 160,
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: LinearGradient(
                    colors: [
                      scheme.primary.withValues(alpha: 0.85),
                      scheme.tertiary.withValues(alpha: 0.7),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
              ),
              // Avatar with status ring.
              StatusRingAvatar(
                size: 96,
                active: true,
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.surface, width: 3),
                  ),
                  child: Center(
                    child: Text(
                      'Z',
                      style: TextStyle(
                        color: scheme.onPrimaryContainer,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Zuri A.',
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                '@zuri',
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Usually on a run · Design nerd',
                style: TextStyle(
                  color: scheme.tertiary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _StatMock(label: 'Followers', count: '1,204'),
                    const SizedBox(width: 24),
                    _StatMock(label: 'Following', count: '318'),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {},
                        icon: const Icon(Icons.person_add_alt_1, size: 18),
                        label: const Text('Follow'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {},
                        icon: const Icon(Icons.chat_bubble_outline, size: 18),
                        label: const Text('Message'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatMock extends StatelessWidget {
  const _StatMock({required this.label, required this.count});

  final String label;
  final String count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        children: [
          Text(count,
              style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 20,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(label,
              style: TextStyle(
                  color: scheme.onSurfaceVariant, fontSize: 12)),
        ],
      ),
    );
  }
}

void main() {
  testWidgets('screenshot: groups list dark mobile', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(RepaintBoundary(
      key: _boundaryKey,
      child: const _GroupsScreenMock(light: false),
    ));
    await _savePng(tester, 'groups_dark_mobile.png');
  });

  testWidgets('screenshot: groups list light mobile', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(RepaintBoundary(
      key: _boundaryKey,
      child: const _GroupsScreenMock(light: true),
    ));
    await _savePng(tester, 'groups_light_mobile.png');
  });

  testWidgets('screenshot: groups list dark desktop', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(RepaintBoundary(
      key: _boundaryKey,
      child: const _GroupsScreenMock(light: false),
    ));
    await _savePng(tester, 'groups_dark_desktop.png');
  });

  testWidgets('screenshot: profile dark mobile', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(RepaintBoundary(
      key: _boundaryKey,
      child: _ProfileMock(light: false),
    ));
    await _savePng(tester, 'profile_dark_mobile.png');
  });

  testWidgets('screenshot: profile light mobile', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(RepaintBoundary(
      key: _boundaryKey,
      child: _ProfileMock(light: true),
    ));
    await _savePng(tester, 'profile_light_mobile.png');
  });

  testWidgets('screenshot: profile dark desktop', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(RepaintBoundary(
      key: _boundaryKey,
      child: _ProfileMock(light: false),
    ));
    await _savePng(tester, 'profile_dark_desktop.png');
  });
}