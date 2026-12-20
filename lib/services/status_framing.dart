/// Immutable zoom/pan framing for a photo status (#243).
///
/// [scale] is the zoom factor (1.0 = default cover framing). [offsetX] and
/// [offsetY] are normalized pan positions in [-1, 1] relative to center, where
/// 0,0 is centered. The same values are persisted and replayed by the viewer so
/// the composer preview matches what recipients see.
class StatusFraming {
  const StatusFraming({
    this.scale = 1.0,
    this.offsetX = 0.0,
    this.offsetY = 0.0,
  });

  static const StatusFraming identity = StatusFraming();

  /// Zoom factor, clamped to [minScale, maxScale].
  final double scale;

  /// Horizontal pan in [-1, 1].
  final double offsetX;

  /// Vertical pan in [-1, 1].
  final double offsetY;

  static const double minScale = 1.0;
  static const double maxScale = 4.0;

  StatusFraming copyWith({
    double? scale,
    double? offsetX,
    double? offsetY,
  }) {
    return StatusFraming(
      scale: _clamp(scale ?? this.scale, minScale, maxScale),
      offsetX: _clamp(offsetX ?? this.offsetX, -1.0, 1.0),
      offsetY: _clamp(offsetY ?? this.offsetY, -1.0, 1.0),
    );
  }

  /// Nudges the pan by [dx]/[dy] (each in roughly [-1, 1]) without changing
  /// zoom. Used by the on-screen arrow controls so the editor also works
  /// desktop/web where pinch is unavailable.
  StatusFraming pan(double dx, double dy) => copyWith(
        offsetX: offsetX + dx,
        offsetY: offsetY + dy,
      );

  /// Multiplies zoom by [factor] (e.g. 1.1 to zoom in, 1/1.1 to zoom out).
  StatusFraming zoomed(double factor) => copyWith(scale: scale * factor);

  bool get isIdentity =>
      scale == 1.0 && offsetX == 0.0 && offsetY == 0.0;

  static double _clamp(double v, double min, double max) {
    if (v < min) return min;
    if (v > max) return max;
    return v;
  }
}