import 'package:flutter/material.dart';

import '../../../core/utils/app_haptics.dart';
import 'frosted_glass.dart';

/// Destination descriptor for a tab inside [FloatingPillDock].
@immutable
class DockDestination {
  /// Creates a [DockDestination].
  const DockDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.badgeCount = 0,
  });

  /// Short accessible tab label.
  final String label;

  /// Icon shown when inactive.
  final IconData icon;

  /// Icon shown when selected.
  final IconData selectedIcon;

  /// Optional unread badge count rendered on the icon corner.
  final int badgeCount;
}

/// Centered Nothing-inspired frosted glass pill dock: compact navigation tabs
/// paired with a high-contrast circular `+` upload button inside one real-time
/// translucent frosted pill.
class FloatingPillDock extends StatelessWidget {
  /// Creates a [FloatingPillDock].
  const FloatingPillDock({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    required this.onCreateTap,
  });

  /// Navigation tabs inside the dock pill (e.g. Home, Search).
  final List<DockDestination> destinations;

  /// Index of the currently active tab.
  final int selectedIndex;

  /// Called when a navigation tab is tapped.
  final ValueChanged<int> onSelect;

  /// Called when the high-contrast circular `+` button is tapped.
  final VoidCallback onCreateTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Center(
          child: FrostedGlassSurface(
            borderRadius: 999,
            blurSigma: 20,
            tintColor: isDark ? const Color(0xFF141519) : Colors.white,
            backgroundOpacity: isDark ? 0.42 : 0.64,
            showBorder: false,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < destinations.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  _DockIconButton(
                    destination: destinations[i],
                    selected: i == selectedIndex,
                    onTap: () {
                      AppHaptics.selection();
                      onSelect(i);
                    },
                  ),
                ],
                const SizedBox(width: 8),
                _DockCreateButton(
                  onTap: () {
                    AppHaptics.impact();
                    onCreateTap();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DockIconButton extends StatelessWidget {
  const _DockIconButton({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final DockDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeColor = theme.colorScheme.onSurface;
    final inactiveColor = theme.colorScheme.onSurface.withValues(alpha: 0.45);

    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: destination.label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(
                    selected ? destination.selectedIcon : destination.icon,
                    size: 24,
                    color: selected ? activeColor : inactiveColor,
                  ),
                  if (destination.badgeCount > 0)
                    Positioned(
                      top: -5,
                      right: -8,
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 16,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF4D4F),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          destination.badgeCount > 99
                              ? '99+'
                              : '${destination.badgeCount}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            height: 1.0,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockCreateButton extends StatelessWidget {
  const _DockCreateButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.08);
    final fg = theme.colorScheme.onSurface;

    return Semantics(
      button: true,
      excludeSemantics: true,
      label: 'Create post or upload',
      child: Material(
        color: bg,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Icon(Icons.add_rounded, size: 24, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}
