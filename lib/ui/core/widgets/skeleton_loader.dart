import 'package:flutter/material.dart';

/// Subtle pulsing placeholder block matching OLED dark and light themes.
/// Respects the platform reduced-motion (`disableAnimations`) setting.
class SkeletonShimmer extends StatefulWidget {
  /// Creates a [SkeletonShimmer] scope around skeleton shapes.
  const SkeletonShimmer({
    super.key,
    required this.child,
  });

  /// Skeleton layout tree rendered inside this shimmer scope.
  final Widget child;

  @override
  State<SkeletonShimmer> createState() => _SkeletonShimmerState();
}

class _SkeletonShimmerState extends State<SkeletonShimmer>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _disableMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce != _disableMotion) {
      _disableMotion = reduce;
      if (reduce) {
        _controller?.stop();
        _controller?.dispose();
        _controller = null;
      } else {
        _ensureController();
      }
    } else if (!reduce && _controller == null) {
      _ensureController();
    }
  }

  void _ensureController() {
    _controller ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) => Opacity(
        opacity: 0.45 + (0.45 * controller.value),
        child: child,
      ),
      child: widget.child,
    );
  }
}

/// Rounded rectangular or circular skeleton placeholder box.
class SkeletonBox extends StatelessWidget {
  /// Creates a [SkeletonBox].
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = 8,
    this.shape = BoxShape.rectangle,
  });

  /// Optional width in logical pixels.
  final double? width;

  /// Height in logical pixels.
  final double height;

  /// Corner radius when [shape] is [BoxShape.rectangle].
  final double borderRadius;

  /// Box shape (rectangle or circle).
  final BoxShape shape;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = isDark ? const Color(0xFF1A1B20) : const Color(0xFFE5E6EA);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        shape: shape,
        borderRadius: shape == BoxShape.rectangle
            ? BorderRadius.circular(borderRadius)
            : null,
      ),
    );
  }
}

/// Skeleton list displayed while the Home feed loads initial posts.
class FeedSkeletonList extends StatelessWidget {
  /// Creates a [FeedSkeletonList].
  const FeedSkeletonList({
    super.key,
    this.topPadding = 0,
    this.itemCount = 4,
  });

  /// Top inset matching the overlaid frosted header height.
  final double topPadding;

  /// Number of placeholder post cards to display.
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outlineVariant;
    return Semantics(
      label: 'Loading feed',
      child: SkeletonShimmer(
        child: ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(0, topPadding, 0, 120),
          itemCount: itemCount,
          separatorBuilder: (_, __) => Divider(
            height: 1,
            thickness: 1,
            color: outline,
          ),
          itemBuilder: (context, index) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SkeletonBox(
                  width: 40,
                  height: 40,
                  shape: BoxShape.circle,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          SkeletonBox(width: 112, height: 12),
                          SizedBox(width: 8),
                          SkeletonBox(width: 70, height: 12),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const SkeletonBox(width: double.infinity, height: 12),
                      const SizedBox(height: 6),
                      const SkeletonBox(width: 210, height: 12),
                      if (index.isEven) ...[
                        const SizedBox(height: 12),
                        SkeletonBox(
                          width: double.infinity,
                          height: (MediaQuery.sizeOf(context).width * 0.72)
                              .clamp(210.0, 380.0),
                          borderRadius: 16,
                        ),
                      ],
                      const SizedBox(height: 14),
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          SkeletonBox(width: 44, height: 14),
                          SkeletonBox(width: 44, height: 14),
                          SkeletonBox(width: 28, height: 14),
                          SkeletonBox(width: 28, height: 14),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Skeleton list displayed while Chats loads or switches accounts.
class ChatsSkeletonList extends StatelessWidget {
  /// Creates a [ChatsSkeletonList].
  const ChatsSkeletonList({super.key, this.itemCount = 8});

  /// Number of placeholder conversation rows.
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading chats',
      child: SkeletonShimmer(
        child: ListView.builder(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 120),
          itemCount: itemCount,
          itemBuilder: (_, __) => const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                SkeletonBox(width: 48, height: 48, shape: BoxShape.circle),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBox(width: 132, height: 13),
                      SizedBox(height: 7),
                      SkeletonBox(width: 196, height: 11),
                    ],
                  ),
                ),
                SizedBox(width: 10),
                SkeletonBox(width: 28, height: 10),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Skeleton placeholder displayed while Profile loads or switches accounts.
class ProfileSkeletonView extends StatelessWidget {
  /// Creates a [ProfileSkeletonView].
  const ProfileSkeletonView({super.key});

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return Semantics(
      label: 'Loading profile',
      child: SkeletonShimmer(
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 120),
          children: [
            SkeletonBox(
              width: double.infinity,
              height: 156 + topInset,
              borderRadius: 0,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      SkeletonBox(width: 160, height: 22),
                      SkeletonBox(width: 84, height: 84, shape: BoxShape.circle),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const SkeletonBox(width: 110, height: 13),
                  const SizedBox(height: 14),
                  const SkeletonBox(width: double.infinity, height: 12),
                  const SizedBox(height: 6),
                  const SkeletonBox(width: 220, height: 12),
                  const SizedBox(height: 16),
                  const Row(
                    children: [
                      SkeletonBox(width: 88, height: 14),
                      SizedBox(width: 16),
                      SkeletonBox(width: 88, height: 14),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const SkeletonBox(
                    width: double.infinity,
                    height: 40,
                    borderRadius: 999,
                  ),
                  const SizedBox(height: 24),
                  const SkeletonBox(
                    width: double.infinity,
                    height: 170,
                    borderRadius: 16,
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
