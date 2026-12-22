import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/in_app_updater.dart';
import '../../../core/utils/safe_url_launcher.dart';
import '../../../domain/models/app_update_config.dart';

/// Displays optional update popup (suppressed for 24h on "Baad me") or full-screen
/// blocking force-update overlay with in-app APK download & progress bar.
class AppUpdatePrompt extends StatefulWidget {
  /// Creates an [AppUpdatePrompt].
  const AppUpdatePrompt({
    super.key,
    required this.config,
    required this.isForced,
    this.updater,
    this.onDismissOptional,
  });

  /// Config loaded from `public.app_config`.
  final AppUpdateConfig config;

  /// When `true`, renders as an un-dismissible blocking full-screen update view.
  final bool isForced;

  /// Optional updater override for testing.
  final InAppUpdater? updater;

  /// Called when the user taps "Baad me" in optional mode.
  final VoidCallback? onDismissOptional;

  static const String _kLastDismissedMsKey = 'app_update.last_dismissed_ms';
  static const String _kLastDismissedVersionKey =
      'app_update.last_dismissed_version';

  /// Returns `true` if the optional update popup should be shown today.
  static Future<bool> shouldShowOptional(String latestVersion) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastVersion = prefs.getString(_kLastDismissedVersionKey);
      final lastMs = prefs.getInt(_kLastDismissedMsKey) ?? 0;
      if (lastVersion == latestVersion && lastMs > 0) {
        final elapsed = DateTime.now().millisecondsSinceEpoch - lastMs;
        if (elapsed < const Duration(hours: 24).inMilliseconds) {
          return false;
        }
      }
    } catch (_) {}
    return true;
  }

  /// Records that the user dismissed the optional popup for 24 hours.
  static Future<void> recordDismissed(String latestVersion) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kLastDismissedVersionKey, latestVersion);
      await prefs.setInt(
        _kLastDismissedMsKey,
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {}
  }

  @override
  State<AppUpdatePrompt> createState() => _AppUpdatePromptState();
}

enum _UpdatePhase { idle, downloading, readyToInstall, needsPermission, error }

class _AppUpdatePromptState extends State<AppUpdatePrompt>
    with WidgetsBindingObserver {
  late final InAppUpdater _updater;
  _UpdatePhase _phase = _UpdatePhase.idle;
  int _receivedBytes = 0;
  int _totalBytes = -1;
  String? _downloadedPath;
  String? _errorText;
  bool _pendingInstallAfterPermission = false;
  bool _checkingResumeInstall = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updater = widget.updater ?? InAppUpdater();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _downloadedPath != null &&
        (_pendingInstallAfterPermission ||
            _phase == _UpdatePhase.needsPermission)) {
      _checkPermissionAndInstallOnResume();
    }
  }

  Future<void> _checkPermissionAndInstallOnResume() async {
    if (_checkingResumeInstall) return;
    final path = _downloadedPath;
    if (path == null) return;
    _checkingResumeInstall = true;
    try {
      // Android can take a few hundred ms after returning from Settings
      // before canRequestPackageInstalls() reflects the new toggle state.
      var allowed = await _updater.canInstallPackages();
      const delays = <Duration>[
        Duration(milliseconds: 400),
        Duration(milliseconds: 800),
      ];
      for (final delay in delays) {
        if (allowed || !mounted) break;
        await Future<void>.delayed(delay);
        if (!mounted) return;
        allowed = await _updater.canInstallPackages();
      }
      if (!mounted) return;
      if (allowed) {
        _pendingInstallAfterPermission = false;
        await _launchInstall(fromResume: true);
      } else {
        // Keep downloaded APK and permission flag intact without bouncing
        // the user back into Settings unexpectedly.
        setState(() {
          _phase = _UpdatePhase.needsPermission;
          _pendingInstallAfterPermission = true;
        });
      }
    } finally {
      _checkingResumeInstall = false;
    }
  }

  String _formatMb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  Future<void> _startUpdate() async {
    final apkUrl = widget.config.effectiveApkUrl;
    final canInAppDownload =
        !kIsWeb && Platform.isAndroid && apkUrl.isNotEmpty;

    if (!canInAppDownload) {
      final fallback = widget.config.updateUrl.isNotEmpty
          ? widget.config.updateUrl
          : apkUrl;
      if (fallback.isNotEmpty) {
        await SafeUrlLauncher.openHttpsUrl(context, fallback);
      }
      return;
    }

    setState(() {
      _phase = _UpdatePhase.downloading;
      _receivedBytes = 0;
      _totalBytes = -1;
      _errorText = null;
    });

    try {
      final file = await _updater.downloadApk(
        url: apkUrl,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _downloadedPath = file.path;
        _phase = _UpdatePhase.readyToInstall;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _errorText = 'Download fail ho gaya. Internet check karke dobara try karo.';
      });
    }
  }

  Future<void> _launchInstall({bool fromResume = false}) async {
    final path = _downloadedPath;
    if (path == null) return;
    final allowed = await _updater.canInstallPackages();
    if (!allowed) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.needsPermission;
        _pendingInstallAfterPermission = true;
      });
      if (!fromResume) {
        await _updater.openInstallPermissionSettings();
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _pendingInstallAfterPermission = false;
      _phase = _UpdatePhase.readyToInstall;
      _errorText = null;
    });
    try {
      await _updater.installApk(path);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _errorText = 'Installer open nahi ho paya. Dobara try karo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final progress = _totalBytes > 0
        ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0)
        : null;
    final percentLabel =
        progress != null ? '${(progress * 100).round()}%' : '...';
    final sizeLabel = _totalBytes > 0
        ? '$percentLabel — ${_formatMb(_receivedBytes)} MB / ${_formatMb(_totalBytes)} MB'
        : '${_formatMb(_receivedBytes)} MB downloaded';

    final card = Material(
      color: theme.brightness == Brightness.dark
          ? const Color(0xFF101116)
          : Colors.white,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.system_update_rounded,
                  color: scheme.secondary,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.isForced ? 'Update required' : 'Update available',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              widget.config.updateMessage,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            if (_phase == _UpdatePhase.downloading) ...[
              const SizedBox(height: 18),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(value: progress, minHeight: 7),
              ),
              const SizedBox(height: 8),
              Text(
                sizeLabel,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ] else if (_phase == _UpdatePhase.needsPermission) ...[
              const SizedBox(height: 14),
              Text(
                'Settings me "Allow from this source" ON karke wapas aao, install apne aap start ho jayega.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.secondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ] else if (_phase == _UpdatePhase.error && _errorText != null) ...[
              const SizedBox(height: 14),
              Text(
                _errorText!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (!widget.isForced && _phase != _UpdatePhase.downloading)
                  TextButton(
                    onPressed: () async {
                      await AppUpdatePrompt.recordDismissed(
                        widget.config.latestVersion,
                      );
                      if (widget.onDismissOptional != null) {
                        widget.onDismissOptional!();
                      } else if (context.mounted) {
                        Navigator.of(context).pop();
                      }
                    },
                    child: const Text('Baad me'),
                  ),
                const SizedBox(width: 8),
                if (_phase == _UpdatePhase.readyToInstall ||
                    _phase == _UpdatePhase.needsPermission)
                  FilledButton(
                    onPressed: _launchInstall,
                    child: const Text('Install karo'),
                  )
                else if (_phase == _UpdatePhase.error)
                  FilledButton(
                    onPressed: _startUpdate,
                    child: const Text('Dobara try karo'),
                  )
                else if (_phase != _UpdatePhase.downloading)
                  FilledButton(
                    onPressed: _startUpdate,
                    child: Text(widget.isForced ? 'Update karo' : 'Update'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );

    if (!widget.isForced) {
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: card,
      );
    }

    return PopScope(
      canPop: false,
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.92),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: card,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
