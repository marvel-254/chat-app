import 'package:flutter/material.dart';

/// BRO primary navigation icon language.
///
/// A single, coherent icon family drawn on a 24x24 grid with a consistent
/// stroke weight for outlined variants and matching filled silhouettes for
/// active states. Rendered with [CustomPainter] so every Android density
/// bucket scales crisply without bitmap assets or mixed icon libraries.
///
/// Optical conventions:
/// - All glyphs share a visual core (roughly 3.5..20.5 on the 24 grid).
/// - Rounded caps and joins match BRO's soft geometry.
/// - Filled variants stay optically aligned with outlined ones.
abstract final class BroNavIcons {
  static const chats = _ChatsPaint.outlined;
  static const groups = _GroupsPaint.outlined;
  static const calls = _CallsPaint.outlined;
  static const updates = _UpdatesPaint.outlined;
  static const notifications = _NotificationsPaint.outlined;
  static const notificationsFilled = _NotificationsPaint.filled;

  static const chatsFilled = _ChatsPaint.filled;
  static const groupsFilled = _GroupsPaint.filled;
  static const callsFilled = _CallsPaint.filled;
  static const updatesFilled = _UpdatesPaint.filled;
  static const postsFilled = _GridPaint.filled;

  /// Posts destination glyph (3x3 app-grid).
  static const posts = _GridPaint.outlined;
  static const postsFilled = _GridPaint.filled;

  /// Utility glyph for the Settings destination (tuned-slider glyph).
  static const settings = _SettingsPaint.outlined;
  static const settingsFilled = _SettingsPaint.filled;
}

/// An [IconData]-like handle whose glyph is painted by a [CustomPainter]
/// instead of a font glyph, so it renders identically at every density.
@immutable
class BroNavIconData {
  const BroNavIconData(this._factory);

  final CustomPainter Function(Color color, double strokeScale) _factory;

  CustomPainter painter(Color color, double strokeScale) =>
      _factory(color, strokeScale);
}

/// Renders a [BroNavIconData] via [CustomPaint], inheriting [IconTheme].
class BroNavIcon extends StatelessWidget {
  const BroNavIcon(this.data, {super.key, this.size, this.color});

  final BroNavIconData data;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final effectiveSize = size ?? theme.size ?? 24.0;
    final effectiveColor = color ?? theme.color ?? const Color(0xFFFFFFFF);
    return SizedBox.square(
      dimension: effectiveSize,
      child: CustomPaint(
        painter: _BrokerPainter(data, effectiveColor, effectiveSize),
      ),
    );
  }
}

class _BrokerPainter extends CustomPainter {
  final BroNavIconData data;
  final Color color;
  final double size;

  _BrokerPainter(this.data, this.color, this.size);

  @override
  void paint(Canvas canvas, Size canvasSize) =>
      data.painter(color, canvasSize.width / 24).paint(canvas, canvasSize);

  @override
  bool shouldRepaint(_BrokerPainter old) =>
      old.color != color || old.data != data || old.size != size;
}

// ---------------------------------------------------------------------------
// Shared painting helpers: one stroke weight, rounded caps/joins everywhere.
// The stroke width is pre-multiplied by the canvas scale factor so each
// painter can work directly in 24-grid units.
// ---------------------------------------------------------------------------

Paint _strokePaint(Color color, double s) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = 1.7 * s
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..isAntiAlias = true;

Paint _fillPaint(Color color) => Paint()
  ..color = color
  ..style = PaintingStyle.fill
  ..isAntiAlias = true;

// --- Chats: rounded chat bubble with three dots -----------------------------

class _ChatsPaint extends CustomPainter {
  const _ChatsPaint(this.color, this.isFilled, this.s);
  final Color color;
  final bool isFilled;
  final double s;

  static const outlined = _outlined;
  static const filled = _filled;
  static const _outlined = BroNavIconData(_outlinedFactory);
  static const _filled = BroNavIconData(_filledFactory);
  static CustomPainter _outlinedFactory(Color c, double s) =>
      _ChatsPaint(c, false, s);
  static CustomPainter _filledFactory(Color c, double s) =>
      _ChatsPaint(c, true, s);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(s);
    final bubble = Path()
      ..moveTo(4, 10.4)
      ..cubicTo(4, 6.3, 7.1, 3.5, 12, 3.5)
      ..cubicTo(16.9, 3.5, 20, 6.3, 20, 10.4)
      ..cubicTo(20, 14.5, 16.9, 17.3, 12, 17.3)
      ..cubicTo(10.9, 17.3, 9.9, 17.15, 9.0, 16.9)
      ..lineTo(5.6, 19.6)
      ..cubicTo(5.0, 20.1, 4.0, 19.7, 4.0, 18.9)
      ..close();

    if (isFilled) {
      canvas.saveLayer(null, Paint());
      canvas.drawPath(bubble, _fillPaint(color));
      final punch = Paint()..blendMode = BlendMode.clear;
      for (final dx in const [8.4, 12.0, 15.6]) {
        canvas.drawCircle(Offset(dx, 10.6), 1.05, punch);
      }
      canvas.restore();
    } else {
      canvas.drawPath(bubble, _strokePaint(color, s));
      final dot = _fillPaint(color);
      for (final dx in const [8.4, 12.0, 15.6]) {
        canvas.drawCircle(Offset(dx, 10.6), 1.05, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_ChatsPaint old) =>
      old.color != color || old.isFilled != isFilled;
}

// --- Groups: center person + two companions ---------------------------------

class _GroupsPaint extends CustomPainter {
  const _GroupsPaint(this.color, this.isFilled, this.s);
  final Color color;
  final bool isFilled;
  final double s;

  static const outlined = BroNavIconData(_GroupsPaint._outlinedFactory);
  static const filled = BroNavIconData(_GroupsPaint._filledFactory);
  static CustomPainter _outlinedFactory(Color c, double s) =>
      _GroupsPaint(c, false, s);
  static CustomPainter _filledFactory(Color c, double s) =>
      _GroupsPaint(c, true, s);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(s);
    final p = _strokePaint(color, s);

    final head = const Offset(12.0, 8.4);
    final shoulders = Path()
      ..moveTo(6.8, 19.2)
      ..cubicTo(6.8, 15.4, 9.0, 13.6, 12.0, 13.6)
      ..cubicTo(15.0, 13.6, 17.2, 15.4, 17.2, 19.2);

    final leftHead = const Offset(5.4, 9.6);
    final leftShoulder = Path()
      ..moveTo(2.4, 18.4)
      ..cubicTo(2.4, 15.8, 3.9, 14.4, 6.0, 14.2);
    final rightHead = const Offset(18.6, 9.6);
    final rightShoulder = Path()
      ..moveTo(21.6, 18.4)
      ..cubicTo(21.6, 15.8, 20.1, 14.4, 18.0, 14.2);

    if (isFilled) {
      canvas.drawCircle(head, 3.0, _fillPaint(color));
      canvas.drawPath(shoulders, _fillPaint(color));
      final companion = _fillPaint(color)..color = color.withValues(alpha: .5);
      canvas.drawCircle(leftHead, 2.3, companion);
      canvas.drawCircle(rightHead, 2.3, companion);
      final cStroke = Paint()
        ..color = color.withValues(alpha: .5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.3
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(leftShoulder, cStroke);
      canvas.drawPath(rightShoulder, cStroke);
    } else {
      canvas.drawCircle(head, 3.0, p);
      canvas.drawPath(shoulders, p);
      canvas.drawCircle(leftHead, 2.3, p);
      canvas.drawCircle(rightHead, 2.3, p);
      canvas.drawPath(leftShoulder, p);
      canvas.drawPath(rightShoulder, p);
    }
  }

  @override
  bool shouldRepaint(_GroupsPaint old) =>
      old.color != color || old.isFilled != isFilled;
}

// --- Calls: handset with a signal wave --------------------------------------

class _CallsPaint extends CustomPainter {
  const _CallsPaint(this.color, this.isFilled, this.s);
  final Color color;
  final bool isFilled;
  final double s;

  static const outlined = BroNavIconData(_CallsPaint._outlinedFactory);
  static const filled = BroNavIconData(_CallsPaint._filledFactory);
  static CustomPainter _outlinedFactory(Color c, double s) =>
      _CallsPaint(c, false, s);
  static CustomPainter _filledFactory(Color c, double s) =>
      _CallsPaint(c, true, s);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(s);
    final handset = Path()
      ..moveTo(7.0, 4.2)
      ..cubicTo(7.8, 4.2, 8.5, 4.7, 8.8, 5.4)
      ..lineTo(9.9, 8.0)
      ..cubicTo(10.2, 8.7, 10.0, 9.5, 9.4, 10.0)
      ..lineTo(8.3, 10.9)
      ..cubicTo(9.2, 12.9, 11.1, 14.8, 13.1, 15.7)
      ..lineTo(14.0, 14.6)
      ..cubicTo(14.5, 14.0, 15.3, 13.8, 16.0, 14.1)
      ..lineTo(18.6, 15.2)
      ..cubicTo(19.3, 15.5, 19.8, 16.2, 19.8, 17.0)
      ..lineTo(19.8, 18.6)
      ..cubicTo(19.8, 19.7, 18.9, 20.6, 17.8, 20.5)
      ..cubicTo(11.4, 19.9, 4.1, 12.6, 3.5, 6.2)
      ..cubicTo(3.4, 5.1, 4.3, 4.2, 5.4, 4.2)
      ..close();

    canvas.drawPath(
        handset, isFilled ? _fillPaint(color) : _strokePaint(color, s));

    // Two signal arcs, upper-right (kept on both variants for identity).
    final wave = _strokePaint(color, s)..strokeWidth = 1.5 * s;
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(16.9, 6.6), radius: 2.1),
      -1.05, 1.15, false, wave);
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(16.9, 6.6), radius: 4.1),
      -1.05, 1.15, false, wave);
  }

  @override
  bool shouldRepaint(_CallsPaint old) =>
      old.color != color || old.isFilled != isFilled;
}

// --- Updates: dashed story ring with a center dot ---------------------------

class _UpdatesPaint extends CustomPainter {
  const _UpdatesPaint(this.color, this.isFilled, this.s);
  final Color color;
  final bool isFilled;
  final double s;

  static const outlined = BroNavIconData(_UpdatesPaint._outlinedFactory);
  static const filled = BroNavIconData(_UpdatesPaint._filledFactory);
  static CustomPainter _outlinedFactory(Color c, double s) =>
      _UpdatesPaint(c, false, s);
  static CustomPainter _filledFactory(Color c, double s) =>
      _UpdatesPaint(c, true, s);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(s);
    final center = const Offset(12.0, 12.0);

    if (isFilled) {
      // Solid ring with an inner knockout: reads as a filled story disc.
      canvas.saveLayer(null, Paint());
      canvas.drawCircle(center, 8.4, _fillPaint(color));
      canvas.drawCircle(center, 5.2, Paint()..blendMode = BlendMode.clear);
      canvas.restore();
      canvas.drawCircle(center, 2.6, _fillPaint(color));
    } else {
      // Dashed ring: distinctive, modern "updates feed" glyph.
      final ring = Path()
        ..addOval(Rect.fromCircle(center: center, radius: 8.4));
      final dash = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round;
      final metric = ring.computeMetrics().first;
      const dashLen = 3.6;
      const gapLen = 2.4;
      var dist = 0.0;
      var even = true;
      while (dist < metric.length) {
        final end =
            (dist + (even ? dashLen : gapLen)).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(dist, end), dash);
        dist = end;
        even = !even;
      }
      canvas.drawCircle(center, 2.6, _fillPaint(color));
    }
  }

  @override
  bool shouldRepaint(_UpdatesPaint old) =>
      old.color != color || old.isFilled != isFilled;
}

// --- Notifications: bell with sound waves ----------------------------------

class _NotificationsPaint extends CustomPainter {
  const _NotificationsPaint(this.color, this.isFilled, this.s);
  final Color color;
  final bool isFilled;
  final double s;

  static const outlined = _outlined;
  static const filled = _filled;
  static const _outlined = BroNavIconData(_outlinedFactory);
  static const _filled = BroNavIconData(_filledFactory);
  static CustomPainter _outlinedFactory(Color c, double s) =>
      _NotificationsPaint(c, false, s);
  static CustomPainter _filledFactory(Color c, double s) =>
      _NotificationsPaint(c, true, s);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(s);
    final center = const Offset(12.0, 12.0);

    // Bell shape
    final bell = Path()
      ..moveTo(4.0, 14.0)
      ..cubicTo(4.0, 8.0, 8.0, 4.0, 12.0, 4.0)
      ..cubicTo(16.0, 4.0, 20.0, 8.0, 20.0, 14.0)
      ..cubicTo(20.0, 18.0, 16.0, 22.0, 12.0, 22.0)
      ..cubicTo(8.0, 22.0, 4.0, 18.0)
      ..close();

    if (isFilled) {
      canvas.saveLayer(null, Paint());
      canvas.drawPath(bell, _fillPaint(color));

      // Sound waves coming from the bell
      final wavePaint = _fillPaint(color)..color = color.withValues(alpha: 0.5);
      canvas.drawCircle(Offset(8.0, 10.0), 3.0, wavePaint);
      canvas.drawCircle(Offset(12.0, 10.0), 3.0, wavePaint);
      canvas.drawCircle(Offset(16.0, 10.0), 3.0, wavePaint);

      canvas.restore();
    } else {
      canvas.drawPath(bell, _strokePaint(color, s));

      // Sound waves coming from the bell (outlined)
      final waveStroke = _strokePaint(color, s)..strokeWidth = 1.5 * s;
      canvas.drawCircle(Offset(8.0, 10.0), 3.0, waveStroke);
      canvas.drawCircle(Offset(12.0, 10.0), 3.0, waveStroke);
      canvas.drawCircle(Offset(16.0, 10.0), 3.0, waveStroke);
    }
  }

  @override
  bool shouldRepaint(_NotificationsPaint old) =>
      old.color != color || old.isFilled != isFilled;
}

// --- Posts: 3x3 app-grid -------------------------------------------------

class _GridPaint extends CustomPainter {
  const _GridPaint(this.color, this.isFilled, this.s);
  final Color color;
  final bool isFilled;
  final double s;

  static const outlined = BroNavIconData(_GridPaint._outlinedFactory);
  static const filled = BroNavIconData(_GridPaint._filledFactory);
  static CustomPainter _outlinedFactory(Color c, double s) =>
      _GridPaint(c, false, s);
  static CustomPainter _filledFactory(Color c, double s) =>
      _GridPaint(c, true, s);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(s);
    final cells = <Offset>[
      const Offset(6, 6),
      const Offset(12, 6),
      const Offset(18, 6),
      const Offset(6, 12),
      const Offset(12, 12),
      const Offset(18, 12),
      const Offset(6, 18),
      const Offset(12, 18),
      const Offset(18, 18),
    ];
    if (isFilled) {
      for (final c in cells) {
        canvas.drawCircle(c, 2.4, _fillPaint(color));
      }
    } else {
      for (final c in cells) {
        canvas.drawCircle(c, 1.7, _strokePaint(color, s));
      }
    }
  }

  @override
  bool shouldRepaint(_GridPaint old) =>
      old.color != color || old.isFilled != isFilled;
}

// --- Settings: three tuned slider tracks with offset knobs ----------------

class _SettingsPaint extends CustomPainter {
  const _SettingsPaint(this.color, this.isFilled, this.s);
  final Color color;
  final bool isFilled;
  final double s;

  static const outlined = BroNavIconData(_SettingsPaint._outlinedFactory);
  static const filled = BroNavIconData(_SettingsPaint._filledFactory);
  static CustomPainter _outlinedFactory(Color c, double s) =>
      _SettingsPaint(c, false, s);
  static CustomPainter _filledFactory(Color c, double s) =>
      _SettingsPaint(c, true, s);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(s);
    final trackYs = [7.0, 12.0, 17.0];
    final knobXs = [14.6, 8.6, 15.8];
    for (var i = 0; i < trackYs.length; i++) {
      final y = trackYs[i];
      final knobX = knobXs[i];
      if (isFilled) {
        // Thick track with a solid knob.
        final track = RRect.fromRectAndRadius(
          Rect.fromLTWH(4.4, y - 1.5, 15.2, 3.0),
          const Radius.circular(1.5),
        );
        canvas.drawRRect(track, _fillPaint(color));
        canvas.drawCircle(Offset(knobX, y), 2.6,
            _fillPaint(color.withValues(alpha: 0.35)));
        canvas.drawCircle(
            Offset(knobX, y),
            2.6,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4 * s);
      } else {
        final p = _strokePaint(color, s);
        canvas.drawLine(Offset(4.4, y), Offset(19.6, y), p);
        canvas.drawCircle(Offset(knobX, y), 2.4, _fillPaint(color));
      }
    }
  }

  @override
  bool shouldRepaint(_SettingsPaint old) =>
      old.color != color || old.isFilled != isFilled;
}
