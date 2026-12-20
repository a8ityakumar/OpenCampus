import 'package:flutter/foundation.dart';

import '../../core/config/app_version.dart';

/// Update configuration read from `public.app_config`.
@immutable
class AppUpdateConfig {
  /// Creates an [AppUpdateConfig].
  const AppUpdateConfig({
    required this.minVersion,
    required this.latestVersion,
    required this.updateUrl,
    required this.apkUrl,
    required this.forceUpdate,
    required this.updateMessage,
  });

  /// Constructs an [AppUpdateConfig] from a Supabase row.
  factory AppUpdateConfig.fromJson(Map<String, dynamic> json) {
    return AppUpdateConfig(
      minVersion: (json['min_version'] as String?)?.trim() ?? '',
      latestVersion: (json['latest_version'] as String?)?.trim() ?? '',
      updateUrl: (json['update_url'] as String?)?.trim() ?? '',
      apkUrl: (json['apk_url'] as String?)?.trim() ?? '',
      forceUpdate: json['force_update'] == true,
      updateMessage: (json['update_message'] as String?)?.trim() ??
          'A newer version of OpenCampus is available.',
    );
  }

  /// Minimum required version when [forceUpdate] is enabled.
  final String minVersion;

  /// Latest published app version.
  final String latestVersion;

  /// Fallback browser URL (e.g. GitHub release page).
  final String updateUrl;

  /// Direct downloadable APK URL for in-app updates.
  final String apkUrl;

  /// Whether older versions below [minVersion] must be blocked until updated.
  final bool forceUpdate;

  /// Message shown inside the optional or forced update prompt.
  final String updateMessage;

  /// True when [currentVersion] is strictly older than [minVersion] and [forceUpdate] is enabled.
  bool requiresForceUpdate([String currentVersion = AppVersion.current]) {
    if (!forceUpdate || minVersion.isEmpty) return false;
    return AppVersion.compare(currentVersion, minVersion) < 0;
  }

  /// True when [currentVersion] is strictly older than [latestVersion].
  bool hasOptionalUpdate([String currentVersion = AppVersion.current]) {
    if (latestVersion.isEmpty) return false;
    return AppVersion.compare(currentVersion, latestVersion) < 0;
  }

  /// Best direct APK URL for in-app download, or empty string if unavailable.
  String get effectiveApkUrl {
    if (apkUrl.isNotEmpty) return apkUrl;
    if (updateUrl.toLowerCase().endsWith('.apk')) return updateUrl;
    return '';
  }
}
