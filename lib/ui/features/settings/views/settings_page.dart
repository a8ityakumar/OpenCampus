import 'package:flutter/material.dart';

import '../../../../core/config/app_settings_controller.dart';
import '../../../../core/config/app_version.dart';
import '../../../core/widgets/frosted_glass.dart';

/// Minimal OLED-black Settings screen controlling frosted glass effect,
/// blur intensity slider, theme mode, privacy, account actions, and app info.
class SettingsPage extends StatefulWidget {
  /// Creates a [SettingsPage].
  const SettingsPage({
    super.key,
    this.settingsController,
    this.showOnlineStatus,
    this.onToggleOnlineStatus,
    this.onEditProfile,
    this.onSwitchAccount,
    this.onLogOut,
    this.onDeleteAccount,
    this.appVersion = AppVersion.displayLabel,
  });

  /// Optional controller override (defaults to [AppSettingsController.instance]).
  final AppSettingsController? settingsController;

  /// Current online / last-seen visibility setting (when signed in).
  final bool? showOnlineStatus;

  /// Callback invoked when the user toggles online/last-seen visibility.
  final Future<bool> Function(bool value)? onToggleOnlineStatus;

  /// Callback to open profile editing.
  final VoidCallback? onEditProfile;

  /// Callback to open the multi-account switcher.
  final VoidCallback? onSwitchAccount;

  /// Callback to sign out of the current account.
  final VoidCallback? onLogOut;

  /// Callback to initiate permanent account deletion.
  final VoidCallback? onDeleteAccount;

  /// Displayed application version label.
  final String appVersion;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late bool _onlineStatus;
  bool _savingPresence = false;

  AppSettingsController get _settings =>
      widget.settingsController ?? AppSettingsController.instance;

  @override
  void initState() {
    super.initState();
    _onlineStatus = widget.showOnlineStatus ?? true;
  }

  Future<void> _handlePresenceChanged(bool value) async {
    final handler = widget.onToggleOnlineStatus;
    if (handler == null || _savingPresence) return;
    final previous = _onlineStatus;
    setState(() {
      _onlineStatus = value;
      _savingPresence = true;
    });
    final ok = await handler(value);
    if (!mounted) return;
    setState(() {
      if (!ok) _onlineStatus = previous;
      _savingPresence = false;
    });
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update presence setting.')),
      );
    }
  }

  String _intensityLabel(double intensity) {
    final pct = (intensity * 100).round();
    if (intensity <= 0.45) return '$pct% · Subtle';
    if (intensity <= 1.15) return '$pct% · Balanced';
    if (intensity <= 1.65) return '$pct% · Strong';
    return '$pct% · Max';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return FrostedBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: FrostedGlassBar(
          centerTitle: true,
          leading: FrostedGlassCircleButton(
            tooltip: 'Back',
            icon: Icons.arrow_back_ios_new_rounded,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Semantics(
            header: true,
            child: Text(
              'Settings',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
          ),
        ),
        body: ListenableBuilder(
          listenable: _settings,
          builder: (context, _) {
            final frostedEnabled = _settings.frostedEnabled;
            final intensity = _settings.frostedIntensity;

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                  children: [
                    _SectionLabel(label: 'APPEARANCE'),
                    const SizedBox(height: 8),
                    _FrostedPreviewCard(
                      frostedEnabled: frostedEnabled,
                      intensityLabel: frostedEnabled
                          ? _intensityLabel(intensity)
                          : 'Off (solid surfaces)',
                    ),
                    const SizedBox(height: 12),
                    _SettingsGroup(
                      isDark: isDark,
                      children: [
                        SwitchListTile(
                          secondary: const Icon(Icons.blur_on_rounded),
                          title: const Text('Frosted glass effect'),
                          subtitle: Text(
                            frostedEnabled
                                ? 'Real-time blur on dock, headers & sheets'
                                : 'Using solid opaque surfaces',
                          ),
                          value: frostedEnabled,
                          onChanged: _settings.setFrostedEnabled,
                        ),
                        const Divider(height: 1, indent: 16, endIndent: 16),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.tune_rounded,
                                    size: 20,
                                    color: frostedEnabled
                                        ? scheme.onSurface
                                        : scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Text(
                                      'Frosted intensity',
                                      style: theme.textTheme.bodyLarge?.copyWith(
                                        color: frostedEnabled
                                            ? scheme.onSurface
                                            : scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    frostedEnabled
                                        ? '${(intensity * 100).round()}%'
                                        : 'Off',
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              Slider(
                                value: intensity,
                                min: 0.25,
                                max: 2.0,
                                divisions: 7,
                                onChanged: frostedEnabled
                                    ? _settings.setFrostedIntensity
                                    : null,
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1, indent: 16, endIndent: 16),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Theme',
                                style: theme.textTheme.bodyLarge,
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: SegmentedButton<ThemeMode>(
                                  showSelectedIcon: false,
                                  segments: const <ButtonSegment<ThemeMode>>[
                                    ButtonSegment<ThemeMode>(
                                      value: ThemeMode.system,
                                      label: Text('System'),
                                    ),
                                    ButtonSegment<ThemeMode>(
                                      value: ThemeMode.dark,
                                      label: Text('Black'),
                                    ),
                                    ButtonSegment<ThemeMode>(
                                      value: ThemeMode.light,
                                      label: Text('Light'),
                                    ),
                                  ],
                                  selected: <ThemeMode>{_settings.themeMode},
                                  onSelectionChanged: (selection) {
                                    if (selection.isNotEmpty) {
                                      _settings.setThemeMode(selection.first);
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (widget.onToggleOnlineStatus != null) ...[
                      const SizedBox(height: 22),
                      const _SectionLabel(label: 'PRIVACY'),
                      const SizedBox(height: 8),
                      _SettingsGroup(
                        isDark: isDark,
                        children: [
                          SwitchListTile(
                            secondary: const Icon(Icons.visibility_outlined),
                            title: const Text('Show online & last seen'),
                            subtitle: const Text(
                              'Let people see when you are active in Chats',
                            ),
                            value: _onlineStatus,
                            onChanged: _savingPresence
                                ? null
                                : _handlePresenceChanged,
                          ),
                        ],
                      ),
                    ],
                    if (widget.onEditProfile != null ||
                        widget.onSwitchAccount != null ||
                        widget.onLogOut != null ||
                        widget.onDeleteAccount != null) ...[
                      const SizedBox(height: 22),
                      const _SectionLabel(label: 'ACCOUNT'),
                      const SizedBox(height: 8),
                      _SettingsGroup(
                        isDark: isDark,
                        children: [
                          if (widget.onEditProfile != null)
                            ListTile(
                              leading: const Icon(Icons.edit_outlined),
                              title: const Text('Edit Profile & Banner'),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () {
                                Navigator.of(context).maybePop();
                                widget.onEditProfile!();
                              },
                            ),
                          if (widget.onSwitchAccount != null) ...[
                            if (widget.onEditProfile != null)
                              const Divider(
                                height: 1,
                                indent: 16,
                                endIndent: 16,
                              ),
                            ListTile(
                              leading: const Icon(Icons.switch_account_outlined),
                              title: const Text('Switch / Add Account'),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () {
                                Navigator.of(context).maybePop();
                                widget.onSwitchAccount!();
                              },
                            ),
                          ],
                          if (widget.onLogOut != null) ...[
                            const Divider(height: 1, indent: 16, endIndent: 16),
                            ListTile(
                              leading: Icon(
                                Icons.logout_rounded,
                                color: scheme.error,
                              ),
                              title: Text(
                                'Log Out',
                                style: TextStyle(
                                  color: scheme.error,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onTap: () {
                                Navigator.of(context).maybePop();
                                widget.onLogOut!();
                              },
                            ),
                          ],
                          if (widget.onDeleteAccount != null) ...[
                            const Divider(height: 1, indent: 16, endIndent: 16),
                            ListTile(
                              leading: Icon(
                                Icons.delete_forever_outlined,
                                color: scheme.error,
                              ),
                              title: Text(
                                'Delete Account',
                                style: TextStyle(
                                  color: scheme.error,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: const Text(
                                'Permanently remove your account & data',
                              ),
                              onTap: () {
                                Navigator.of(context).maybePop();
                                widget.onDeleteAccount!();
                              },
                            ),
                          ],
                        ],
                      ),
                    ],
                    const SizedBox(height: 22),
                    const _SectionLabel(label: 'ABOUT'),
                    const SizedBox(height: 8),
                    _SettingsGroup(
                      isDark: isDark,
                      children: [
                        ListTile(
                          leading: const Icon(Icons.info_outline_rounded),
                          title: const Text('OpenCampus'),
                          trailing: Text(
                            widget.appVersion,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.0,
        ),
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({
    required this.isDark,
    required this.children,
  });

  final bool isDark;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isDark ? const Color(0xFF0C0D10) : Colors.white,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}

class _FrostedPreviewCard extends StatelessWidget {
  const _FrostedPreviewCard({
    required this.frostedEnabled,
    required this.intensityLabel,
  });

  final bool frostedEnabled;
  final String intensityLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: SizedBox(
        height: 112,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[
                    Color(0xFF1D4ED8),
                    Color(0xFF7C3AED),
                    Color(0xFF0EA5E9),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
            Positioned(
              left: 24,
              top: 16,
              child: Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.72),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Positioned(
              right: 22,
              bottom: 10,
              child: Container(
                width: 78,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: FrostedGlassSurface(
                  borderRadius: 16,
                  blurSigma: 16,
                  showShadow: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        frostedEnabled
                            ? Icons.auto_awesome_rounded
                            : Icons.layers_outlined,
                        size: 18,
                        color: theme.colorScheme.onSurface,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          'Glass preview · $intensityLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
