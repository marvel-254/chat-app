import 'package:bro_chat/models/post.dart';
import 'package:bro_chat/posts/widgets/post_media_carousel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a failed carousel item does not fail the whole carousel',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 500,
              child: PostMediaCarousel(
                postId: 'p1',
                media: [
                  PostMedia(path: 'u1/one.jpg'),
                  PostMedia(path: 'u1/two.jpg'),
                ],
                displayUrls: [null, null],
                failedIndexes: {1},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // The second page is partially visible with the multi-image viewport.
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a single failed image has an unavailable state', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 500,
              child: PostMediaCarousel(
                postId: 'p1',
                media: [PostMedia(path: 'u1/one.jpg')],
                displayUrls: [null],
                failedIndexes: {0},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
