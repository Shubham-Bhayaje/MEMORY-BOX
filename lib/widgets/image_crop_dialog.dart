import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../theme/app_theme.dart';

/// Pure-Flutter interactive image cropper (zero native plugin dependencies).
/// Returns a newly saved cropped PNG [File], or `null` if cancelled.
class ImageCropDialog extends StatefulWidget {
  final File imageFile;

  const ImageCropDialog({super.key, required this.imageFile});

  @override
  State<ImageCropDialog> createState() => _ImageCropDialogState();
}

enum _DragHandle { move, topLeft, topRight, bottomLeft, bottomRight }

class _ImageCropDialogState extends State<ImageCropDialog> {
  ui.Image? _decodedImage;
  String? _loadError;
  bool _isCropping = false;

  // Normalized crop rectangle within [0..1] x [0..1] of the image dimensions.
  Rect _cropNorm = const Rect.fromLTWH(0.05, 0.05, 0.90, 0.90);
  _DragHandle? _activeHandle;
  Offset? _lastFocal;

  static const double _minFraction = 0.12;
  static const double _handleHitSize = 36.0;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void dispose() {
    _decodedImage?.dispose();
    super.dispose();
  }

  Future<void> _loadImage() async {
    try {
      final bytes = await widget.imageFile.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => _decodedImage = frame.image);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = 'Could not load image: $e');
    }
  }

  Rect _computeImageRect(Size boxSize, ui.Image img) {
    final imgAspect = img.width / img.height;
    final boxAspect = boxSize.width / boxSize.height;
    double renderW;
    double renderH;
    if (imgAspect > boxAspect) {
      renderW = boxSize.width;
      renderH = boxSize.width / imgAspect;
    } else {
      renderH = boxSize.height;
      renderW = boxSize.height * imgAspect;
    }
    final left = (boxSize.width - renderW) / 2;
    final top = (boxSize.height - renderH) / 2;
    return Rect.fromLTWH(left, top, renderW, renderH);
  }

  Rect _normToScreen(Rect imageRect) {
    return Rect.fromLTWH(
      imageRect.left + _cropNorm.left * imageRect.width,
      imageRect.top + _cropNorm.top * imageRect.height,
      _cropNorm.width * imageRect.width,
      _cropNorm.height * imageRect.height,
    );
  }

  _DragHandle? _hitTest(Offset pos, Rect cropRect) {
    final corners = {
      _DragHandle.topLeft: cropRect.topLeft,
      _DragHandle.topRight: cropRect.topRight,
      _DragHandle.bottomLeft: cropRect.bottomLeft,
      _DragHandle.bottomRight: cropRect.bottomRight,
    };
    for (final entry in corners.entries) {
      if ((pos - entry.value).distance <= _handleHitSize) {
        return entry.key;
      }
    }
    if (cropRect.contains(pos)) {
      return _DragHandle.move;
    }
    return null;
  }

  void _onPanStart(DragStartDetails details, Rect imageRect) {
    final cropRect = _normToScreen(imageRect);
    _activeHandle = _hitTest(details.localPosition, cropRect);
    _lastFocal = details.localPosition;
  }

  void _onPanUpdate(DragUpdateDetails details, Rect imageRect) {
    final handle = _activeHandle;
    final last = _lastFocal;
    if (handle == null || last == null) return;

    final dx = (details.localPosition.dx - last.dx) / imageRect.width;
    final dy = (details.localPosition.dy - last.dy) / imageRect.height;
    _lastFocal = details.localPosition;

    double left = _cropNorm.left;
    double top = _cropNorm.top;
    double right = _cropNorm.right;
    double bottom = _cropNorm.bottom;

    switch (handle) {
      case _DragHandle.move:
        final w = _cropNorm.width;
        final h = _cropNorm.height;
        left = (left + dx).clamp(0.0, 1.0 - w);
        top = (top + dy).clamp(0.0, 1.0 - h);
        right = left + w;
        bottom = top + h;
        break;
      case _DragHandle.topLeft:
        left = (left + dx).clamp(0.0, right - _minFraction);
        top = (top + dy).clamp(0.0, bottom - _minFraction);
        break;
      case _DragHandle.topRight:
        right = (right + dx).clamp(left + _minFraction, 1.0);
        top = (top + dy).clamp(0.0, bottom - _minFraction);
        break;
      case _DragHandle.bottomLeft:
        left = (left + dx).clamp(0.0, right - _minFraction);
        bottom = (bottom + dy).clamp(top + _minFraction, 1.0);
        break;
      case _DragHandle.bottomRight:
        right = (right + dx).clamp(left + _minFraction, 1.0);
        bottom = (bottom + dy).clamp(top + _minFraction, 1.0);
        break;
    }

    setState(() {
      _cropNorm = Rect.fromLTRB(left, top, right, bottom);
    });
  }

  void _onPanEnd(DragEndDetails _) {
    _activeHandle = null;
    _lastFocal = null;
  }

  Future<void> _applyCrop() async {
    final img = _decodedImage;
    if (img == null || _isCropping) return;

    setState(() => _isCropping = true);
    try {
      final srcX = (_cropNorm.left * img.width).round().clamp(0, img.width - 1);
      final srcY = (_cropNorm.top * img.height).round().clamp(0, img.height - 1);
      final srcW = (_cropNorm.width * img.width).round().clamp(1, img.width - srcX);
      final srcH = (_cropNorm.height * img.height).round().clamp(1, img.height - srcY);

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final src = Rect.fromLTWH(
        srcX.toDouble(),
        srcY.toDouble(),
        srcW.toDouble(),
        srcH.toDouble(),
      );
      final dst = Rect.fromLTWH(0, 0, srcW.toDouble(), srcH.toDouble());
      canvas.drawImageRect(img, src, dst, Paint());

      final picture = recorder.endRecording();
      final cropped = await picture.toImage(srcW, srcH);
      final byteData = await cropped.toByteData(format: ui.ImageByteFormat.png);
      cropped.dispose();
      if (byteData == null) {
        throw Exception('Failed to encode cropped PNG');
      }

      final docsDir = await getApplicationDocumentsDirectory();
      final outPath =
          '${docsDir.path}/screenshot_crop_${DateTime.now().millisecondsSinceEpoch}.png';
      final outFile = File(outPath);
      await outFile.writeAsBytes(byteData.buffer.asUint8List());

      if (mounted) Navigator.of(context).pop(outFile);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCropping = false;
        _loadError = 'Crop failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text(
          'Crop Screenshot',
          style: TextStyle(color: Colors.white, fontSize: 18),
        ),
        actions: [
          TextButton(
            onPressed: _isCropping
                ? null
                : () => setState(
                      () => _cropNorm = const Rect.fromLTWH(0, 0, 1, 1),
                    ),
            child: const Text('Full', style: TextStyle(color: Colors.white70)),
          ),
          TextButton(
            onPressed: (_decodedImage == null || _isCropping) ? null : _applyCrop,
            child: _isCropping
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    'Done',
                    style: TextStyle(
                      color: AppTheme.primaryFixedDim,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + media.padding.bottom * 0.2),
          child: _loadError != null
              ? Center(
                  child: Text(
                    _loadError!,
                    style: const TextStyle(color: Colors.white),
                  ),
                )
              : _decodedImage == null
                  ? const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    )
                  : Column(
                      children: [
                        const Text(
                          'Drag corners to keep only the part you want to save or send to AI.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white70, fontSize: 12.5),
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (ctx, constraints) {
                              final boxSize = Size(
                                constraints.maxWidth,
                                constraints.maxHeight,
                              );
                              final imageRect = _computeImageRect(
                                boxSize,
                                _decodedImage!,
                              );
                              final cropRect = _normToScreen(imageRect);

                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onPanStart: (d) => _onPanStart(d, imageRect),
                                onPanUpdate: (d) => _onPanUpdate(d, imageRect),
                                onPanEnd: _onPanEnd,
                                child: CustomPaint(
                                  size: boxSize,
                                  painter: _CropOverlayPainter(
                                    image: _decodedImage!,
                                    imageRect: imageRect,
                                    cropRect: cropRect,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  final ui.Image image;
  final Rect imageRect;
  final Rect cropRect;

  _CropOverlayPainter({
    required this.image,
    required this.imageRect,
    required this.cropRect,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    canvas.drawImageRect(image, src, imageRect, Paint());

    // Translucent dark scrim outside cropRect
    final scrimPaint = Paint()..color = Colors.black.withValues(alpha: 0.58);
    canvas.drawRect(
      Rect.fromLTRB(imageRect.left, imageRect.top, imageRect.right, cropRect.top),
      scrimPaint,
    );
    canvas.drawRect(
      Rect.fromLTRB(imageRect.left, cropRect.bottom, imageRect.right, imageRect.bottom),
      scrimPaint,
    );
    canvas.drawRect(
      Rect.fromLTRB(imageRect.left, cropRect.top, cropRect.left, cropRect.bottom),
      scrimPaint,
    );
    canvas.drawRect(
      Rect.fromLTRB(cropRect.right, cropRect.top, imageRect.right, cropRect.bottom),
      scrimPaint,
    );

    // Subtle thirds grid
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 0.8;
    for (int i = 1; i <= 2; i++) {
      final dx = cropRect.left + cropRect.width * i / 3;
      final dy = cropRect.top + cropRect.height * i / 3;
      canvas.drawLine(Offset(dx, cropRect.top), Offset(dx, cropRect.bottom), gridPaint);
      canvas.drawLine(Offset(cropRect.left, dy), Offset(cropRect.right, dy), gridPaint);
    }

    // Crisp crop border
    final borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawRect(cropRect, borderPaint);

    // Corner handles
    final handlePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;
    const arm = 18.0;
    // Top-left
    canvas.drawLine(cropRect.topLeft, cropRect.topLeft + const Offset(arm, 0), handlePaint);
    canvas.drawLine(cropRect.topLeft, cropRect.topLeft + const Offset(0, arm), handlePaint);
    // Top-right
    canvas.drawLine(cropRect.topRight, cropRect.topRight + const Offset(-arm, 0), handlePaint);
    canvas.drawLine(cropRect.topRight, cropRect.topRight + const Offset(0, arm), handlePaint);
    // Bottom-left
    canvas.drawLine(cropRect.bottomLeft, cropRect.bottomLeft + const Offset(arm, 0), handlePaint);
    canvas.drawLine(cropRect.bottomLeft, cropRect.bottomLeft + const Offset(0, -arm), handlePaint);
    // Bottom-right
    canvas.drawLine(cropRect.bottomRight, cropRect.bottomRight + const Offset(-arm, 0), handlePaint);
    canvas.drawLine(cropRect.bottomRight, cropRect.bottomRight + const Offset(0, -arm), handlePaint);
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) {
    return oldDelegate.cropRect != cropRect ||
        oldDelegate.image != image ||
        oldDelegate.imageRect != imageRect;
  }
}
