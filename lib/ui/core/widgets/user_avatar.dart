import 'package:flutter/material.dart';

import '../../../core/utils/media_url_helper.dart';
import 'lazy_network_image.dart';

/// Circular user avatar that lazily decodes images and gracefully falls back to initials.
class UserAvatar extends StatelessWidget {
  /// Creates a [UserAvatar].
  const UserAvatar({
    super.key,
    required this.name,
    this.avatarUrl,
    this.radius = 18,
    this.decorative = false,
  });

  /// Display name used to derive the fallback initial.
  final String name;

  /// Optional remote avatar URL.
  final String? avatarUrl;

  /// Circle radius in logical pixels.
  final double radius;

  /// Whether this avatar sits next to the author name and should be excluded
  /// from duplicate screen-reader announcement.
  final bool decorative;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final initial = trimmed.isNotEmpty ? trimmed[0].toUpperCase() : '?';
    final hasUrl = avatarUrl != null && avatarUrl!.trim().isNotEmpty;
    final resolvedUrl = hasUrl
        ? MediaUrlHelper.thumbnailUrl(avatarUrl!.trim(), width: 240)
        : null;
    final theme = Theme.of(context);
    final size = radius * 2;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cachePx = (size * dpr).round().clamp(48, 360);

    final fallbackInitial = Container(
      width: size,
      height: size,
      color: theme.colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(4),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          initial,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurface,
          ),
        ),
      ),
    );

    final avatar = ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: resolvedUrl != null
            ? LazyNetworkImage(
                url: resolvedUrl,
                width: size,
                height: size,
                cacheWidth: cachePx,
                fit: BoxFit.cover,
                placeholder: fallbackInitial,
                errorBuilder: (_, __, ___) => fallbackInitial,
              )
            : fallbackInitial,
      ),
    );

    if (decorative) {
      return ExcludeSemantics(child: avatar);
    }

    return Semantics(
      image: true,
      excludeSemantics: true,
      label: 'Avatar for $name',
      child: avatar,
    );
  }
}
