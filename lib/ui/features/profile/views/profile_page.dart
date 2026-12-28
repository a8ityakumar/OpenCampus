import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/utils/app_error_mapper.dart';
import '../../../../data/repositories/account_repository.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/chat_repository.dart';
import '../../../../data/repositories/feed_repository.dart';
import '../../../../data/repositories/profile_repository.dart';
import '../../../../domain/models/app_profile.dart';
import '../../../../domain/models/post.dart';
import '../../../core/utils/post_actions_helper.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/frosted_glass.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../auth/views/account_switcher_sheet.dart';
import '../../auth/views/auth_sheet.dart';
import '../../feed/view_models/feed_view_model.dart';
import '../../feed/views/post_card.dart';
import '../../feed/views/post_detail_sheet.dart';
import '../../settings/views/settings_page.dart';
import '../view_models/profile_view_model.dart';
import 'admin_console_sheet.dart';
import 'author_profile_page.dart';
import 'edit_profile_sheet.dart';
import 'profile_header_widgets.dart';

/// Minimal Frosted Glass Space screen displaying member identity, follow stats,
/// and original segmented views for Uploads, Files & Media, and Saved bookmarks.
class ProfilePage extends StatefulWidget {
  /// Creates a [ProfilePage].
  const ProfilePage({
    super.key,
    required this.authRepository,
    required this.profileRepository,
    required this.feedRepository,
    required this.feedViewModel,
    this.chatRepository,
    this.accountRepository,
  });

  /// Repository handling sign-out and current user identity.
  final AuthRepository authRepository;

  /// Repository handling profile persistence and follow lists.
  final ProfileRepository profileRepository;

  /// Repository handling authored and bookmarked posts.
  final FeedRepository feedRepository;

  /// Shared feed view model for syncing likes, bookmarks, and deletions.
  final FeedViewModel feedViewModel;

  /// Optional repository forwarded to author profiles for direct messages.
  final ChatRepository? chatRepository;

  /// Optional multi-account switcher repository.
  final AccountRepository? accountRepository;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late final ProfileViewModel _viewModel;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    _viewModel = ProfileViewModel(
      authRepository: widget.authRepository,
      profileRepository: widget.profileRepository,
      feedRepository: widget.feedRepository,
    )..load();
    _authSub = widget.authRepository.authChanges.listen((_) {
      _viewModel.load();
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _viewModel.dispose();
    super.dispose();
  }

  Future<void> _handleSignOut() async {
    final userId = widget.authRepository.currentUser?.id;
    final accountRepo = widget.accountRepository;
    if (accountRepo != null && userId != null) {
      await accountRepo.removeAccount(userId);
      if (mounted) {
        await _viewModel.load();
        await widget.feedViewModel.refresh(silent: true);
        if (mounted &&
            !widget.authRepository.isSignedIn &&
            Navigator.of(context).canPop()) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      }
      return;
    }
    await _viewModel.signOut();
    if (mounted &&
        !widget.authRepository.isSignedIn &&
        Navigator.of(context).canPop()) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete account?'),
        content: const Text(
          'This permanently deletes your OpenCampus account, profile, and posts. This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete Account'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final userId = widget.authRepository.currentUser?.id;
    try {
      await _viewModel.deleteAccount();
      if (userId != null && widget.accountRepository != null) {
        await widget.accountRepository!.removeAccount(userId);
      }
      await widget.feedViewModel.refresh(silent: true);
      if (mounted &&
          !widget.authRepository.isSignedIn &&
          Navigator.of(context).canPop()) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppErrorMapper.friendly(
                error,
                fallback: 'Could not delete account right now.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _openAdminConsole() async {
    await AdminConsoleSheet.show(
      context,
      profileRepository: widget.profileRepository,
      onAccessUpdated: () {
        _viewModel.load();
        widget.feedViewModel.refresh(silent: true);
      },
    );
  }

  Future<void> _openSignIn() async {
    final signedIn = await AuthSheet.show(
      context,
      authRepository: widget.authRepository,
    );
    if (signedIn && mounted) {
      await _viewModel.load();
    }
  }

  Future<void> _shareProfile(AppProfile profile) async {
    final summary =
        '${profile.primaryLabel} (${profile.handleLabel}) on OpenCampus';
    await Clipboard.setData(ClipboardData(text: summary));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile handle copied to clipboard.')),
      );
    }
  }

  void _openFollowList({required bool followers}) {
    final userId = _viewModel.profile?.id;
    if (userId == null) return;
    FollowListSheet.show(
      context,
      title: followers ? 'Followers' : 'Following',
      totalCount:
          followers ? _viewModel.followerCount : _viewModel.followingCount,
      futureProfiles: followers
          ? widget.profileRepository.getFollowerProfiles(userId)
          : widget.profileRepository.getFollowingProfiles(userId),
      onSelectProfile: (member) {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AuthorProfilePage(
              author: member,
              feedRepository: widget.feedRepository,
              authRepository: widget.authRepository,
              feedViewModel: widget.feedViewModel,
              profileRepository: widget.profileRepository,
              chatRepository: widget.chatRepository,
              onEnsureSignedIn: () async => widget.authRepository.isSignedIn,
            ),
          ),
        );
      },
    );
  }

  Future<void> _openAccountSwitcher() async {
    final accountRepo = widget.accountRepository;
    if (accountRepo == null) return;
    final changed = await AccountSwitcherSheet.show(
      context,
      accountRepository: accountRepo,
      authRepository: widget.authRepository,
    );
    if (changed && mounted) {
      await Future.wait<void>(<Future<void>>[
        _viewModel.load(),
        widget.feedViewModel.refresh(silent: true),
      ]);
    }
  }

  Future<void> _handleBannerTap(AppProfile profile) async {
    await EditProfileSheet.pickOrManageBanner(
      context,
      viewModel: _viewModel,
      profile: profile,
      accountRepository: widget.accountRepository,
      feedViewModel: widget.feedViewModel,
    );
  }

  Future<void> _openSavedPostsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          builder: (sheetContext, scrollController) {
            return ListenableBuilder(
              listenable: _viewModel,
              builder: (sheetContext, _) {
                final theme = Theme.of(sheetContext);
                final saved = _viewModel.savedPosts;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Saved Posts',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: theme.colorScheme.outlineVariant,
                    ),
                    Expanded(
                      child: saved.isEmpty
                          ? const Center(
                              child: EmptyStateView(
                                icon: Icons.bookmark_border_rounded,
                                title: 'No saved posts yet',
                                subtitle:
                                    'Bookmark posts from the feed to keep them handy here.',
                              ),
                            )
                          : ListView.separated(
                              controller: scrollController,
                              padding: const EdgeInsets.only(bottom: 24),
                              itemCount: saved.length,
                              separatorBuilder: (_, __) => Divider(
                                height: 1,
                                thickness: 1,
                                color: theme.colorScheme.outlineVariant,
                              ),
                              itemBuilder: (context, index) =>
                                  _buildCard(context, saved[index]),
                            ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _openAccountMenu(AppProfile profile) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final ownerAccent = theme.brightness == Brightness.dark
            ? const Color(0xFFFAD15A)
            : const Color(0xFF704200);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.settings_outlined),
                  title: const Text('Settings'),
                  subtitle: const Text('Frosted glass, theme, privacy & account'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SettingsPage(
                          showOnlineStatus: _viewModel.showOnlineStatus,
                          onToggleOnlineStatus:
                              _viewModel.togglePresenceVisibility,
                          onEditProfile: _openEditProfile,
                          onSwitchAccount: widget.accountRepository != null
                              ? _openAccountSwitcher
                              : null,
                          onLogOut: _handleSignOut,
                          onDeleteAccount: _confirmDeleteAccount,
                        ),
                      ),
                    );
                  },
                ),
                const Divider(height: 8),
                ListTile(
                  leading: const Icon(Icons.bookmark_outline_rounded),
                  title: const Text('Saved Posts'),
                  trailing: Text(
                    '${_viewModel.savedPosts.length}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _openSavedPostsSheet();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.group_outlined),
                  title: const Text('Followers'),
                  trailing: Text(
                    '${_viewModel.followerCount}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _openFollowList(followers: true);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.person_add_alt_outlined),
                  title: const Text('Following'),
                  trailing: Text(
                    '${_viewModel.followingCount}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _openFollowList(followers: false);
                  },
                ),
                if (profile.isOwner)
                  ListTile(
                    leading: Icon(
                      Icons.admin_panel_settings_rounded,
                      color: ownerAccent,
                    ),
                    title: const Text('Owner Console'),
                    subtitle: const Text(
                      'Assign Admins & verify member profiles',
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _openAdminConsole();
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.ios_share_rounded),
                  title: const Text('Copy Profile Handle'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _shareProfile(profile);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openEditProfile() async {
    await EditProfileSheet.show(
      context,
      viewModel: _viewModel,
      accountRepository: widget.accountRepository,
      feedViewModel: widget.feedViewModel,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canPop = Navigator.of(context).canPop();
    final backButton = canPop
        ? FrostedGlassCircleButton(
            tooltip: 'Back',
            icon: Icons.arrow_back_ios_new_rounded,
            onPressed: () => Navigator.of(context).maybePop(),
          )
        : null;

    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        if (!_viewModel.isSignedIn) {
          return FrostedBackdrop(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              extendBodyBehindAppBar: true,
              appBar: FrostedGlassBar(
                centerTitle: canPop,
                leading: backButton,
                title: Semantics(
                  header: true,
                  child: Text(
                    'Space',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
              ),
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 110),
                    child: FrostedGlassSurface(
                      borderRadius: 24,
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.person_outline_rounded,
                              size: 30,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Semantics(
                            header: true,
                            child: Text(
                              'Your OpenCampus Space',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Sign in to manage your uploads, follow creators, and keep saved posts.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: _openSignIn,
                              child: const Text('Sign In / Create Account'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            ),
          );
        }

        final profile = _viewModel.profile ??
            const AppProfile(id: 'me', displayName: 'Member');
        final myPosts = _viewModel.myPosts;

        return FrostedBackdrop(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Stack(
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: RefreshIndicator(
                      onRefresh: _viewModel.load,
                      child: _viewModel.isLoading
                          ? const ProfileSkeletonView()
                          : MediaQuery.removePadding(
                              context: context,
                              removeTop: true,
                              child: NotificationListener<ScrollNotification>(
                                onNotification: (notification) {
                                  if (notification.metrics.pixels >=
                                      notification.metrics.maxScrollExtent -
                                          320) {
                                    _viewModel.loadMoreMyPosts();
                                  }
                                  return false;
                                },
                                child: ListView.builder(
                                key: const PageStorageKey<String>(
                                  'profile-posts-scroll',
                                ),
                                padding: const EdgeInsets.only(bottom: 120),
                                itemCount: myPosts.isEmpty
                                    ? 2
                                    : 1 +
                                        myPosts.length +
                                        (_viewModel.isLoadingMoreMyPosts
                                            ? 1
                                            : 0),
                                itemBuilder: (context, index) {
                                  if (index == 0) {
                                    return ProfileBannerHeader(
                                      profile: profile,
                                      followerCount: _viewModel.followerCount,
                                      followingCount: _viewModel.followingCount,
                                      isOwnProfile: true,
                                      bannerBusy: _viewModel.isSaving,
                                      presence: _viewModel.presence,
                                      onBannerTap: () =>
                                          _handleBannerTap(profile),
                                      onAvatarTap: _openEditProfile,
                                      onPrimaryAction: _openEditProfile,
                                      onTapFollowers: () =>
                                          _openFollowList(followers: true),
                                      onTapFollowing: () =>
                                          _openFollowList(followers: false),
                                    );
                                  }
                                  if (myPosts.isEmpty) {
                                    return const EmptyStateView(
                                      icon: Icons.collections_outlined,
                                      title: 'No posts yet',
                                      subtitle:
                                          'Tap + to share notes, photos, videos, or files.',
                                      padding: EdgeInsets.fromLTRB(
                                        24,
                                        36,
                                        24,
                                        24,
                                      ),
                                    );
                                  }
                                  final postIndex = index - 1;
                                  if (postIndex >= myPosts.length) {
                                    return const Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 20),
                                      child: Center(
                                        child: SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                  final card =
                                      _buildCard(context, myPosts[postIndex]);
                                  if (postIndex == 0) return card;
                                  return Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Divider(
                                        height: 1,
                                        thickness: 1,
                                        color: theme.colorScheme.outlineVariant,
                                      ),
                                      card,
                                    ],
                                  );
                                },
                              ),
                              ),
                            ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                          child: Row(
                            children: [
                              if (canPop)
                                FrostedGlassCircleButton(
                                  tooltip: 'Back',
                                  icon: Icons.arrow_back_ios_new_rounded,
                                  translucentOverlay: true,
                                  onPressed: () =>
                                      Navigator.of(context).maybePop(),
                                ),
                              const Spacer(),
                              FrostedGlassCircleButton(
                                tooltip: 'Account menu',
                                icon: Icons.more_vert_rounded,
                                translucentOverlay: true,
                                onPressed: () => _openAccountMenu(profile),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCard(BuildContext context, Post post) {
    final canModerate = widget.feedViewModel.currentUserIsStaff;
    return PostCard(
      post: post,
      flatTimeline: true,
      isOwner: widget.feedViewModel.currentUserId == post.authorId,
      canModerate: canModerate,
      onToggleLike: () async {
        final shouldLike = !post.isLikedByMe;
        _viewModel.updatePostOptimistic(
          post.copyWith(
            isLikedByMe: shouldLike,
            likeCount: (post.likeCount + (shouldLike ? 1 : -1)).clamp(0, 1000000),
          ),
        );
        await widget.feedViewModel.toggleLike(post);
      },
      onToggleBookmark: () async {
        final shouldBookmark = !post.isBookmarkedByMe;
        _viewModel.updatePostOptimistic(
          post.copyWith(isBookmarkedByMe: shouldBookmark),
        );
        await widget.feedViewModel.toggleBookmark(post);
      },
      onShare: () => PostActionsHelper.sharePost(context, post),
      onOpenAttachment: () => PostActionsHelper.openAttachment(context, post),
      onTogglePin: canModerate
          ? () async {
              _viewModel.updatePostOptimistic(
                post.copyWith(isPinned: !post.isPinned),
              );
              await widget.feedViewModel.togglePin(post);
            }
          : null,
      onDelete: () async {
        final ok = await PostActionsHelper.confirmDelete(context, post);
        if (!ok) return;
        _viewModel.removePostOptimistic(post.id);
        await widget.feedViewModel.deletePost(post);
      },
      onOpenComments: () => PostDetailSheet.show(
        context,
        post: post,
        feedRepository: widget.feedRepository,
        authRepository: widget.authRepository,
        canModerate: canModerate,
        onCommentCountDelta: (delta) {
          widget.feedViewModel.incrementCommentCount(post.id, delta);
          _viewModel.load();
        },
      ),
    );
  }
}
