import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/models/avatar_config.dart';
import 'package:bro_chat/widgets/digital_avatar.dart';

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  group('AvatarConfig', () {
    test('falls back to defaults for null or empty json', () {
      const expected = AvatarConfig();
      expect(AvatarConfig.fromJson(null), expected);
      expect(AvatarConfig.fromJson(const {}), expected);
      expect(AvatarConfig.fromStorage(null), expected);
      expect(AvatarConfig.fromStorage(''), expected);
      expect(AvatarConfig.fromStorage('not json'), expected);
    });

    test('round-trips through json', () {
      const config = AvatarConfig(
        enabled: true,
        preset: 'robot',
        bodyHex: '#38BDF8',
        expression: 'wink',
        accessory: 'headphones',
        auraHex: '#FF5CA8',
        reaction: '🎉',
        animationsEnabled: false,
      );
      final restored = AvatarConfig.fromJson(config.toJson());
      expect(restored, config);
      expect(restored.hashCode, config.hashCode);
    });

    test('coerces unknown enum values back to defaults', () {
      final config = AvatarConfig.fromJson({
        'preset': 'spaceship',
        'expression': 'sleepy',
        'accessory': 'tiara',
        'reaction': '🤖',
      });
      expect(config.preset, 'orb');
      expect(config.expression, 'happy');
      expect(config.accessory, 'none');
      expect(config.reaction, '🔥');
    });

    test('rejects malformed hex colours', () {
      final config = AvatarConfig.fromJson({
        'body_hex': 'red',
        'aura_hex': '#12345',
      });
      expect(config.bodyHex, '#D4FF00');
      expect(config.auraHex, '#7C5CFF');
    });

    test('normalises valid hex colours to upper case', () {
      final config = AvatarConfig.fromJson({
        'body_hex': '#d4ff00',
      });
      expect(config.bodyHex, '#D4FF00');
    });

    test('reads a json string as returned by some transports', () {
      final config = AvatarConfig.fromStorage(jsonEncode({
        'preset': 'cat',
        'enabled': true,
      }));
      expect(config.preset, 'cat');
      expect(config.enabled, isTrue);
    });

    test('copyWith only changes the supplied fields', () {
      const base = AvatarConfig();
      final next = base.copyWith(expression: 'cool', accessory: 'halo');
      expect(next.expression, 'cool');
      expect(next.accessory, 'halo');
      expect(next.preset, base.preset);
      expect(next.bodyHex, base.bodyHex);
      expect(next.enabled, base.enabled);
    });

    test('accepts the expanded presets, accessories, expressions and reactions',
        () {
      final config = AvatarConfig.fromJson({
        'preset': 'spiky',
        'expression': 'laugh',
        'accessory': 'beard',
        'body_hex': '#A855F7',
        'aura_hex': '#00E5FF',
        'reaction': '💀',
      });
      expect(config.preset, 'spiky');
      expect(config.expression, 'laugh');
      expect(config.accessory, 'beard');
      expect(config.bodyHex, '#A855F7');
      expect(config.auraHex, '#00E5FF');
      expect(config.reaction, '💀');
      // the remaining new values are also valid
      expect(AvatarConfig.fromJson({'preset': 'ghost'}).preset, 'ghost');
      expect(AvatarConfig.fromJson({'accessory': 'crown'}).accessory, 'crown');
      expect(AvatarConfig.fromJson({'expression': 'sad'}).expression, 'sad');
      expect(AvatarConfig.fromJson({'reaction': '😎'}).reaction, '😎');
    });

    test('randomVisual keeps enabled/animations and stays in the allowed sets',
        () {
      final config = const AvatarConfig(
        enabled: true,
        animationsEnabled: false,
      ).randomVisual(rng: math.Random(42));
      expect(config.enabled, isTrue);
      expect(config.animationsEnabled, isFalse);
      expect(AvatarConfig.presets, contains(config.preset));
      expect(AvatarConfig.expressions, contains(config.expression));
      expect(AvatarConfig.accessories, contains(config.accessory));
      expect(AvatarConfig.bodyColors, contains(config.bodyHex));
      expect(AvatarConfig.auraColors, contains(config.auraHex));
      expect(AvatarConfig.reactions, contains(config.reaction));
      // deterministic with the same seed
      final again =
          const AvatarConfig(enabled: true).randomVisual(rng: math.Random(42));
      expect(again.preset, config.preset);
      expect(again.reaction, config.reaction);
    });
  });

  group('DigitalAvatar', () {
    testWidgets('renders a custom-painted avatar', (tester) async {
      await tester.pumpWidget(_host(const DigitalAvatar(
        config: AvatarConfig(animationsEnabled: false),
        size: 96,
      )));
      expect(tester.takeException(), isNull);
      expect(find.byType(DigitalAvatar), findsOneWidget);
      expect(find.byType(CustomPaint), findsAtLeastNWidgets(1));
    });

    testWidgets('plays the reaction effect when tapped', (tester) async {
      var reactions = 0;
      await tester.pumpWidget(_host(DigitalAvatar(
        config: const AvatarConfig(animationsEnabled: false),
        size: 96,
        onReact: () => reactions++,
      )));

      await tester.tap(find.byType(DigitalAvatar));
      await tester.pump();
      expect(reactions, 1);

      // Let the 900ms reaction animation finish.
      await tester.pump(const Duration(milliseconds: 950));
      expect(tester.takeException(), isNull);
    });

    testWidgets('ignores taps when interactive is false', (tester) async {
      var reactions = 0;
      await tester.pumpWidget(_host(DigitalAvatar(
        config: const AvatarConfig(animationsEnabled: false),
        size: 96,
        interactive: false,
        onReact: () => reactions++,
      )));

      await tester.tap(find.byType(DigitalAvatar));
      await tester.pump();
      expect(reactions, 0);
    });

    testWidgets('repaints when the config changes', (tester) async {
      await tester.pumpWidget(_host(const DigitalAvatar(
        config: AvatarConfig(animationsEnabled: false),
        size: 96,
      )));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(_host(const DigitalAvatar(
        config: AvatarConfig(
          animationsEnabled: false,
          preset: 'cat',
          expression: 'surprised',
          accessory: 'cap',
        ),
        size: 96,
      )));
      expect(tester.takeException(), isNull);
    });
  });
}
