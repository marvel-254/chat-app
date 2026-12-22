import 'package:bro_chat/posts/screens/post_composer_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ComposerValidation.validate', () {
    test('requires at least one photo', () {
      expect(
        ComposerValidation.validate(imageCount: 0, caption: 'hello'),
        'Add at least one photo.',
      );
    });

    test('caps the photo count', () {
      expect(
        ComposerValidation.validate(
            imageCount: 11, caption: 'hello'),
        contains('up to 10'),
      );
    });

    test('rejects over-length captions', () {
      expect(
        ComposerValidation.validate(
          imageCount: 1,
          caption: 'x' * 2201,
        ),
        'Captions are limited to 2200 characters.',
      );
    });

    test('accepts a valid input', () {
      expect(
        ComposerValidation.validate(
          imageCount: 3,
          caption: '   weekend vibes  ',
        ),
        isNull,
      );
    });

    test('edit mode allows zero new images', () {
      expect(
        ComposerValidation.validate(
          imageCount: 0,
          caption: 'Updated caption',
          requireImages: false,
        ),
        isNull,
      );
    });
  });
}
