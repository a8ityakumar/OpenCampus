import 'dart:async';

import 'package:flutter/services.dart';

/// Lightweight native haptic feedback helpers for OpenCampus buttons & controls.
abstract final class AppHaptics {
  /// Subtle tick for tab switches, toggles, and secondary icon buttons.
  static void selection() => unawaited(HapticFeedback.selectionClick());

  /// Crisp light impact for primary actions (send DM, compose, like, save).
  static void impact() => unawaited(HapticFeedback.lightImpact());
}
