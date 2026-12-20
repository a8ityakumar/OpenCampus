import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Full-screen OLED interactive crop & adjust preview for profile pictures
/// (1:1 circular guide) and profile banners (wide rectangular guide).
class ImageCropPreviewPage extends StatefulWidget {
  /// Creates an [ImageCropPreviewPage].
  const ImageCropPreviewPage({
    super.key,
    required this.imageBytes,
    required this.isCircle,
    required this.title,
  });

  /// Raw picked image bytes.
  final Uint8List imageBytes;

  /// When `true`, crops with a 1:1 circular guide (DP); otherwise wide banner guide.
  final bool isCircle;

  /// AppBar title (e.g. `"Adjust photo"` or `"Adjust banner"`).
  final String title;

  /// Pushes the crop preview and returns the cropped PNG bytes, or `null` if cancelled.
  static Future<Uint8List?> show(
    BuildContext context, {
    required Uint8List imageBytes,
    required bool isCircle,
    required String title,
  }) {
    return Navigator.of(context).push<Uint8List?>(
      MaterialPageRoute<Uint8List?>(
        fullscreenDialog: true,
        builder: (_) => ImageCropPreviewPage(
          imageBytes: imageBytes,
          isCircle: isCircle,
          title: title,
        ),
      ),
    );
  }

  @override
  State<ImageCropPreviewPage> createState() => _ImageCropPreviewPageState();
}

class _ImageCropPreviewPageState extends State<ImageCropPreviewPage> {
  final GlobalKey _cropKey = GlobalKey();
  final TransformationController _transformController =
      TransformationController();
  bool _exporting = false;

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  Future<void> _confirmCrop() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await Future<void>.delayed(Duration.zero);
      final boundary =
          _cropKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) Navigator.of(context).pop(widget.imageBytes);
        return;
      }
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (!mounted) return;
      Navigator.of(context).pop(
        byteData?.buffer.asUint8List() ?? widget.imageBytes,
      );
    } catch (_) {
      if (mounted) Navigator.of(context).pop(widget.imageBytes);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final frameWidth = (screen.width - 32).clamp(220.0, 560.0);
    final frameHeight = widget.isCircle
        ? frameWidth.clamp(220.0, screen.height * 0.56)
        : (frameWidth * 7 / 16).clamp(140.0, screen.height * 0.42);
    final actualWidth = widget.isCircle ? frameHeight : frameWidth;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: TextButton(
          onPressed: _exporting ? null : () => Navigator.of(context).pop(null),
          child: const Text(
            'Cancel',
            style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
          ),
        ),
        leadingWidth: 80,
        centerTitle: true,
        title: Text(
          widget.title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: FilledButton(
                onPressed: _exporting ? null : _confirmCrop,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  minimumSize: const Size(68, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: const StadiumBorder(),
                ),
                child: _exporting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : const Text(
                        'Done',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: actualWidth,
                      height: frameHeight,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          widget.isCircle ? actualWidth / 2 : 18,
                        ),
                        child: RepaintBoundary(
                          key: _cropKey,
                          child: ColoredBox(
                            color: Colors.black,
                            child: InteractiveViewer(
                              transformationController: _transformController,
                              minScale: 1.0,
                              maxScale: 4.5,
                              boundaryMargin: const EdgeInsets.all(260),
                              clipBehavior: Clip.none,
                              child: SizedBox(
                                width: actualWidth,
                                height: frameHeight,
                                child: Image.memory(
                                  widget.imageBytes,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    IgnorePointer(
                      child: Container(
                        width: actualWidth,
                        height: frameHeight,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            widget.isCircle ? actualWidth / 2 : 18,
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.72),
                            width: 1.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Pinch to zoom · Drag to adjust',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Colors.white60,
                          fontWeight: FontWeight.w500,
                        ),
                  ),
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: () =>
                        _transformController.value = Matrix4.identity(),
                    icon: const Icon(
                      Icons.refresh_rounded,
                      size: 16,
                      color: Colors.white70,
                    ),
                    label: const Text(
                      'Reset',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
