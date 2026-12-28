import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../core/config/app_settings_controller.dart';
import '../../../core/utils/app_haptics.dart';

/// Returns [normal] when animations are enabled, or [Duration.zero] when the
/// user enabled reduced motion in system accessibility settings.
Duration frostedMotionDuration(
  BuildContext context, [
  Duration normal = const Duration(milliseconds: 200),
]) {
  return MediaQuery.maybeDisableAnimationsOf(context) == true
      ? Duration.zero
      : normal;
}

/// Pure OLED `#000000` black canvas in dark mode and airy neutral backdrop in
/// light mode so interactive [FrostedGlassSurface] panels receive clean ambient
/// contrast from underlying content.
class FrostedBackdrop extends StatelessWidget {
  /// Creates a [FrostedBackdrop].
  const FrostedBackdrop({super.key, required this.child});

  /// Foreground content rendered over the canvas.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return ColoredBox(
      color: isDark ? Colors.black : theme.scaffoldBackgroundColor,
      child: child,
    );
  }
}

/// Matte, Nothing OS-inspired interactive frosted glass container using real-time
/// Gaussian [BackdropFilter] blur, natural translucency, subtle light diffusion,
/// and thin hairline borders—without glossy gradients or fake reflections.
class FrostedGlassSurface extends StatelessWidget {
  /// Creates a [FrostedGlassSurface].
  const FrostedGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = 22,
    this.blurSigma = 16,
    this.padding,
    this.onTap,
    this.tintColor,
    this.borderColor,
    this.backgroundOpacity,
    this.showShadow = true,
    this.showBorder = false,
  });

  /// Inner widget displayed inside the frosted glass surface.
  final Widget child;

  /// Corner radius in logical pixels.
  final double borderRadius;

  /// Smooth Gaussian blur radius applied to real-time background content.
  final double blurSigma;

  /// Optional inner padding.
  final EdgeInsetsGeometry? padding;

  /// Optional tap callback wrapped in an [InkWell].
  final VoidCallback? onTap;

  /// Optional surface tint override.
  final Color? tintColor;

  /// Optional border color override.
  final Color? borderColor;

  /// Optional opacity override controlling background color bleed-through.
  final double? backgroundOpacity;

  /// Whether to render a subtle depth shadow underneath the glass panel.
  final bool showShadow;

  /// Whether to draw a thin translucent border around the glass panel.
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettingsController.instance,
      builder: (context, _) {
        final settings = AppSettingsController.instance;
        final resolvedSigma = settings.effectiveSigma(blurSigma);
        final useSolidFallback = !settings.frostedEnabled || resolvedSigma <= 0;

        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        final highContrast = MediaQuery.maybeHighContrastOf(context) == true;
        final radius = BorderRadius.circular(borderRadius);

        final baseTint = tintColor ??
            (isDark ? const Color(0xFF16171B) : const Color(0xFFFFFFFF));
        final opacity = (highContrast || useSolidFallback)
            ? (isDark ? 0.94 : 0.96)
            : (backgroundOpacity ?? (isDark ? 0.40 : 0.56));
        final fillColor = baseTint.withValues(alpha: opacity.clamp(0.0, 1.0));

        final hairlineColor = borderColor ??
            (isDark
                ? Colors.white.withValues(alpha: highContrast ? 0.28 : 0.07)
                : Colors.black.withValues(alpha: highContrast ? 0.24 : 0.05));

        final diffusionOverlay = useSolidFallback
            ? Colors.transparent
            : (isDark
                ? Colors.white.withValues(alpha: 0.03)
                : Colors.white.withValues(alpha: 0.18));

        final inner =
            padding != null ? Padding(padding: padding!, child: child) : child;

        final panel = DecoratedBox(
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: radius,
            border: showBorder
                ? Border.all(
                    color: hairlineColor,
                    width: 0.6,
                  )
                : null,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: diffusionOverlay,
              borderRadius: radius,
            ),
            child: Material(
              color: Colors.transparent,
              child: onTap != null
                  ? InkWell(
                      onTap: onTap,
                      borderRadius: radius,
                      splashColor: (isDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.08),
                      highlightColor: (isDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.05),
                      child: inner,
                    )
                  : inner,
            ),
          ),
        );

        final clipped = ClipRRect(
          borderRadius: radius,
          child: highContrast || useSolidFallback
              ? panel
              : BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: resolvedSigma,
                    sigmaY: resolvedSigma,
                    tileMode: TileMode.clamp,
                  ),
                  child: panel,
                ),
        );

        if (!showShadow) return clipped;

        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.06),
                blurRadius: isDark ? 18 : 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: clipped,
        );
      },
    );
  }
}

/// Circular `48x48` Nothing-inspired frosted glass icon button for back,
/// menu, and banner overlay controls.
class FrostedGlassCircleButton extends StatelessWidget {
  /// Creates a [FrostedGlassCircleButton].
  const FrostedGlassCircleButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.iconSize = 20,
    this.iconColor,
    this.size = 44,
    this.translucentOverlay = false,
  });

  /// Icon displayed inside the circular frosted glass button.
  final IconData icon;

  /// Tooltip and semantic button label.
  final String tooltip;

  /// Tap callback; disables interactions when `null`.
  final VoidCallback? onPressed;

  /// Icon glyph size.
  final double iconSize;

  /// Optional icon tint override.
  final Color? iconColor;

  /// Visual circle diameter (minimum tap target stays >= 48dp).
  final double size;

  /// Uses lighter smoked translucency tuned for floating over banners/photos.
  final bool translucentOverlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = iconColor ??
        (translucentOverlay ? Colors.white : theme.colorScheme.onSurface);

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        excludeSemantics: true,
        label: tooltip,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: FrostedGlassSurface(
              borderRadius: 999,
              blurSigma: translucentOverlay ? 14 : 16,
              tintColor: translucentOverlay
                  ? const Color(0xFF0C0D10)
                  : (isDark ? const Color(0xFF18191E) : Colors.white),
              backgroundOpacity: translucentOverlay ? 0.34 : null,
              showBorder: !translucentOverlay,
              showShadow: !translucentOverlay,
              onTap: onPressed == null
                  ? null
                  : () {
                      AppHaptics.selection();
                      onPressed!();
                    },
              child: SizedBox(
                width: size,
                height: size,
                child: Icon(icon, size: iconSize, color: fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Interactive frosted-glass pill chip with real-time backdrop blur and
/// reduced-motion-safe selection transition.
class FrostedPillChip extends StatelessWidget {
  /// Creates a [FrostedPillChip].
  const FrostedPillChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  /// Chip text label.
  final String label;

  /// Whether this chip is currently selected.
  final bool selected;

  /// Callback invoked on tap.
  final VoidCallback onTap;

  /// Optional leading icon.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final highContrast = MediaQuery.maybeHighContrastOf(context) == true;
    final duration = frostedMotionDuration(context);
    final fg =
        selected ? theme.colorScheme.onPrimary : theme.colorScheme.onSurface;

    final pillContent = AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutCubic,
      constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: selected
            ? theme.colorScheme.primary
            : (isDark
                ? const Color(0xFF18191D).withValues(
                    alpha: highContrast ? 0.92 : 0.42,
                  )
                : Colors.white.withValues(alpha: highContrast ? 0.94 : 0.58)),
        border: selected
            ? Border.all(
                color: theme.colorScheme.primary,
                width: 0.6,
              )
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: fg,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    final interactive = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: pillContent,
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: label,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: highContrast || selected
            ? interactive
            : BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: 12,
                  sigmaY: 12,
                  tileMode: TileMode.clamp,
                ),
                child: interactive,
              ),
      ),
    );
  }
}

/// Real-time frosted glass top bar letting underlying scrolled content subtly
/// tint and diffuse through the surface.
class FrostedGlassBar extends StatelessWidget implements PreferredSizeWidget {
  /// Creates a [FrostedGlassBar].
  const FrostedGlassBar({
    super.key,
    required this.title,
    this.actions = const <Widget>[],
    this.centerTitle = false,
    this.leading,
  });

  /// Primary title widget (usually wrapped in `Semantics(header: true)`).
  final Widget title;

  /// Optional trailing action widgets.
  final List<Widget> actions;

  /// Centers [title] horizontally within the bar when `true`.
  final bool centerTitle;

  /// Optional leading widget (e.g. a back button).
  final Widget? leading;

  @override
  Size get preferredSize => const Size.fromHeight(62);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final highContrast = MediaQuery.maybeHighContrastOf(context) == true;

    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: (isDark ? const Color(0xFF0A0B0D) : theme.scaffoldBackgroundColor)
            .withValues(alpha: highContrast ? 0.94 : (isDark ? 0.56 : 0.68)),
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.07)
                : Colors.black.withValues(alpha: 0.05),
            width: 0.6,
          ),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 62,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: centerTitle
                ? Stack(
                    alignment: Alignment.center,
                    children: [
                      if (leading != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: leading!,
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 56),
                        child: title,
                      ),
                      if (actions.isNotEmpty)
                        Align(
                          alignment: Alignment.centerRight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: actions,
                          ),
                        ),
                    ],
                  )
                : Row(
                    children: [
                      if (leading != null) ...[
                        leading!,
                        const SizedBox(width: 4),
                      ],
                      Expanded(child: title),
                      ...actions,
                    ],
                  ),
          ),
        ),
      ),
    );

    return ClipRect(
      child: highContrast
          ? content
          : BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: 18,
                sigmaY: 18,
                tileMode: TileMode.clamp,
              ),
              child: content,
            ),
    );
  }
}

/// Interactive frosted glass wrapper for modal bottom sheets so background
/// content remains subtly perceptible behind the sheet.
class FrostedGlassSheet extends StatelessWidget {
  /// Creates a [FrostedGlassSheet].
  const FrostedGlassSheet({
    super.key,
    required this.child,
    this.showDragHandle = true,
  });

  /// Sheet body widget.
  final Widget child;

  /// Whether to render the centered matte pill drag handle at the top.
  final bool showDragHandle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final highContrast = MediaQuery.maybeHighContrastOf(context) == true;
    const radius = BorderRadius.vertical(top: Radius.circular(24));

    final sheetBody = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        color: (isDark ? const Color(0xFF101115) : const Color(0xFFFFFFFF))
            .withValues(alpha: highContrast ? 0.96 : (isDark ? 0.68 : 0.80)),
        border: Border(
          top: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.09)
                : Colors.black.withValues(alpha: 0.05),
            width: 0.6,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDragHandle) ...[
            const SizedBox(height: 10),
            Container(
              width: 34,
              height: 4,
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.24)
                    : Colors.black.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 6),
          ],
          Flexible(child: child),
        ],
      ),
    );

    return ClipRRect(
      borderRadius: radius,
      child: highContrast
          ? sheetBody
          : BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: 20,
                sigmaY: 20,
                tileMode: TileMode.clamp,
              ),
              child: sheetBody,
            ),
    );
  }
}

/// Full-width real-time frosted header shell for custom sticky headers (such
/// as Home and Search) with a thin bottom hairline so scrolling content flows
/// directly behind the translucent glass.
class FrostedGlassHeader extends StatelessWidget {
  /// Creates a [FrostedGlassHeader].
  const FrostedGlassHeader({
    super.key,
    required this.child,
    this.blurSigma = 16,
    this.showBottomBorder = true,
  });

  /// Inner header rows/tabs.
  final Widget child;

  /// Smooth Gaussian blur radius.
  final double blurSigma;

  /// Whether to draw a subtle 0.8dp bottom hairline separator.
  final bool showBottomBorder;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettingsController.instance,
      builder: (context, _) {
        final settings = AppSettingsController.instance;
        final resolvedSigma = settings.effectiveSigma(blurSigma);
        final useSolidFallback = !settings.frostedEnabled || resolvedSigma <= 0;
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        final highContrast = MediaQuery.maybeHighContrastOf(context) == true;

        final body = DecoratedBox(
          decoration: BoxDecoration(
            color: (isDark
                    ? const Color(0xFF000000)
                    : theme.scaffoldBackgroundColor)
                .withValues(
              alpha: (highContrast || useSolidFallback)
                  ? 0.98
                  : (isDark ? 0.72 : 0.78),
            ),
            border: showBottomBorder
                ? Border(
                    bottom: BorderSide(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.04)
                          : Colors.black.withValues(alpha: 0.04),
                      width: 0.5,
                    ),
                  )
                : null,
          ),
          child: child,
        );

        return ClipRect(
          child: highContrast || useSolidFallback
              ? body
              : BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: resolvedSigma,
                    sigmaY: resolvedSigma,
                    tileMode: TileMode.clamp,
                  ),
                  child: body,
                ),
        );
      },
    );
  }
}
