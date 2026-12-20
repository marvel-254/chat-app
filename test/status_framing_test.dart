import 'package:bro_chat/services/status_framing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StatusFraming', () {
    test('defaults to identity', () {
      const f = StatusFraming();
      expect(f.scale, 1.0);
      expect(f.offsetX, 0.0);
      expect(f.offsetY, 0.0);
      expect(f.isIdentity, isTrue);
      expect(StatusFraming.identity.isIdentity, isTrue);
    });

    test('zooms clamp to [minScale, maxScale]', () {
      expect(StatusFraming.identity.zoomed(2.0).scale, 2.0);
      expect(StatusFraming.identity.zoomed(100).scale, StatusFraming.maxScale);
      expect(StatusFraming.identity.zoomed(0.01).scale, StatusFraming.minScale);
    });

    test('pan clamps to [-1, 1] and keeps zoom', () {
      final f = StatusFraming.identity.pan(10, 10);
      expect(f.offsetX, 1.0);
      expect(f.offsetY, 1.0);
      expect(f.scale, 1.0);
    });

    test('copyWith leaves omitted fields unchanged', () {
      final f = const StatusFraming(scale: 2.0, offsetX: 0.5, offsetY: -0.5)
          .copyWith(offsetX: 0.0);
      expect(f.scale, 2.0);
      expect(f.offsetX, 0.0);
      expect(f.offsetY, -0.5);
    });

    test('copyWith clamps out-of-range values', () {
      final f = const StatusFraming().copyWith(scale: 99, offsetX: 99);
      expect(f.scale, StatusFraming.maxScale);
      expect(f.offsetX, 1.0);
      expect(f.offsetY, 0.0);
    });

    test('zoomed then pan composes and clamps', () {
      final f = StatusFraming.identity.zoomed(1.5).pan(0.5, 0.5);
      expect(f.scale, 1.5);
      expect(f.offsetX, 0.5);
      expect(f.offsetY, 0.5);
      expect(f.isIdentity, isFalse);
    });

    test('isIdentity reflects all three components', () {
      expect(const StatusFraming(scale: 2.0).isIdentity, isFalse);
      expect(const StatusFraming(offsetX: 0.2).isIdentity, isFalse);
      expect(const StatusFraming(offsetY: -0.2).isIdentity, isFalse);
    });
  });
}