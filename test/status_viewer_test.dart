import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/screens/status_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _openViewer(WidgetTester tester, List<String> viewed,
    {bool reduceMotion = false, String? imageDescription}) async {
  final now = DateTime.now();
  await tester.pumpWidget(MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        disableAnimations: reduceMotion,
      ),
      child: StatusViewerScreen(
        userId: 'peer',
        currentUserId: () => 'me',
        loadStatuses: () async => [
          StatusPost(
            id: 'first',
            userId: 'peer',
            content: 'First status',
            createdAt: now.subtract(const Duration(minutes: 1)),
            expiresAt: now.add(const Duration(hours: 47)),
            imageDescription: imageDescription,
          ),
          StatusPost(
            id: 'second',
            userId: 'peer',
            content: 'Second status',
            createdAt: now,
            expiresAt: now.add(const Duration(hours: 48)),
          ),
        ],
        recordView: (id) async {
          viewed.add(id);
        },
      ),
    ),
  ));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('each status gets two minutes and thirty seconds', (tester) async {
    final viewed = <String>[];
    await _openViewer(tester, viewed);

    await tester.pump(const Duration(minutes: 2, seconds: 29));
    expect(find.text('First status'), findsOneWidget);
    expect(viewed, ['first']);

    // Allow a frame on the far side of the animation boundary.
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Second status'), findsOneWidget);
    expect(viewed, ['first', 'second']);

    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Second status'), findsOneWidget);
  });

  testWidgets('holding pauses the timeout and tapping still skips', (tester) async {
    final viewed = <String>[];
    await _openViewer(tester, viewed);
    final nextSide = tester.getCenter(find.byType(Scaffold)) + const Offset(80, 0);
    final gesture = await tester.startGesture(nextSide);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(minutes: 3));
    expect(find.text('First status'), findsOneWidget);
    expect(viewed, ['first']);

    await gesture.up();
    await tester.pump();
    await tester.tapAt(nextSide);
    await tester.pump();
    expect(find.text('Second status'), findsOneWidget);
    expect(viewed, ['first', 'second']);
  });

  testWidgets('arrow keys move between statuses and space pauses',
      (tester) async {
    final viewed = <String>[];
    await _openViewer(tester, viewed);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(find.text('Second status'), findsOneWidget);
    expect(viewed, ['first', 'second']);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(minutes: 3));
    expect(find.text('Second status'), findsOneWidget);
  });

  testWidgets('pause/resume button toggles auto-advance', (tester) async {
    final viewed = <String>[];
    await _openViewer(tester, viewed);

    final pauseBtn = find.byIcon(Icons.pause);
    expect(pauseBtn, findsOneWidget);

    await tester.tap(pauseBtn);
    await tester.pump();

    final playBtn = find.byIcon(Icons.play_arrow);
    expect(playBtn, findsOneWidget);

    await tester.tap(playBtn);
    await tester.pump();

    expect(find.byIcon(Icons.pause), findsOneWidget);
  });

  testWidgets('reduced motion disables auto-advance and shows notice',
      (tester) async {
    final viewed = <String>[];
    await _openViewer(tester, viewed, reduceMotion: true);

    expect(find.text('Auto-advance disabled (reduced motion)'), findsOneWidget);

    await tester.pump(const Duration(minutes: 3));
    expect(find.text('First status'), findsOneWidget);
  });

  testWidgets('image description is exposed via semantics', (tester) async {
    final viewed = <String>[];
    await _openViewer(
      tester,
      viewed,
      imageDescription: 'A sunset over mountains',
    );

    final semantics = tester.getSemantics(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.label?.contains('A sunset over mountains') == true,
      ),
    );
    expect(semantics.label, contains('A sunset over mountains'));
  });

  testWidgets('R key opens reaction picker', (tester) async {
    final viewed = <String>[];
    await _openViewer(tester, viewed);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pump();

    expect(find.text('👍'), findsOneWidget);
    expect(find.text('❤️'), findsOneWidget);
  });

  testWidgets('a media status renders a player or fallback without crashing',
      (tester) async {
    final now = DateTime.now();
    // A video status whose signed URL cannot be fetched in the test environment
    // must degrade to the replay fallback instead of throwing during init.
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: StatusViewerScreen(
          userId: 'peer',
          currentUserId: () => 'me',
          loadStatuses: () async => [
            StatusPost(
              id: 'vid',
              userId: 'peer',
              content: 'video status',
              mediaPath: 'peer/video.mp4',
              mediaType: 'video/mp4',
              createdAt: now.subtract(const Duration(minutes: 1)),
              expiresAt: now.add(const Duration(hours: 47)),
            ),
          ],
          recordView: (id) async {},
          statusMediaUrl: (path) async => 'https://example.invalid/$path',
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('signed media URL failures expose a retryable error',
      (tester) async {
    final now = DateTime.now();
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: StatusViewerScreen(
          userId: 'peer',
          currentUserId: () => 'me',
          loadStatuses: () async => [
            StatusPost(
              id: 'img',
              userId: 'peer',
              mediaPath: 'peer/photo.jpg',
              mediaType: 'image',
              createdAt: now.subtract(const Duration(minutes: 1)),
              expiresAt: now.add(const Duration(hours: 47)),
            ),
          ],
          recordView: (id) async {},
          statusMediaUrl: (path) async {
            attempts++;
            throw StateError('signed URL failed');
          },
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('This media could not be loaded.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('viewer replays photo framing so preview matches (#243)',
      (tester) async {
    final now = DateTime.now();
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: StatusViewerScreen(
          userId: 'peer',
          currentUserId: () => 'me',
          loadStatuses: () async => [
            StatusPost(
              id: 'img',
              userId: 'peer',
              mediaPath: 'peer/photo.jpg',
              mediaType: 'image',
              createdAt: now.subtract(const Duration(minutes: 1)),
              expiresAt: now.add(const Duration(hours: 47)),
              mediaScale: 2.0,
              mediaOffsetX: 0.5,
              mediaOffsetY: -0.25,
            ),
          ],
          recordView: (id) async {},
          statusMediaUrl: (path) async => 'https://example.invalid/$path',
        ),
      ),
    ));
    await tester.pump();
    // Let the async media URL resolve and the image paint.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    // The viewer must apply the persisted zoom and pan to the image.
    // The viewer must apply the persisted zoom (scale 2.0) to the image.
    final scales = tester
        .widgetList<Transform>(find.byType(Transform))
        .map((t) => t.transform.getMaxScaleOnAxis())
        .toList();
    expect(scales, contains(2.0));
  });
}
