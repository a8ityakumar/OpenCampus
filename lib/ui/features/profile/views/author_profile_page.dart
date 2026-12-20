import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/chat_repository.dart';
import '../../../../data/repositories/feed_repository.dart';
import '../../../../data/repositories/profile_repository.dart';
import '../../../../domain/models/app_profile.dart';
import '../../../../domain/models/post.dart';
import '../../../../domain/models/user_presence.dart';
import '../../../core/utils/post_actions_helper.dart';
import '../../../core/widgets/frosted_glass.dart';
import '../../chats/views/chat_thread_page.dart';
import '../../feed/view_models/feed_view_model.dart';
import '../../feed/views/post_card.dart';
import '../../feed/views/post_detail_sheet.dart';
import '../../settings/views/settings_page.dart';
import '../view_models/profile_view_model.dart';
import 'admin_console_sheet.dart';
import 'edit_profile_sheet.dart';
import 'profile_header_widgets.dart';

/// Minimal Frosted Glass member profile with Follow / Unfollow and segmented uploads.
class AuthorProfilePage extends StatefulWidget {
  /// Creates an [AuthorProfilePage].
  const AuthorProfilePage({
    super.key,
    required this.author,
    required this.feedRepository,
    required this.authRepository,
    required this.feedViewModel,
    required this.onEnsureSignedIn,
    this.profileRepository,
    this.chatRepository,
  });

  /// Profile of the member being viewed.
  final AppProfile author;

  /// Repository used to load comments.
  final FeedRepository feedRepository;

  /// Repository used for auth state.
  final AuthRepository authRepository;

  /// Shared feed view model supplying live post state and follow graph.
  final FeedViewModel feedViewModel;

  /// Prompts sign-in when needed for likes, bookmarks, or following.
  final Future<bool> Function() onEnsureSignedIn;

  /// Optional repository for live follower/following counts & member lookup.
  final ProfileRepository? profileRepository;

  /// Optional repository used to open direct message threads.
  final ChatRepository? chatRepository;

  @override
  State<AuthorProfilePage> createState() => _AuthorProfilePageState();
}

class _AuthorProfilePageState extends State<AuthorProfilePage> {
  AppProfile? _freshProfile;
  UserPresence? _presence;
  int _followerCount = 0;
  int _followingCount = 0;
  bool _followBusy = false;

  @override
  void initState() {
    super.initState();
    _loadSocialStats();
  }

  Future<void> _loadSocialStats() async {
    final repo = widget.profileRepository;
    if (repo == null) return;
    try {
      final results = await Future.wait<dynamic>(<Future<dynamic>>[
        repo.getProfile(widget.author.id),
        repo.getFollowCounts(widget.author.id),
      ]);
      UserPresence? presence;
      try {
        presence = await repo.getUserPresence(widget.author.id);
      } catch (_) {}
      if (!mounted) return;
      final counts = results[1] as ({int followers, int following});
      setState(() {
        _freshProfile = results[0] as AppProfile?;
        _followerCount = counts.followers;
        _followingCount = counts.following;
        _presence = presence;
      });
    } catch (_) {
      // Fall back smoothly to initial author snapshot if offline.
    }
  }

  Future<void> _handleToggleFollow() async {
    if (!await widget.onEnsureSignedIn() || !mounted) return;
    if (_followBusy) return;
    final wasFollowing = widget.feedViewModel.isFollowing(widget.author.id);
    setState(() {
      _followBusy = true;
      _followerCount =
          (_followerCount + (wasFollowing ? -1 : 1)).clamp(0, 1000000);
    });
    try {
      await widget.feedViewModel.toggleFollow(widget.author.id);
    } catch (_) {
      if (mounted) {
        setState(() {
          _followerCount =
              (_followerCount + (wasFollowing ? 1 : -1)).clamp(0, 1000000);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update follow status.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _followBusy = false);
      }
    }
  }

  void _openFollowList({required bool followers}) {
    if (widget.feedViewModel.currentUserId != widget.author.id) return;
    final repo = widget.profileRepository;
    if (repo == null) return;
    FollowListSheet.show(
      context,
      title: followers ? 'Followers' : 'Following',
      totalCount: followers ? _followerCount : _followingCount,
      futureProfiles: followers
          ? repo.getFollowerProfiles(widget.author.id)
          : repo.getFollowingProfiles(widget.author.id),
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
              onEnsureSignedIn: widget.onEnsureSignedIn,
            ),
          ),
        );
      },
    );
  }

  Future<void> _openEditProfile(AppProfile profile) async {
    final repo = widget.profileRepository;
    if (repo == null) return;
    final updated = await EditProfileSheet.show(
      context,
      authRepository: widget.authRepository,
      profileRepository: repo,
      feedRepository: widget.feedRepository,
      initialProfile: profile,
      feedViewModel: widget.feedViewModel,
    );
    if (updated != null && mounted) {
      setState(() => _freshProfile = updated);
    }
  }

  Future<void> _handleOwnBannerTap(AppProfile profile) async {
    final repo = widget.profileRepository;
    if (repo == null) return;
    final viewModel = ProfileViewModel(
      authRepository: widget.authRepository,
      profileRepository: repo,
      feedRepository: widget.feedRepository,
    );
    try {
      final updated = await EditProfileSheet.pickOrManageBanner(
        context,
        viewModel: viewModel,
        profile: profile,
        feedViewModel: widget.feedViewModel,
      );
      if (updated != null && mounted) {
        setState(() => _freshProfile = updated);
      }
    } finally {
      viewModel.dispose();
    }
  }

  Future<void> _openDirectMessage(AppProfile profile) async {
    final chatRepo = widget.chatRepository;
    if (chatRepo == null) return;
    if (!await widget.onEnsureSignedIn() || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatThreadPage(
          peer: profile,
          chatRepository: chatRepo,
          authRepository: widget.authRepository,
          profileRepository: widget.profileRepository,
          initialPresence: _presence,
        ),
      ),
    );
  }

  Future<void> _openProfileMenu(
    AppProfile profile, {
    required bool isOwnProfile,
    required bool isFollowing,
  }) async {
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
                if (isOwnProfile && widget.profileRepository != null) ...[
                  ListTile(
                    leading: const Icon(Icons.settings_outlined),
                    title: const Text('Settings'),
                    subtitle: const Text('Frosted glass, theme, privacy & account'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SettingsPage(
                            onEditProfile: () => _openEditProfile(profile),
                            onLogOut: () async {
                              await widget.authRepository.signOut();
                              if (mounted) Navigator.of(context).maybePop();
                            },
                          ),
                        ),
                      );
                    },
                  ),
                  const Divider(height: 8),
                  ListTile(
                    leading: const Icon(Icons.edit_outlined),
                    title: const Text('Edit Profile & Banner'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _openEditProfile(profile);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.group_outlined),
                    title: const Text('Followers'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _openFollowList(followers: true);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.person_add_alt_outlined),
                    title: const Text('Following'),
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
                        AdminConsoleSheet.show(
                          context,
                          profileRepository: widget.profileRepository!,
                          onAccessUpdated: () {
                            _loadSocialStats();
                            widget.feedViewModel.refresh(silent: true);
                          },
                        );
                      },
                    ),
                ] else ...[
                  if (widget.chatRepository != null)
                    ListTile(
                      leading: const Icon(Icons.chat_bubble_outline_rounded),
                      title: const Text('Message'),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        _openDirectMessage(profile);
                      },
                    ),
                  ListTile(
                    leading: Icon(
                      isFollowing
                          ? Icons.person_remove_outlined
                          : Icons.person_add_outlined,
                    ),
                    title: Text(isFollowing ? 'Unfollow' : 'Follow'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _handleToggleFollow();
                    },
                  ),
                ],
                ListTile(
                  leading: const Icon(Icons.ios_share_rounded),
                  title: const Text('Copy Profile Handle'),
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    await Clipboard.setData(
                      ClipboardData(
                        text:
                            '${profile.primaryLabel} (${profile.handleLabel}) on OpenCampus',
                      ),
                    );
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Profile handle copied to clipboard.'),
                        ),
                      );
                    }
                  },
                ),
                if (isOwnProfile) ...[
                  const Divider(height: 12),
                  ListTile(
                    leading: Icon(
                      Icons.logout_rounded,
                      color: theme.colorScheme.error,
                    ),
                    title: Text(
                      'Log Out',
                      style: TextStyle(
                        color: theme.colorScheme.error,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () async {
                      Navigator.of(sheetContext).pop();
                      await widget.authRepository.signOut();
                      if (mounted) {
                        Navigator.of(context)
                            .popUntil((route) => route.isFirst);
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = _freshProfile ?? widget.author;
    final isOwnProfile = widget.feedViewModel.currentUserId == profile.id;

    return ListenableBuilder(
      listenable: widget.feedViewModel,
      builder: (context, _) {
        final authorPosts = widget.feedViewModel.allPosts
            .where((post) => post.authorId == profile.id)
            .toList(growable: false);
        final isFollowing = widget.feedViewModel.isFollowing(profile.id);

        return FrostedBackdrop(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Stack(
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: RefreshIndicator(
                      onRefresh: () async {
                        await Future.wait<void>(<Future<void>>[
                          _loadSocialStats(),
                          widget.feedViewModel.refresh(silent: true),
                        ]);
                      },
                      child: MediaQuery.removePadding(
                        context: context,
                        removeTop: true,
                        child: ListView(
                          padding: const EdgeInsets.only(bottom: 36),
                          children: [
                            ProfileBannerHeader(
                              profile: profile,
                              followerCount: _followerCount,
                              followingCount: _followingCount,
                              isOwnProfile: isOwnProfile,
                              isFollowing: isFollowing,
                              followBusy: _followBusy,
                              presence: _presence,
                              onBannerTap: isOwnProfile &&
                                      widget.profileRepository != null
                                  ? () => _handleOwnBannerTap(profile)
                                  : null,
                              onAvatarTap: isOwnProfile &&
                                      widget.profileRepository != null
                                  ? () => _openEditProfile(profile)
                                  : null,
                              onTapFollowers: isOwnProfile &&
                                      widget.profileRepository != null
                                  ? () => _openFollowList(followers: true)
                                  : null,
                              onTapFollowing: isOwnProfile &&
                                      widget.profileRepository != null
                                  ? () => _openFollowList(followers: false)
                                  : null,
                              onPrimaryAction: isOwnProfile
                                  ? (widget.profileRepository != null
                                      ? () => _openEditProfile(profile)
                                      : null)
                                  : _handleToggleFollow,
                            ),
                            if (authorPosts.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(32),
                                child: Text(
                                  'No posts yet.',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              )
                            else ...[
                              for (var i = 0; i < authorPosts.length; i++) ...[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    thickness: 1,
                                    color: theme.colorScheme.outlineVariant,
                                  ),
                                _buildCard(context, authorPosts[i]),
                              ],
                            ],
                          ],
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
                                onPressed: () => _openProfileMenu(
                                  profile,
                                  isOwnProfile: isOwnProfile,
                                  isFollowing: isFollowing,
                                ),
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
        if (!await widget.onEnsureSignedIn()) return;
        await widget.feedViewModel.toggleLike(post);
      },
      onToggleBookmark: () async {
        if (!await widget.onEnsureSignedIn()) return;
        await widget.feedViewModel.toggleBookmark(post);
      },
      onShare: () => PostActionsHelper.sharePost(context, post),
      onOpenAttachment: () => PostActionsHelper.openAttachment(context, post),
      onTogglePin: canModerate
          ? () => widget.feedViewModel.togglePin(post)
          : null,
      onDelete: () async {
        final ok = await PostActionsHelper.confirmDelete(context, post);
        if (ok) await widget.feedViewModel.deletePost(post);
      },
      onOpenComments: () => PostDetailSheet.show(
        context,
        post: post,
        feedRepository: widget.feedRepository,
        authRepository: widget.authRepository,
        canModerate: canModerate,
        onCommentCountDelta: (delta) =>
            widget.feedViewModel.incrementCommentCount(post.id, delta),
      ),
    );
  }
}
