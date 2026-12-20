import 'package:flutter/material.dart';

import '../../../../domain/models/app_profile.dart';
import '../../../../domain/models/media_kind.dart';
import '../../../../domain/models/post.dart';
import '../../../../domain/models/user_presence.dart';
import '../../../core/utils/count_formatter.dart';
import '../../../../core/utils/safe_url_launcher.dart';
import '../../../../core/utils/media_url_helper.dart';
import '../../../core/widgets/frosted_glass.dart';
import '../../../core/widgets/role_badge.dart';
import '../../../core/widgets/user_avatar.dart';

Future<void> _openProfileWebsite(BuildContext context, String rawUrl) async {
  await SafeUrlLauncher.openHttpsUrl(
    context,
    rawUrl,
    allowImplicitHttps: true,
  );
}

/// Editorial banner profile header modeled after the OpenCampus Accounts mockup:
/// rounded cover banner, overlapping right-aligned circular DP, Name + details + bio,
/// pill Edit/Follow button paired with compact Followers/Following stats, and a hairline divider.
class ProfileBannerHeader extends StatelessWidget {
  /// Creates a [ProfileBannerHeader].
  const ProfileBannerHeader({
    super.key,
    required this.profile,
    required this.followerCount,
    required this.followingCount,
    required this.isOwnProfile,
    this.isFollowing = false,
    this.followBusy = false,
    this.bannerBusy = false,
    this.presence,
    this.onBannerTap,
    this.onAvatarTap,
    this.onPrimaryAction,
    this.onMessageTap,
    this.onTapFollowers,
    this.onTapFollowing,
  });

  /// Member profile displayed in the header.
  final AppProfile profile;

  /// Total followers count.
  final int followerCount;

  /// Total following count.
  final int followingCount;

  /// Whether the signed-in user owns this profile.
  final bool isOwnProfile;

  /// Whether the signed-in viewer follows this member.
  final bool isFollowing;

  /// Whether a follow toggle request is currently running.
  final bool followBusy;

  /// Whether a banner upload/removal is currently running.
  final bool bannerBusy;

  /// Optional online / last-seen presence for this profile.
  final UserPresence? presence;

  /// Called when tapping the banner (or its top-right corner button).
  final VoidCallback? onBannerTap;

  /// Called when tapping the circular profile avatar.
  final VoidCallback? onAvatarTap;

  /// Called when tapping `Edit` (own profile) or `Follow`/`Following` (other profile).
  final VoidCallback? onPrimaryAction;

  /// Called when tapping `Message` on another member's profile.
  final VoidCallback? onMessageTap;

  /// Called when the owner taps the Followers count.
  final VoidCallback? onTapFollowers;

  /// Called when the owner taps the Following count.
  final VoidCallback? onTapFollowing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final hasBanner = (profile.bannerUrl ?? '').trim().isNotEmpty;
    final topInset = MediaQuery.paddingOf(context).top;
    final showHandleSubline =
        (profile.username ?? '').trim().isNotEmpty &&
        profile.handleLabel != profile.primaryLabel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Semantics(
              button: onBannerTap != null,
              image: !isOwnProfile && hasBanner,
              label: onBannerTap != null
                  ? (hasBanner
                      ? 'Change profile banner'
                      : 'Add profile banner')
                  : 'Profile banner',
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: bannerBusy ? null : onBannerTap,
                  child: SizedBox(
                    height: 156 + topInset,
                    width: double.infinity,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (hasBanner)
                          Image.network(
                            MediaUrlHelper.thumbnailUrl(
                              profile.bannerUrl!.trim(),
                              width: 1080,
                            ),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                _BannerFallbackSurface(isDark: isDark),
                          )
                        else
                          _BannerFallbackSurface(isDark: isDark),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.28),
                                Colors.black.withValues(alpha: 0.04),
                                Colors.black.withValues(alpha: 0.42),
                              ],
                              stops: const <double>[0.0, 0.45, 1.0],
                            ),
                          ),
                        ),
                        if (isOwnProfile || hasBanner)
                          Positioned(
                            bottom: 10,
                            left: 16,
                            child: FrostedGlassSurface(
                              borderRadius: 12,
                              blurSigma: 12,
                              tintColor: const Color(0xFF0C0D10),
                              backgroundOpacity: 0.38,
                              showBorder: false,
                              showShadow: false,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: bannerBusy
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1.8,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.photo_library_outlined,
                                          size: 15,
                                          color: Colors.white,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          isOwnProfile
                                              ? (hasBanner
                                                  ? 'Banner'
                                                  : 'Add banner')
                                              : '1',
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 16,
              bottom: -46,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: theme.scaffoldBackgroundColor,
                      shape: BoxShape.circle,
                    ),
                    child: onAvatarTap != null
                        ? Semantics(
                            button: true,
                            label: 'Change profile photo',
                            child: Material(
                              type: MaterialType.circle,
                              color: Colors.transparent,
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: onAvatarTap,
                                child: UserAvatar(
                                  name: profile.primaryLabel,
                                  avatarUrl: profile.avatarUrl,
                                  radius: 46,
                                  decorative: true,
                                ),
                              ),
                            ),
                          )
                        : UserAvatar(
                            name: profile.primaryLabel,
                            avatarUrl: profile.avatarUrl,
                            radius: 46,
                          ),
                  ),
                  if (presence != null && presence!.isOnlineAt())
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: const Color(0xFF22C55E),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.scaffoldBackgroundColor,
                            width: 2.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Padding(
                  padding: const EdgeInsets.only(right: 112),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          profile.primaryLabel,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                      if (showHandleSubline) ...[
                        const SizedBox(height: 2),
                        Text(
                          profile.handleLabel,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 14.5,
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      if (presence != null &&
                          presence!.showPresence &&
                          presence!.formatStatus().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (presence!.isOnlineAt()) ...[
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF22C55E),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Flexible(
                              child: Text(
                                presence!.formatStatus(),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: presence!.isOnlineAt()
                                      ? const Color(0xFF22C55E)
                                      : scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (profile.bio.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  profile.bio.trim(),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
              ],
              if (profile.campusTag.trim().isNotEmpty ||
                  profile.websiteUrl.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (profile.campusTag.trim().isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 15,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            profile.campusTag.trim(),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    if (profile.websiteUrl.trim().isNotEmpty)
                      Semantics(
                        link: true,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () =>
                              _openProfileWebsite(context, profile.websiteUrl),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.link_rounded,
                                  size: 15,
                                  color: scheme.secondary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  profile.websiteUrl.trim(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.secondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  _InlineStatText(
                    value: CountFormatter.compact(followingCount),
                    label: 'Following',
                    onTap: onTapFollowing,
                  ),
                  const SizedBox(width: 16),
                  _InlineStatText(
                    value: CountFormatter.compact(followerCount),
                    label: followerCount == 1 ? 'Follower' : 'Followers',
                    onTap: onTapFollowers,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  if (isOwnProfile) ...[
                    Expanded(
                      child: Semantics(
                        button: true,
                        excludeSemantics: true,
                        label: 'Edit',
                        child: FrostedGlassSurface(
                          borderRadius: 999,
                          blurSigma: 14,
                          tintColor: isDark
                              ? const Color(0xFF1B1C22)
                              : Colors.white,
                          showShadow: false,
                          onTap: onPrimaryAction,
                          child: SizedBox(
                            height: 48,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.edit_outlined,
                                  size: 17,
                                  color: isDark
                                      ? Colors.white
                                      : scheme.onSurface,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Edit profile',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? Colors.white
                                        : scheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ] else ...[
                    Expanded(
                      child: isFollowing
                          ? Semantics(
                              button: true,
                              excludeSemantics: true,
                              label: 'Following',
                              child: FrostedGlassSurface(
                                borderRadius: 999,
                                blurSigma: 14,
                                tintColor: isDark
                                    ? const Color(0xFF1B1C22)
                                    : Colors.white,
                                showShadow: false,
                                onTap: followBusy ? null : onPrimaryAction,
                                child: SizedBox(
                                  height: 48,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.check_rounded,
                                        size: 18,
                                        color: scheme.onSurface,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Following',
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: scheme.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : FilledButton.icon(
                              onPressed: followBusy ? null : onPrimaryAction,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(48, 48),
                                shape: const StadiumBorder(),
                                textStyle: theme.textTheme.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              icon: const Icon(
                                Icons.person_add_outlined,
                                size: 18,
                              ),
                              label: const Text('Follow'),
                            ),
                    ),
                    if (onMessageTap != null) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Semantics(
                          button: true,
                          excludeSemantics: true,
                          label: 'Message',
                          child: FrostedGlassSurface(
                            borderRadius: 999,
                            blurSigma: 14,
                            tintColor: isDark
                                ? const Color(0xFF1B1C22)
                                : Colors.white,
                            showShadow: false,
                            onTap: onMessageTap,
                            child: SizedBox(
                              height: 48,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    size: 17,
                                    color: isDark
                                        ? Colors.white
                                        : scheme.onSurface,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Message',
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? Colors.white
                                          : scheme.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
              const SizedBox(height: 16),
              Divider(
                height: 1,
                thickness: 1,
                color: scheme.outlineVariant,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BannerFallbackSurface extends StatelessWidget {
  const _BannerFallbackSurface({required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const <Color>[Color(0xFF1A1B22), Color(0xFF0C0C10)]
              : const <Color>[Color(0xFFECEFF6), Color(0xFFDCE2EF)],
        ),
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.07),
          ),
        ),
      ),
    );
  }
}

class _InlineStatText extends StatelessWidget {
  const _InlineStatText({
    required this.value,
    required this.label,
    this.onTap,
  });

  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    if (onTap == null) return content;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Center(widthFactor: 1, child: content),
      ),
    );
  }
}

class _CompactFollowStat extends StatelessWidget {
  const _CompactFollowStat({
    required this.value,
    required this.label,
    this.onTap,
  });

  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 52, minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              value,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );

    if (onTap == null) return content;

    return Semantics(
      button: true,
      excludeSemantics: true,
      label: '$value $label',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: content,
        ),
      ),
    );
  }
}

/// Minimal frosted-glass hero card for a member's Space or public profile.
class CampusProfileHeroCard extends StatelessWidget {
  /// Creates a [CampusProfileHeroCard].
  const CampusProfileHeroCard({
    super.key,
    required this.profile,
    required this.postCount,
    required this.followerCount,
    required this.followingCount,
    required this.isOwnProfile,
    this.isFollowing = false,
    this.followBusy = false,
    this.onTapFollowers,
    this.onTapFollowing,
    this.onPrimaryAction,
    this.onSecondaryAction,
  });

  /// Member profile displayed inside the card.
  final AppProfile profile;

  /// Total uploaded posts count.
  final int postCount;

  /// Total followers count.
  final int followerCount;

  /// Total following count.
  final int followingCount;

  /// Whether the signed-in user owns this profile.
  final bool isOwnProfile;

  /// Whether the signed-in user currently follows this member.
  final bool isFollowing;

  /// Whether a follow toggle request is in flight.
  final bool followBusy;

  /// Called when the followers tile is tapped.
  final VoidCallback? onTapFollowers;

  /// Called when the following tile is tapped.
  final VoidCallback? onTapFollowing;

  /// Called when the first action pill (`Edit Profile` or `Follow`) is tapped.
  final VoidCallback? onPrimaryAction;

  /// Called when the second action pill (`Share` or `Message`) is tapped.
  final VoidCallback? onSecondaryAction;

  Future<void> _openWebsite(BuildContext context, String rawUrl) =>
      _openProfileWebsite(context, rawUrl);

  static String _formatStatCount(int count) => CountFormatter.compact(count);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final subtlePillBg = isDark
        ? Colors.white.withValues(alpha: 0.055)
        : Colors.black.withValues(alpha: 0.045);
    final subtlePillBorder = isDark
        ? Colors.white.withValues(alpha: 0.11)
        : Colors.black.withValues(alpha: 0.09);

    final showSeparateHandle = profile.username != null &&
        profile.username!.trim().isNotEmpty &&
        profile.displayName.trim().isNotEmpty;

    return FrostedGlassSurface(
      borderRadius: 24,
      blurSigma: 16,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: subtlePillBorder,
                    width: 1.5,
                  ),
                ),
                child: UserAvatar(
                  name: profile.primaryLabel,
                  avatarUrl: profile.avatarUrl,
                  radius: 34,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            profile.primaryLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                            ),
                          ),
                          RoleBadge(profile: profile),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (showSeparateHandle)
                          Text(
                            profile.handleLabel,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (profile.campusTag.trim().isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: subtlePillBg,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: subtlePillBorder),
                            ),
                            child: Text(
                              profile.campusTag.trim(),
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (profile.bio.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              profile.bio.trim(),
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.42),
            ),
          ],
          if (profile.websiteUrl.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Semantics(
              link: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _openWebsite(context, profile.websiteUrl),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.link_rounded,
                        size: 16,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          profile.websiteUrl.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary,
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
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _GlassStatTile(
                  value: _formatStatCount(postCount),
                  label: postCount == 1 ? 'Upload' : 'Uploads',
                  background: subtlePillBg,
                  borderColor: subtlePillBorder,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _GlassStatTile(
                  value: _formatStatCount(followerCount),
                  label: followerCount == 1 ? 'Follower' : 'Followers',
                  background: subtlePillBg,
                  borderColor: subtlePillBorder,
                  onTap: onTapFollowers,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _GlassStatTile(
                  value: _formatStatCount(followingCount),
                  label: 'Following',
                  background: subtlePillBg,
                  borderColor: subtlePillBorder,
                  onTap: onTapFollowing,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (isOwnProfile)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onPrimaryAction,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      backgroundColor: subtlePillBg,
                      foregroundColor: theme.colorScheme.onSurface,
                      side: BorderSide(color: subtlePillBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      textStyle: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edit Profile'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onSecondaryAction,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      backgroundColor: subtlePillBg,
                      foregroundColor: theme.colorScheme.onSurface,
                      side: BorderSide(color: subtlePillBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      textStyle: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    icon: const Icon(Icons.ios_share_rounded, size: 18),
                    label: const Text('Share'),
                  ),
                ),
              ],
            )
          else
            SizedBox(
              width: double.infinity,
              child: isFollowing
                  ? OutlinedButton.icon(
                      onPressed: followBusy ? null : onPrimaryAction,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        backgroundColor: subtlePillBg,
                        foregroundColor: theme.colorScheme.onSurface,
                        side: BorderSide(color: subtlePillBorder),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        textStyle: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Following'),
                    )
                  : FilledButton.icon(
                      onPressed: followBusy ? null : onPrimaryAction,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        textStyle: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      icon: const Icon(Icons.person_add_outlined, size: 18),
                      label: const Text('Follow'),
                    ),
            ),
        ],
      ),
    );
  }
}

class _GlassStatTile extends StatelessWidget {
  const _GlassStatTile({
    required this.value,
    required this.label,
    required this.background,
    required this.borderColor,
    this.onTap,
  });

  final String value;
  final String label;
  final Color background;
  final Color borderColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inner = Container(
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return inner;

    return Semantics(
      button: true,
      excludeSemantics: true,
      label: '$value $label',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: inner,
        ),
      ),
    );
  }
}

/// Frosted segmented pill bar for switching Space/Profile sections cleanly.
class ProfileSegmentBar extends StatelessWidget {
  /// Creates a [ProfileSegmentBar].
  const ProfileSegmentBar({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelect,
  });

  /// Segment labels in order.
  final List<String> labels;

  /// Active segment index.
  final int selectedIndex;

  /// Called when a segment is tapped.
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeBg = theme.colorScheme.primary;
    final activeFg = theme.colorScheme.onPrimary;
    final inactiveFg = theme.colorScheme.onSurfaceVariant;

    return FrostedGlassSurface(
      borderRadius: 24,
      blurSigma: 14,
      showShadow: false,
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == selectedIndex,
                excludeSemantics: true,
                label: labels[i],
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => onSelect(i),
                    child: AnimatedContainer(
                      duration: frostedMotionDuration(
                        context,
                        const Duration(milliseconds: 220),
                      ),
                      curve: Curves.easeOutCubic,
                      constraints: const BoxConstraints(minHeight: 48),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: i == selectedIndex
                            ? activeBg
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        labels[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: i == selectedIndex ? activeFg : inactiveFg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Airy 2-column Frosted Glass card mosaic for browsing uploaded photos and files.
class MediaMosaicGrid extends StatelessWidget {
  /// Creates a [MediaMosaicGrid].
  const MediaMosaicGrid({
    super.key,
    required this.posts,
    required this.onTapPost,
  });

  /// Posts rendered inside the 2-column mosaic.
  final List<Post> posts;

  /// Called when a card is tapped.
  final ValueChanged<Post> onTapPost;

  IconData _iconFor(MediaKind kind) {
    switch (kind) {
      case MediaKind.image:
        return Icons.photo_outlined;
      case MediaKind.video:
        return Icons.play_circle_outline_rounded;
      case MediaKind.audio:
        return Icons.graphic_eq_rounded;
      case MediaKind.document:
        return Icons.description_outlined;
      case MediaKind.text:
        return Icons.notes_rounded;
      case MediaKind.other:
        return Icons.folder_open_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final badgeBg = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.06);

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: posts.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.05,
      ),
      itemBuilder: (context, index) {
        final post = posts[index];
        final imageUrls = post.imageUrls;
        final isImage = post.mediaKind == MediaKind.image && imageUrls.isNotEmpty;
        final videoThumb = MediaUrlHelper.videoThumbnailUrl(post, width: 720);
        final previewUrl = isImage
            ? MediaUrlHelper.thumbnailUrl(imageUrls.first, width: 720)
            : videoThumb;
        final title = (post.fileName != null && post.fileName!.trim().isNotEmpty)
            ? post.fileName!.trim()
            : (post.caption.trim().isNotEmpty
                ? post.caption.trim()
                : post.mediaKind.label);

        return Semantics(
          button: true,
          excludeSemantics: true,
          label: 'Open ${post.mediaKind.label}: $title',
          child: FrostedGlassSurface(
            borderRadius: 18,
            blurSigma: 14,
            showShadow: false,
            padding: EdgeInsets.zero,
            onTap: () => onTapPost(post),
            child: previewUrl != null
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        previewUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _FileMosaicBody(
                          icon: _iconFor(post.mediaKind),
                          title: title,
                          subtitle: post.mediaKind.label,
                          badgeBg: badgeBg,
                        ),
                      ),
                      if (isImage && imageUrls.length > 1)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: FrostedGlassSurface(
                            borderRadius: 10,
                            blurSigma: 10,
                            tintColor: const Color(0xFF0C0D10),
                            backgroundOpacity: 0.45,
                            showBorder: false,
                            showShadow: false,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.photo_library_outlined,
                                  size: 12,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '${imageUrls.length}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (videoThumb != null)
                        Center(
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.62),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),
                      Positioned(
                        left: 10,
                        right: 10,
                        bottom: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.58),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : _FileMosaicBody(
                    icon: _iconFor(post.mediaKind),
                    title: title,
                    subtitle: (post.formattedFileSize ?? '').isNotEmpty
                        ? '${post.mediaKind.label} • ${post.formattedFileSize}'
                        : post.mediaKind.label,
                    badgeBg: badgeBg,
                  ),
          ),
        );
      },
    );
  }
}

class _FileMosaicBody extends StatelessWidget {
  const _FileMosaicBody({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badgeBg,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color badgeBg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: badgeBg,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 20, color: theme.colorScheme.onSurface),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Modal bottom sheet displaying followers or following accounts with quick navigation.
class FollowListSheet extends StatelessWidget {
  /// Creates a [FollowListSheet].
  const FollowListSheet({
    super.key,
    required this.title,
    required this.futureProfiles,
    required this.onSelectProfile,
    this.totalCount,
  });

  /// Sheet title (`Followers` or `Following`).
  final String title;

  /// Future resolving the list of member profiles.
  final Future<List<AppProfile>> futureProfiles;

  /// Called when a member row is tapped.
  final ValueChanged<AppProfile> onSelectProfile;

  /// Optional formatted total counter shown alongside [title] (e.g. `10.9k`).
  final int? totalCount;

  /// Shows [FollowListSheet] modally.
  static Future<void> show(
    BuildContext context, {
    required String title,
    required Future<List<AppProfile>> futureProfiles,
    required ValueChanged<AppProfile> onSelectProfile,
    int? totalCount,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FrostedGlassSheet(
        child: FollowListSheet(
          title: title,
          futureProfiles: futureProfiles,
          onSelectProfile: onSelectProfile,
          totalCount: totalCount,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.58,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (totalCount != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      CountFormatter.compact(totalCount!),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: FutureBuilder<List<AppProfile>>(
              future: futureProfiles,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final profiles = snapshot.data ?? const <AppProfile>[];
                if (profiles.isEmpty) {
                  return Center(
                    child: Text(
                      'No members yet.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  itemCount: profiles.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 4),
                  itemBuilder: (context, index) {
                    final member = profiles[index];
                    return FrostedGlassSurface(
                      borderRadius: 16,
                      blurSigma: 12,
                      showShadow: false,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        onSelectProfile(member);
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Row(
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
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    member.primaryLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (member.username != null &&
                                      member.username!.trim().isNotEmpty)
                                    Text(
                                      '@${member.username}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (member.campusTag.trim().isNotEmpty)
                              Text(
                                member.campusTag.trim(),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
