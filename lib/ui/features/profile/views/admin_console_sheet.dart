import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../data/repositories/profile_repository.dart';
import '../../../../domain/models/app_profile.dart';
import '../../../core/widgets/frosted_glass.dart';
import '../../../core/widgets/role_badge.dart';
import '../../../core/widgets/user_avatar.dart';

/// Exclusive Owner-only management console for promoting/demoting Admins
/// and granting verified profile badges across OpenCampus.
class AdminConsoleSheet extends StatefulWidget {
  /// Creates an [AdminConsoleSheet].
  const AdminConsoleSheet({
    super.key,
    required this.profileRepository,
    this.onAccessUpdated,
  });

  /// Repository supplying member lists and role updates.
  final ProfileRepository profileRepository;

  /// Invoked after any role or verification change succeeds.
  final VoidCallback? onAccessUpdated;

  /// Presents the Owner Console modal sheet.
  static Future<void> show(
    BuildContext context, {
    required ProfileRepository profileRepository,
    VoidCallback? onAccessUpdated,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FrostedGlassSheet(
        child: AdminConsoleSheet(
          profileRepository: profileRepository,
          onAccessUpdated: onAccessUpdated,
        ),
      ),
    );
  }

  @override
  State<AdminConsoleSheet> createState() => _AdminConsoleSheetState();
}

class _AdminConsoleSheetState extends State<AdminConsoleSheet> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _debouncedQuery = '';
  List<AppProfile> _profiles = const <AppProfile>[];
  final Set<String> _busyUserIds = <String>{};
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDirectory();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    final normalized = raw.trim().toLowerCase();
    if (normalized.isEmpty) {
      if (_debouncedQuery.isNotEmpty) {
        setState(() => _debouncedQuery = '');
      }
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || _debouncedQuery == normalized) return;
      setState(() => _debouncedQuery = normalized);
    });
  }

  Future<void> _loadDirectory() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final directory =
          await widget.profileRepository.getAllProfiles(limit: 200);
      if (mounted) {
        setState(() => _profiles = _sortProfiles(directory));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not load OpenCampus members directory.');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  List<AppProfile> _sortProfiles(List<AppProfile> items) {
    int rank(ProfileRole role) {
      switch (role) {
        case ProfileRole.owner:
          return 0;
        case ProfileRole.admin:
          return 1;
        case ProfileRole.member:
          return 2;
      }
    }

    final copy = List<AppProfile>.from(items);
    copy.sort((a, b) {
      final roleCmp = rank(a.role).compareTo(rank(b.role));
      if (roleCmp != 0) return roleCmp;
      if (a.isVerified != b.isVerified) return a.isVerified ? -1 : 1;
      return a.primaryLabel
          .toLowerCase()
          .compareTo(b.primaryLabel.toLowerCase());
    });
    return copy;
  }

  Future<void> _updateAccess(
    AppProfile member, {
    required ProfileRole role,
    required bool isVerified,
  }) async {
    if (member.isOwner || _busyUserIds.contains(member.id)) return;

    setState(() {
      _busyUserIds.add(member.id);
      _error = null;
    });

    try {
      final updated = await widget.profileRepository.setProfileAccess(
        targetUserId: member.id,
        role: role,
        isVerified: isVerified,
      );
      if (!mounted) return;
      setState(() {
        _profiles = _sortProfiles(
          _profiles
              .map((p) => p.id == updated.id ? updated : p)
              .toList(growable: false),
        );
      });
      widget.onAccessUpdated?.call();
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not update role. Try again shortly.');
      }
    } finally {
      if (mounted) {
        setState(() => _busyUserIds.remove(member.id));
      }
    }
  }

  List<AppProfile> _filteredProfiles() {
    final query = _debouncedQuery;
    if (query.isEmpty) return _profiles;
    return _profiles.where((profile) {
      final text = <String>[
        profile.displayName,
        profile.username ?? '',
        profile.campusTag,
        profile.role.label,
      ].join(' ').toLowerCase();
      return text.contains(query);
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardBg =
        isDark ? const Color(0xFF141418) : theme.colorScheme.surfaceContainerLow;
    final cardBorder = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : theme.colorScheme.outlineVariant;

    final filtered = _filteredProfiles();
    final adminCount = _profiles.where((p) => p.isAdmin).length;
    final verifiedCount = _profiles.where((p) => p.isVerified).length;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.55,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Owner Console',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Promote trusted Admins and grant Verified profile badges.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _StatPill(
                        label: '${_profiles.length} Members',
                        bg: cardBg,
                        border: cardBorder,
                      ),
                      _StatPill(
                        label: '$adminCount Admins',
                        bg: cardBg,
                        border: cardBorder,
                      ),
                      _StatPill(
                        label: '$verifiedCount Verified',
                        bg: cardBg,
                        border: cardBorder,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: 'Search by name, @username, or campus...',
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.errorContainer
                          .withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: theme.colorScheme.error.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      _error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            const Divider(height: 1),
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        semanticsLabel: 'Loading members directory',
                      ),
                    )
                  : filtered.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'No matching OpenCampus profiles found.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollController,
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, index) {
                            final member = filtered[index];
                            final isBusy = _busyUserIds.contains(member.id);
                            return _MemberAccessTile(
                              member: member,
                              isBusy: isBusy,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              onToggleAdmin: member.isOwner || isBusy
                                  ? null
                                  : () => _updateAccess(
                                        member,
                                        role: member.isAdmin
                                            ? ProfileRole.member
                                            : ProfileRole.admin,
                                        isVerified: member.isVerified,
                                      ),
                              onToggleVerified: member.isOwner || isBusy
                                  ? null
                                  : (value) => _updateAccess(
                                        member,
                                        role: member.role,
                                        isVerified: value,
                                      ),
                            );
                          },
                        ),
            ),
          ],
        );
      },
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.bg,
    required this.border,
  });

  final String label;
  final Color bg;
  final Color border;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }
}

class _MemberAccessTile extends StatelessWidget {
  const _MemberAccessTile({
    required this.member,
    required this.isBusy,
    required this.cardBg,
    required this.cardBorder,
    required this.onToggleAdmin,
    required this.onToggleVerified,
  });

  final AppProfile member;
  final bool isBusy;
  final Color cardBg;
  final Color cardBorder;
  final VoidCallback? onToggleAdmin;
  final ValueChanged<bool>? onToggleVerified;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              UserAvatar(
                name: member.primaryLabel,
                avatarUrl: member.avatarUrl,
                radius: 20,
                decorative: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          member.primaryLabel,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        RoleBadge(
                          profile: member,
                          compact: true,
                          showLabel: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      member.campusTag.trim().isNotEmpty
                          ? '${member.handleLabel} · ${member.campusTag.trim()}'
                          : member.handleLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (isBusy)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          if (!member.isOwner) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                _AccessToggleChip(
                  selected: member.isAdmin,
                  icon: member.isAdmin
                      ? Icons.verified_rounded
                      : Icons.shield_outlined,
                  label: member.isAdmin ? 'Admin' : 'Make Admin',
                  selectedBg: isDark
                      ? const Color(0xFF1F1603)
                      : const Color(0xFFFFF4D6),
                  selectedFg: isDark
                      ? const Color(0xFFFAD15A)
                      : const Color(0xFF704200),
                  onTap: onToggleAdmin,
                ),
                _AccessToggleChip(
                  selected: member.isVerified,
                  icon: member.isVerified
                      ? Icons.verified_rounded
                      : Icons.verified_outlined,
                  label: member.isVerified ? 'Verified' : 'Verify profile',
                  selectedBg: isDark
                      ? const Color(0xFF0A1F24)
                      : const Color(0xFFE0F2FE),
                  selectedFg: isDark
                      ? const Color(0xFF60B5FF)
                      : const Color(0xFF0052A8),
                  onTap: onToggleVerified == null
                      ? null
                      : () => onToggleVerified!(!member.isVerified),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AccessToggleChip extends StatelessWidget {
  const _AccessToggleChip({
    required this.selected,
    required this.icon,
    required this.label,
    required this.selectedBg,
    required this.selectedFg,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String label;
  final Color selectedBg;
  final Color selectedFg;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = selected ? selectedBg : theme.colorScheme.surfaceContainerHigh;
    final fg = selected ? selectedFg : theme.colorScheme.onSurface;
    final borderColor = selected
        ? selectedFg.withValues(alpha: 0.5)
        : theme.colorScheme.outlineVariant;

    return Semantics(
      button: true,
      toggled: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Ink(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 17, color: fg),
                  const SizedBox(width: 7),
                  Text(
                    label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: fg,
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
