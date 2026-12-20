import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/status_framing.dart';

/// Modal editor for adjusting a photo status's framing (#243).
///
/// Drives everything from a single [StatusFraming] value: drag to pan, pinch
/// (or +/- buttons) to zoom, and arrow buttons for fine pan on desktop/web
/// where pinch is unavailable. Reset restores the default framing; cancel
/// discards the edit. Returns the chosen framing, or null when cancelled.
///
/// The composer applies the returned framing to its preview and persists it;
/// the viewer replays it so the preview matches the recipient's view.
class StatusFramingSheet extends StatefulWidget {
  const StatusFramingSheet({
    super.key,
    required this.imageBytes,
    this.initial = StatusFraming.identity,
  });

  final Uint8List imageBytes;
  final StatusFraming initial;

  /// Shows the editor and returns the chosen framing, or null if cancelled.
  static Future<StatusFraming?> show(
    BuildContext context, {
    required Uint8List imageBytes,
    StatusFraming initial = StatusFraming.identity,
  }) {
    return showModalBottomSheet<StatusFraming>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: StatusFramingSheet(
          imageBytes: imageBytes,
          initial: initial,
        ),
      ),
    );
  }

  @override
  State<StatusFramingSheet> createState() => _StatusFramingSheetState();
}

class _StatusFramingSheetState extends State<StatusFramingSheet> {
  late StatusFraming _framing = widget.initial;
  Offset _lastScaleFocal = Offset.zero;

  static const double _zoomStep = 1.2;
  static const double _panStep = 0.1;

  void _zoom(double factor) {
    setState(() => _framing = _framing.zoomed(factor));
  }

  void _pan(double dx, double dy) {
    setState(() => _framing = _framing.pan(dx, dy));
  }

  void _reset() {
    setState(() => _framing = StatusFraming.identity);
  }

  void _confirm() {
    Navigator.of(context).pop(_framing);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text('Adjust photo',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const Spacer(),
                TextButton(
                  onPressed: _reset,
                  child: const Text('Reset'),
                ),
                TextButton(
                  onPressed: _confirm,
                  child: const Text('Done'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 340),
              child: Center(
                child: GestureDetector(
                  onScaleUpdate: (s) {
                    // Pinch (scale != 1) zooms; focal-point drift pans so the
                    // image follows the fingers. A single-finger drag has
                    // scale == 1 and produces pure pan. One recognizer handles
                    // both (scale is a superset of pan).
                    final factor = s.scale;
                    if (factor != 1.0) {
                      _framing = _framing.zoomed(factor);
                    }
                    final dx = (s.focalPoint - _lastScaleFocal).dx / 600;
                    final dy = (s.focalPoint - _lastScaleFocal).dy / 600;
                    _lastScaleFocal = s.focalPoint;
                    _pan(dx, dy);
                  },
                  child: Transform.scale(
                    scale: _framing.scale,
                    alignment: Alignment.center,
                    child: Image.memory(
                      widget.imageBytes,
                      fit: BoxFit.contain,
                      width: 320,
                      height: 320,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Zoom out',
                  onPressed: () => _zoom(1 / _zoomStep),
                  icon: const Icon(Icons.zoom_out),
                ),
                IconButton(
                  tooltip: 'Zoom in',
                  onPressed: () => _zoom(_zoomStep),
                  icon: const Icon(Icons.zoom_in),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Move left',
                  onPressed: () => _pan(-_panStep, 0),
                  icon: const Icon(Icons.keyboard_arrow_left),
                ),
                IconButton(
                  tooltip: 'Move right',
                  onPressed: () => _pan(_panStep, 0),
                  icon: const Icon(Icons.keyboard_arrow_right),
                ),
                IconButton(
                  tooltip: 'Move up',
                  onPressed: () => _pan(0, -_panStep),
                  icon: const Icon(Icons.keyboard_arrow_up),
                ),
                IconButton(
                  tooltip: 'Move down',
                  onPressed: () => _pan(0, _panStep),
                  icon: const Icon(Icons.keyboard_arrow_down),
                ),
              ],
            ),
            SizedBox(height: 4),
            Semantics(
              label: 'Zoom ${_framing.scale.toStringAsFixed(1)}, '
                  'position x ${_framing.offsetX.toStringAsFixed(1)}, '
                  'y ${_framing.offsetY.toStringAsFixed(1)}',
              child: SizedBox(height: 24),
            ),
          ],
        ),
      ),
    );
  }
}