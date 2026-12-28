import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/chat_repository.dart';
import '../../../../data/repositories/feed_repository.dart';
import '../../../../data/repositories/profile_repository.dart';
import '../../../../domain/models/activity_notification.dart';
import '../../../../domain/models/app_profile.dart';
import '../../../../domain/models/media_kind.dart';
import '../../../../domain/models/post.dart';
import '../../../../core/utils/app_error_mapper.dart';
import '../../../core/utils/post_actions_helper.dart';
import '../../../core/widgets/frosted_glass.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/widgets/underline_tab_bar.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../chats/views/chat_thread_page.dart';
import '../../profile/views/author_profile_page.dart';
import '../view_models/feed_view_model.dart';
import 'post_card.dart';
import 'post_detail_sheet.dart';

enum _HomeTabKind {
  all('All', null),
  images('Images', MediaKind.image),
  documents('Documents', MediaKind.document),
  videos('Videos', MediaKind.video);

  const _HomeTabKind(this.label, this.mediaKind);

  final String label;
  final MediaKind? mediaKind;
}

/// Editorial pure-black Home feed styled after the OpenCampus prototype:
/// `OpenCampus` header with compact notifications heart + profile avatar,
/// `All | Images | Documents | Videos` underline tabs, inline quick-post strip,
/// and aligned timeline rows.
class FeedPage extends StatefulWidget {
  /// Creates a [FeedPage].
  const FeedPage({
    super.key,
    required this.viewModel,
    required this.feedRepository,
    required this.authRepository,
    required this.onEnsureSignedIn,
    this.profileRepository,
    this.chatRepository,
    this.onOpenProfileTab,
    this.onLongPressAccount,
    this.onCreateTap,
  });

  /// Shared view model holding feed state.
  final FeedViewModel viewModel;

  /// Repository supplying feed posts, likes, comments, and notifications.
  final FeedRepository feedRepository;

  /// Repository managing user authentication state.
  final AuthRepository authRepository;

  /// Ensures a session exists before protected interactions.
  final Future<bool> Function() onEnsureSignedIn;

  /// Optional repository forwarded to author profile screens for follow actions.
  final ProfileRepository? profileRepository;

  /// Optional repository forwarded to author profiles for direct messages.
  final ChatRepository? chatRepository;

  /// Navigates directly to the user's Space profile tab.
  final VoidCallback? onOpenProfileTab;

  /// Opens the multi-account switcher sheet on long-press of the top-right DP.
  final VoidCallback? onLongPressAccount;

  /// Opens the post/file creation composer.
  final VoidCallback? onCreateTap;

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  _HomeTabKind _selectedTab = _HomeTabKind.all;
  final ValueNotifier<double> _headerOffset = ValueNotifier<double>(0);
  double _lastScrollOffset = 0;
  double _maxHeaderHideOffset = 160;

  @override
  void dispose() {
    _headerOffset.dispose();
    super.dispose();
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final pixels = notification.metrics.pixels;
    final clamped = pixels < 0 ? 0.0 : pixels;
    final delta = clamped - _lastScrollOffset;
    _lastScrollOffset = clamped;

    if (clamped <= 0) {
      if (_headerOffset.value != 0) _headerOffset.value = 0;
      return false;
    }

    if (delta == 0) return false;
    final next = (_headerOffset.value - delta).clamp(-_maxHeaderHideOffset, 0.0);
    if (next != _headerOffset.value) {
      _headerOffset.value = next;
    }
    return false;
  }

  List<Post> _filteredPosts() {
    final kind = _selectedTab.mediaKind;
    if (kind == null) return widget.viewModel.allPosts;
    return widget.viewModel.allPosts
        .where((post) => post.mediaKind == kind)
        .toList(growable: false);
  }

  Future<void> _handleLike(Post post) async {
    if (!await widget.onEnsureSignedIn() || !mounted) return;
    try {
      await widget.viewModel.toggleLike(post);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppErrorMapper.friendly(error, fallback: 'Could not update like.'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _handleBookmark(Post post) async {
    if (!await widget.onEnsureSignedIn() || !mounted) return;
    try {
      await widget.viewModel.toggleBookmark(post);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppErrorMapper.friendly(
                error,
                fallback: 'Could not update saved state.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _confirmDelete(Post post) async {
    final confirmed = await PostActionsHelper.confirmDelete(context, post);
    if (confirmed && mounted) {
      try {
        await widget.viewModel.deletePost(post);
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppErrorMapper.friendly(
                  error,
                  fallback: 'Could not delete post.',
                ),
              ),
            ),
          );
        }
      }
    }
  }

  Future<void> _handleTogglePin(Post post) async {
    try {
      await widget.viewModel.togglePin(post);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppErrorMapper.friendly(
                error,
                fallback: 'Could not update pin state.',
              ),
            ),
          ),
        );
      }
    }
  }

  void _openAuthorProfile(AppProfile author) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AuthorProfilePage(
          author: author,
          feedRepository: widget.feedRepository,
          authRepository: widget.authRepository,
          feedViewModel: widget.viewModel,
          profileRepository: widget.profileRepository,
          chatRepository: widget.chatRepository,
          onEnsureSignedIn: widget.onEnsureSignedIn,
        ),
      ),
    );
  }

  Future<void> _openActivitySheet() async {
    if (!await widget.onEnsureSignedIn() || !mounted) return;
    await widget.viewModel.refresh(silent: true);
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return ListenableBuilder(
          listenable: widget.viewModel,
          builder: (sheetContext, _) {
            final notifications = widget.viewModel.notifications;

            return FrostedGlassSheet(
              child: SizedBox(
                height: MediaQuery.of(sheetContext).size.height * 0.76,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                'Notifications',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          if (widget.viewModel.hasUnreadNotifications)
                            TextButton(
                              onPressed:
                                  widget.viewModel.markAllNotificationsRead,
                              child: const Text('Mark all read'),
                            ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: _buildNotificationsList(
                        sheetContext,
                        theme,
                        notifications,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildNotificationsList(
    BuildContext sheetContext,
    ThemeData theme,
    List<ActivityNotification> items,
  ) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.notifications_none_rounded,
                size: 36,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 10),
              Text(
                'No notifications yet',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Likes, comments on your uploads, and new followers will show up here.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final showMore = widget.viewModel.hasMoreNotifications;
    final loadingMore = widget.viewModel.isLoadingMoreNotifications;

    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: items.length + (showMore ? 1 : 0),
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, index) {
        if (index == items.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Center(
              child: TextButton(
                onPressed: loadingMore
                    ? null
                    : widget.viewModel.loadMoreNotifications,
                child: loadingMore
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Show more'),
              ),
            ),
          );
        }
        final item = items[index];
        return _NotificationRow(
          item: item,
          onTap: () async {
            await widget.viewModel.markNotificationRead(item);
            if (!sheetContext.mounted) return;
            Navigator.of(sheetContext).pop();
            if (item.kind == ActivityKind.follow || item.postId == null) {
              _openAuthorProfile(item.actor);
              return;
            }
            var targetPost = widget.viewModel.allPosts.cast<Post?>().firstWhere(
                  (p) => p?.id == item.postId,
                  orElse: () => null,
                );
            targetPost ??= await widget.feedRepository.getPostById(item.postId!);
            if (!mounted) return;
            if (targetPost != null) {
              await PostDetailSheet.show(
                context,
                post: targetPost,
                feedRepository: widget.feedRepository,
                authRepository: widget.authRepository,
                canModerate: widget.viewModel.currentUserIsStaff,
                onCommentCountDelta: (delta) =>
                    widget.viewModel.incrementCommentCount(targetPost!.id, delta),
              );
            } else {
              _openAuthorProfile(item.actor);
            }
          },
        );
      },
    );
  }

  Widget _buildTimelinePost(Post post) {
    final canModerate = widget.viewModel.currentUserIsStaff;
    final isOwner = widget.viewModel.currentUserId == post.authorId;
    return PostCard(
      post: post,
      flatTimeline: true,
      isOwner: isOwner,
      canModerate: canModerate,
      isFollowing: widget.viewModel.isFollowing(post.authorId),
      onAuthorTap: () => _openAuthorProfile(post.author),
      onToggleLike: () => _handleLike(post),
      onToggleBookmark: () => _handleBookmark(post),
      onShare: () => PostActionsHelper.sharePost(context, post),
      onOpenAttachment: () => PostActionsHelper.openAttachment(context, post),
      onTogglePin: canModerate ? () => _handleTogglePin(post) : null,
      onDelete: () => _confirmDelete(post),
      onToggleFollow: !isOwner
          ? () async {
              if (!await widget.onEnsureSignedIn() || !mounted) return;
              await widget.viewModel.toggleFollow(post.authorId);
            }
          : null,
      onMessage: !isOwner && widget.chatRepository != null
          ? () async {
              if (!await widget.onEnsureSignedIn() || !mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ChatThreadPage(
                    peer: post.author,
                    chatRepository: widget.chatRepository!,
                    authRepository: widget.authRepository,
                    profileRepository: widget.profileRepository,
                  ),
                ),
              );
            }
          : null,
      onOpenComments: () => PostDetailSheet.show(
        context,
        post: post,
        feedRepository: widget.feedRepository,
        authRepository: widget.authRepository,
        canModerate: canModerate,
        onCommentCountDelta: (delta) =>
            widget.viewModel.incrementCommentCount(post.id, delta),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final userEmail = widget.authRepository.currentUser?.email;
    final avatarLabel = (userEmail != null && userEmail.trim().isNotEmpty)
        ? userEmail.trim()
        : 'A';

    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final posts = _filteredPosts();
        final unreadCount = widget.viewModel.unreadNotificationCount;
        final hasUnread = widget.viewModel.hasUnreadNotifications;
        final currentProfile = widget.viewModel.currentProfile;
        final accountAvatarName = currentProfile?.primaryLabel ?? avatarLabel;
        final accountAvatarUrl = currentProfile?.avatarUrl;

        final topInset = MediaQuery.paddingOf(context).top;
        final headerHeight = topInset + 107;
        _maxHeaderHideOffset = headerHeight + 16;

        return Scaffold(
          backgroundColor: isDark ? Colors.black : Colors.transparent,
          body: Stack(
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScrollNotification,
                    child: RefreshIndicator(
                      edgeOffset: headerHeight,
                      onRefresh: widget.viewModel.refresh,
                      child: _buildFeedBody(
                        context,
                        theme,
                        posts,
                        topPadding: headerHeight,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ValueListenableBuilder<double>(
                  valueListenable: _headerOffset,
                  builder: (context, offset, child) => IgnorePointer(
                    ignoring: offset <= -_maxHeaderHideOffset + 4,
                    child: Transform.translate(
                      offset: Offset(0, offset),
                      child: child,
                    ),
                  ),
                  child: FrostedGlassHeader(
                    showBottomBorder: false,
                    child: SafeArea(
                      bottom: false,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 640),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 6, 10, 0),
                                child: Row(
                                  children: [
                              Expanded(
                                child: Semantics(
                                  header: true,
                                  child: Text(
                                    'OpenCampus',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: -0.9,
                                      color: theme.colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                              ),
                              Tooltip(
                                message: 'Notifications & activity',
                                child: Semantics(
                                  button: true,
                                  excludeSemantics: true,
                                  label: 'Notifications & activity',
                                  child: Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      customBorder: const CircleBorder(),
                                      onTap: _openActivitySheet,
                                      child: SizedBox(
                                        width: 48,
                                        height: 48,
                                        child: Center(
                                          child: Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              Icon(
                                                Icons.favorite_border_rounded,
                                                size: 19,
                                                color: theme
                                                    .colorScheme.onSurface,
                                              ),
                                              if (unreadCount > 0)
                                                Positioned(
                                                  top: -6,
                                                  right: -8,
                                                  child: Container(
                                                    constraints:
                                                        const BoxConstraints(
                                                      minWidth: 17,
                                                      minHeight: 17,
                                                    ),
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 4,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                        0xFFFF4D4F,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        999,
                                                      ),
                                                      border: Border.all(
                                                        color: isDark
                                                            ? Colors.black
                                                            : theme
                                                                .scaffoldBackgroundColor,
                                                        width: 1.2,
                                                      ),
                                                    ),
                                                    alignment: Alignment.center,
                                                    child: Text(
                                                      unreadCount > 99
                                                          ? '99+'
                                                          : '$unreadCount',
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                                  ),
                                                )
                                              else if (hasUnread)
                                                Positioned(
                                                  top: -2,
                                                  right: -3,
                                                  child: Container(
                                                    width: 7,
                                                    height: 7,
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                        0xFFFF4D4F,
                                                      ),
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                        color: isDark
                                                            ? Colors.black
                                                            : theme
                                                                .scaffoldBackgroundColor,
                                                        width: 1.2,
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
                                ),
                              ),
                              const SizedBox(width: 2),
                              Semantics(
                                button: true,
                                excludeSemantics: true,
                                label: widget.viewModel.isSignedIn
                                    ? 'Open Space profile'
                                    : 'Sign in or open Space',
                                hint: widget.onLongPressAccount != null
                                    ? 'Long press to switch accounts'
                                    : null,
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    key: const Key('feed-account-dp-button'),
                                    customBorder: const CircleBorder(),
                                    onTap: widget.viewModel.isSignedIn
                                        ? widget.onOpenProfileTab
                                        : widget.onEnsureSignedIn,
                                    onLongPress:
                                        widget.onLongPressAccount == null
                                            ? null
                                            : () {
                                                HapticFeedback.mediumImpact();
                                                widget.onLongPressAccount!();
                                              },
                                    child: SizedBox(
                                      width: 48,
                                      height: 48,
                                      child: Center(
                                        child: UserAvatar(
                                          name: accountAvatarName,
                                          avatarUrl: accountAvatarUrl,
                                          radius: 16,
                                          decorative: true,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        _buildFilterTabs(),
                      ],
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
      },
    );
  }

  Widget _buildFilterTabs() {
    return UnderlineTabBar(
      showBottomBorder: false,
      labels: _HomeTabKind.values
          .map((tab) => tab.label)
          .toList(growable: false),
      selectedIndex: _selectedTab.index,
      onSelect: (index) => setState(() {
        _selectedTab = _HomeTabKind.values[index];
        _headerOffset.value = 0;
        _lastScrollOffset = 0;
      }),
    );
  }

  Widget _buildFeedFooter(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    final baseBg = isDark ? Colors.black : theme.scaffoldBackgroundColor;
    final subtleText = theme.colorScheme.onSurfaceVariant.withValues(
      alpha: isDark ? 0.68 : 0.78,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 34, 24, 120),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            baseBg.withValues(alpha: 0.0),
            baseBg.withValues(alpha: isDark ? 0.35 : 0.45),
            baseBg,
          ],
          stops: const <double>[0.0, 0.45, 1.0],
        ),
      ),
      child: Column(
        children: [
          Icon(
            Icons.check_rounded,
            size: 20,
            color: subtleText,
          ),
          const SizedBox(height: 8),
          Text(
            'You’re all caught up',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
              color: theme.colorScheme.onSurface.withValues(
                alpha: isDark ? 0.78 : 0.82,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Pull down to check for new posts.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: subtleText,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeedBody(
    BuildContext context,
    ThemeData theme,
    List<Post> posts, {
    required double topPadding,
  }) {
    if (widget.viewModel.isLoading && widget.viewModel.allPosts.isEmpty) {
      return FeedSkeletonList(topPadding: topPadding);
    }

    if (widget.viewModel.errorMessage != null &&
        widget.viewModel.allPosts.isEmpty) {
      return ListView(
        padding: EdgeInsets.fromLTRB(24, topPadding + 24, 24, 24),
        children: [
          const SizedBox(height: 80),
          Icon(
            Icons.cloud_off_rounded,
            size: 40,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              widget.viewModel.errorMessage!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: OutlinedButton(
              onPressed: widget.viewModel.refresh,
              child: const Text('Retry'),
            ),
          ),
        ],
      );
    }

    if (posts.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(24, topPadding + 32, 24, 120),
        children: [
          FrostedGlassSurface(
            borderRadius: 24,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
            child: Column(
              children: [
                Icon(
                  Icons.upload_file_rounded,
                  size: 40,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Semantics(
                  header: true,
                  child: Text(
                    'Nothing in ${_selectedTab.label} yet',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Tap + below to share notes, photos, PDFs, or videos.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (widget.onCreateTap != null) ...[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: widget.onCreateTap,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Create Post'),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      key: const PageStorageKey<String>('feed-posts-scroll'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(top: topPadding),
      itemCount: posts.length + 1,
      separatorBuilder: (_, index) => index == posts.length - 1
          ? const SizedBox.shrink()
          : const Divider(height: 1, thickness: 0.6),
      itemBuilder: (context, index) {
        if (index < posts.length) {
          return _buildTimelinePost(posts[index]);
        }
        return _buildFeedFooter(theme);
      },
    );
  }
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({
    required this.item,
    required this.onTap,
  });

  final ActivityNotification item;
  final VoidCallback onTap;

  String _formatAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';
    return DateFormat('MMM d').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    IconData badgeIcon;
    Color badgeColor;
    String actionText;

    switch (item.kind) {
      case ActivityKind.like:
        badgeIcon = Icons.favorite_rounded;
        badgeColor = const Color(0xFFE11D48);
        actionText = 'liked your post';
      case ActivityKind.comment:
        badgeIcon = Icons.chat_bubble_rounded;
        badgeColor = const Color(0xFF2563EB);
        actionText = item.commentBody != null && item.commentBody!.isNotEmpty
            ? 'commented: "${item.commentBody!}"'
            : 'commented on your post';
      case ActivityKind.follow:
        badgeIcon = Icons.person_add_alt_1_rounded;
        badgeColor = const Color(0xFF16A34A);
        actionText = 'started following you';
    }

    final isUnread = !item.isRead;
    return Material(
      color: isUnread
          ? theme.colorScheme.primary.withValues(alpha: 0.06)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    UserAvatar(
                      name: item.actor.primaryLabel,
                      avatarUrl: item.actor.avatarUrl,
                      radius: 21,
                      decorative: true,
                    ),
                    Positioned(
                      right: -3,
                      bottom: -2,
                      child: Container(
                        width: 19,
                        height: 19,
                        decoration: BoxDecoration(
                          color: badgeColor,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.scaffoldBackgroundColor,
                            width: 1.5,
                          ),
                        ),
                        child: Icon(
                          badgeIcon,
                          size: 11,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurface,
                          ),
                          children: [
                            TextSpan(
                              text: '${item.actor.handleLabel} ',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            TextSpan(
                              text: actionText,
                              style: TextStyle(
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            TextSpan(
                              text: ' · ${_formatAgo(item.createdAt)}',
                              style: TextStyle(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (item.postPreview != null &&
                          item.postPreview!.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          item.postPreview!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (isUnread) ...[
                  const SizedBox(width: 8),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
