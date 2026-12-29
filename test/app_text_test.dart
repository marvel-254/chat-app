import 'package:bro_chat/theme/app_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AppText preserves semantic foreground colors', () {
    final base = ThemeData.dark();
    const onSurface = Color(0xFF111111);
    const onSurfaceVariant = Color(0xFF222222);
    const onPrimary = Color(0xFF333333);
    final theme = base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        onSurface: onSurface,
        onSurfaceVariant: onSurfaceVariant,
        onPrimary: onPrimary,
      ),
    );

    expect(AppText.subtitle(theme).color, onSurfaceVariant);
    expect(AppText.caption(theme).color, onSurfaceVariant);
    expect(AppText.body(theme).color, onSurfaceVariant);
    expect(AppText.button(theme).color, onPrimary);
    expect(AppText.oauthButton(theme).color, onSurface);
  });
}
