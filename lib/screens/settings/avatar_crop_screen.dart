import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bro_chat/services/avatar_upload.dart';
import 'package:flutter/material.dart';

/// The chosen region, in source-image pixel coordinates.
class AvatarCropResult {
  const AvatarCropResult(this.side, this.center);
  final double side;
  final Offset center;
}

/// Full-screen crop/zoom editor. Shows the photo contain-fitted with a dim
/// overlay; the square crop is draggable (move) and resized with the zoom
/// slider. On confirm returns [AvatarCropResult] in source coordinates; on
/// cancel returns null.
class AvatarCropScreen extends StatefulWidget {
  const AvatarCropScreen({super.key, required this.bytes});
  final Uint8List bytes;

  @override
  State<AvatarCropScreen> createState() => _AvatarCropScreenState();
}

class _AvatarCropScreenState extends State<AvatarCropScreen> {
  Size? _sourceSize;
  bool _loading = true;

  Offset? _cropCenter; // viewport coords; null -> centred
  double _cropSide = 0; // viewport px; 0 -> 90% of max

  // Geometry of the current frame, refreshed each build so the confirm/slider
  // handlers can map viewport coords back to source coords exactly.
  Rect _rect = Rect.zero;
  Size _viewport = Size.zero;
  double _maxSide = 0;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  Future<void> _decode() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.bytes);
      final frame = await codec.getNextFrame();
      final size =
          Size(frame.image.width.toDouble(), frame.image.height.toDouble());
      frame.image.dispose();
      codec.dispose();
      if (!mounted) return;
      setState(() {
        _sourceSize = size;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() => super.dispose();

  void _onPan(DragUpdateDetails d) {
    setState(() {
      final base = _cropCenter ?? _rect.center;
      _cropCenter = base + d.delta;
    });
  }

  void _onZoom(double value) {
    setState(() => _cropSide = value * _maxSide);
  }

  void _confirm() {
    final src = _sourceSize;
    if (src == null) return;
    final c = cropToSource(
      cropRect: _rect,
      viewportSize: _viewport,
      sourceSize: src,
    );
    Navigator.of(context).pop(AvatarCropResult(c.side, c.center));
  }

  @override
  Widget build(BuildContext context) {
    final src = _sourceSize;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Crop photo'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : src == null
              ? const Center(child: Text("Couldn't open that photo."))
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final viewport =
                        Size(constraints.maxWidth, constraints.maxHeight);
                    final fitted = fittedImageRect(viewport, src);
                    final maxSide = math.min(fitted.width, fitted.height);
                    final double side = math.max(
                      1,
                      math.min(
                        _cropSide > 0 ? _cropSide : maxSide * 0.9,
                        maxSide,
                      ),
                    );
                    final rawCenter = _cropCenter ?? fitted.center;
                    final center = Offset(
                      _clamp(rawCenter.dx, side / 2,
                          math.max(side / 2, fitted.width - side / 2)),
                      _clamp(rawCenter.dy, side / 2,
                          math.max(side / 2, fitted.height - side / 2)),
                    );
                    final rect = Rect.fromCenter(
                        center: center, width: side, height: side);
                    // Expose geometry to the actions below.
                    _rect = rect;
                    _viewport = viewport;
                    _maxSide = maxSide;

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned.fromRect(
                          rect: fitted,
                          child: Image.memory(
                            widget.bytes,
                            fit: BoxFit.fill,
                          ),
                        ),
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _DimOverlay(crop: rect),
                          ),
                        ),
                        Positioned(
                          left: rect.left,
                          top: rect.top,
                          width: rect.width,
                          height: rect.height,
                          child: GestureDetector(
                            onPanUpdate: _onPan,
                            child: Container(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Theme.of(context).colorScheme.primary,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Text('Zoom'),
                  Expanded(
                    child: Slider(
                      min: 0.25,
                      max: 1,
                      value: _maxSide <= 0
                          ? 0.9
                          : math.max(
                              0.25,
                              math.min(
                                (_cropSide > 0 ? _cropSide : _maxSide * 0.9) /
                                    _maxSide,
                                1.0,
                              ),
                            ),
                      onChanged: _onZoom,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _confirm,
                  child: const Text('Use photo'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double _clamp(double v, double min, double max) =>
      v < min ? min : (v > max ? max : v);
}

/// Darkens everything outside [crop] (in the same coordinate space as the
/// provided size), clearing the crop area so the photo shows through.
class _DimOverlay extends CustomPainter {
  _DimOverlay({required this.crop});
  final Rect crop;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black.withAlpha(140),
    );
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // [crop] is already in the same viewport/local coords as this painter.
    canvas.drawRect(crop, Paint()..blendMode = BlendMode.clear);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DimOverlay old) => old.crop != crop;
}
