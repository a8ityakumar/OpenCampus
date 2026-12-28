import 'package:flutter/material.dart';

/// Memory-efficient network image with pixel-sized lazy decoding, subtle
/// loading placeholder, smooth fade-in, and reduced-motion support.
class LazyNetworkImage extends StatelessWidget {
  /// Creates a [LazyNetworkImage].
  const LazyNetworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.cacheWidth,
    this.cacheHeight,
    this.maxCacheWidth = 1200,
    this.placeholder,
    this.errorBuilder,
    this.fadeDuration = const Duration(milliseconds: 180),
  });

  /// Remote image URL.
  final String url;

  /// How the image should be inscribed into the space allocated during layout.
  final BoxFit fit;

  /// Optional logical width.
  final double? width;

  /// Optional logical height.
  final double? height;

  /// Explicit decoded pixel width override (auto-computed from layout when omitted).
  final int? cacheWidth;

  /// Explicit decoded pixel height override.
  final int? cacheHeight;

  /// Upper bound on auto-computed decoded width in physical pixels.
  final int maxCacheWidth;

  /// Widget displayed while the image is downloading/decoding.
  final Widget? placeholder;

  /// Builder invoked if loading fails.
  final ImageErrorWidgetBuilder? errorBuilder;

  /// Fade-in duration once the first frame arrives (zero when reduced motion is enabled).
  final Duration fadeDuration;

  int? _resolveCacheWidth(BuildContext context, BoxConstraints constraints) {
    if (cacheWidth != null) return cacheWidth;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final logicalWidth = (width != null && width!.isFinite)
        ? width!
        : (constraints.maxWidth.isFinite ? constraints.maxWidth : null);
    if (logicalWidth == null || logicalWidth <= 0) return maxCacheWidth;
    return (logicalWidth * dpr).round().clamp(64, maxCacheWidth);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final disableMotion = MediaQuery.disableAnimationsOf(context);
    final effectiveFade = disableMotion ? Duration.zero : fadeDuration;
    final fallbackPlaceholder = placeholder ??
        ColoredBox(color: theme.colorScheme.surfaceContainer);

    return LayoutBuilder(
      builder: (context, constraints) {
        final decodedWidth = _resolveCacheWidth(context, constraints);
        return Image.network(
          url,
          width: width,
          height: height,
          fit: fit,
          cacheWidth: decodedWidth,
          cacheHeight: cacheHeight,
          filterQuality: FilterQuality.low,
          gaplessPlayback: false,
          errorBuilder: errorBuilder,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || effectiveFade == Duration.zero) {
              return frame != null ? child : fallbackPlaceholder;
            }
            return Stack(
              fit: StackFit.passthrough,
              children: [
                if (frame == null) fallbackPlaceholder,
                AnimatedOpacity(
                  opacity: frame != null ? 1.0 : 0.0,
                  duration: effectiveFade,
                  curve: Curves.easeOut,
                  child: child,
                ),
              ],
            );
          },
        );
      },
    );
  }
}
