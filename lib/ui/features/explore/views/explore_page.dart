import 'package:flutter/material.dart';

import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/chat_repository.dart';
import '../../../../data/repositories/feed_repository.dart';
import '../../../../data/repositories/profile_repository.dart';
import '../../../../domain/models/app_profile.dart';
import '../../../../domain/models/media_kind.dart';
import '../../../../domain/models/post.dart';
import '../../../core/utils/count_formatter.dart';
import '../../../../core/utils/media_url_helper.dart';
import '../../../../core/utils/search_keywords.dart';
import '../../../core/utils/post_actions_helper.dart';
import '../../../core/widgets/frosted_glass.dart';
import '../../../core/widgets/lazy_network_image.dart';
import '../../../core/widgets/role_badge.dart';
import '../../../core/widgets/underline_tab_bar.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../feed/view_models/feed_view_model.dart';
import '../../feed/views/post_card.dart';
import '../../feed/views/post_detail_sheet.dart';
import '../../profile/views/author_profile_page.dart';

enum _SearchTab {
  explore('Explore'),
  college('College'),
  accounts('Accounts'),
  posts('Posts');

  const _SearchTab(this.label);

  final String label;
}

/// Clean pitch-black Search & Discovery tab modeled after editorial X/Threads search:
/// back button + pill search bar, `Explore | College | Accounts | Posts` underline tabs,
/// campus highlights & trending topics, and aligned member/post results.
class ExplorePage extends StatefulWidget {
  /// Creates an [ExplorePage].
  const ExplorePage({
    super.key,
    required this.viewModel,
    required this.feedRepository,
    required this.authRepository,
    required this.onEnsureSignedIn,
    this.profileRepository,
    this.chatRepository,
    this.onBackPressed,
  });

  /// Shared feed view model powering search and post state.
  final FeedViewModel viewModel;

  /// Repository for post comments and detail actions.
  final FeedRepository feedRepository;

  /// Repository for auth checks.
  final AuthRepository authRepository;

  /// Prompts sign-in when a protected action is tapped.
  final Future<bool> Function() onEnsureSignedIn;

  /// Repository used to load member accounts and follow state.
  final ProfileRepository? profileRepository;

  /// Optional repository forwarded to author profiles for direct messages.
  final ChatRepository? chatRepository;

  /// Called when tapping the top-left `<` button with no active search text.
  final VoidCallback? onBackPressed;

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final _searchController = TextEditingController();
  _SearchTab _selectedTab = _SearchTab.explore;
  List<AppProfile> _directoryProfiles = const <AppProfile>[];
  bool _loadingProfiles = false;
  final ValueNotifier<double> _headerOffset = ValueNotifier<double>(0);
  double _lastScrollOffset = 0;
  double _maxHeaderHideOffset = 160;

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

  @override
  void initState() {
    super.initState();
    _loadDirectoryProfiles();
  }

  @override
  void dispose() {
    _headerOffset.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadDirectoryProfiles() async {
    final repo = widget.profileRepository;
    if (repo == null || _loadingProfiles) return;
    _loadingProfiles = true;
    try {
      final profiles = await repo.getAllProfiles(limit: 120);
      if (mounted) {
        setState(() => _directoryProfiles = profiles);
      }
    } catch (_) {
      // Keep fallback author profiles derived from loaded feed posts.
    } finally {
      _loadingProfiles = false;
    }
  }

  Future<void> _handleRefresh() async {
    await Future.wait<void>(<Future<void>>[
      widget.viewModel.refresh(),
      _loadDirectoryProfiles(),
    ]);
  }

  void _handleBackTap() {
    if (_searchController.text.isNotEmpty ||
        widget.viewModel.selectedCampusTag != null) {
      _searchController.clear();
      widget.viewModel.clearFilters();
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    if (_selectedTab != _SearchTab.explore) {
      setState(() => _selectedTab = _SearchTab.explore);
      return;
    }
    widget.onBackPressed?.call();
  }

  List<AppProfile> _mergedAccounts() {
    final byId = <String, AppProfile>{};
    for (final profile in _directoryProfiles) {
      byId[profile.id] = profile;
    }
    for (final profile in widget.viewModel.serverSearchProfiles) {
      byId[profile.id] = profile;
    }
    for (final post in widget.viewModel.allPosts) {
      byId.putIfAbsent(post.author.id, () => post.author);
    }

    final query = widget.viewModel.searchQuery.trim().toLowerCase();
    final keywords = SearchKeywords.tokenize(query);
    final scored = <({AppProfile profile, int score})>[];
    for (final profile in byId.values) {
      if (keywords.isEmpty) {
        scored.add((profile: profile, score: 1));
        continue;
      }
      final haystack = <String>[
        profile.displayName,
        profile.username ?? '',
        profile.campusTag,
        profile.bio,
      ].join(' ');
      final score = SearchKeywords.matchScore(
        rawQuery: query,
        keywords: keywords,
        haystack: haystack,
      );
      if (score > 0) {
        scored.add((profile: profile, score: score));
      }
    }

    scored.sort((a, b) {
      if (a.score != b.score) return b.score.compareTo(a.score);
      if (a.profile.isOwner != b.profile.isOwner) {
        return a.profile.isOwner ? -1 : 1;
      }
      if (a.profile.isStaff != b.profile.isStaff) {
        return a.profile.isStaff ? -1 : 1;
      }
      return a.profile.primaryLabel
          .toLowerCase()
          .compareTo(b.profile.primaryLabel.toLowerCase());
    });
    final items = scored.map((e) => e.profile).toList(growable: false);
    return query.isEmpty ? items.take(10).toList(growable: false) : items;
  }

  List<Post> _matchingPosts({String? collegeFilter}) {
    final query = widget.viewModel.searchQuery.trim().toLowerCase();
    final keywords = SearchKeywords.tokenize(query);
    final activeCollege = collegeFilter?.trim().toLowerCase();
    final source =
        query.isEmpty ? widget.viewModel.allPosts : widget.viewModel.posts;
    return source.where((post) {
      if (activeCollege != null &&
          activeCollege.isNotEmpty &&
          post.author.campusTag.trim().toLowerCase() != activeCollege) {
        return false;
      }
      if (keywords.isEmpty) return true;
      final haystack = <String>[
        post.caption,
        post.fileName ?? '',
        post.author.primaryLabel,
        post.author.username ?? '',
        post.author.campusTag,
      ].join(' ');
      return SearchKeywords.matchScore(
            rawQuery: query,
            keywords: keywords,
            haystack: haystack,
          ) >
          0;
    }).toList(growable: false);
  }

  List<Post> _latestPosts({String? collegeFilter}) {
    final matches = _matchingPosts(collegeFilter: collegeFilter);
    final query = widget.viewModel.searchQuery.trim();
    return query.isEmpty ? matches.take(10).toList(growable: false) : matches;
  }

  int _postCountForCollege(String tag) {
    final lower = tag.trim().toLowerCase();
    return widget.viewModel.allPosts
        .where((post) => post.author.campusTag.trim().toLowerCase() == lower)
        .length;
  }

  Future<void> _handleLike(Post post) async {
    if (!await widget.onEnsureSignedIn() || !mounted) return;
    try {
      await widget.viewModel.toggleLike(post);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update like.')),
        );
      }
    }
  }

  Future<void> _handleBookmark(Post post) async {
    if (!await widget.onEnsureSignedIn() || !mounted) return;
    try {
      await widget.viewModel.toggleBookmark(post);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update saved state.')),
        );
      }
    }
  }

  Future<void> _handleToggleFollow(String userId) async {
    if (!await widget.onEnsureSignedIn() || !mounted) return;
    try {
      await widget.viewModel.toggleFollow(userId);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update follow status.')),
        );
      }
    }
  }

  Future<void> _handleDelete(Post post) async {
    final confirmed = await PostActionsHelper.confirmDelete(context, post);
    if (!confirmed || !mounted) return;
    try {
      await widget.viewModel.deletePost(post);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete post.')),
        );
      }
    }
  }

  Future<void> _handleTogglePin(Post post) async {
    try {
      await widget.viewModel.togglePin(post);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update pin state.')),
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

  void _openPostDetail(Post post) {
    PostDetailSheet.show(
      context,
      post: post,
      feedRepository: widget.feedRepository,
      authRepository: widget.authRepository,
      canModerate: widget.viewModel.currentUserIsStaff,
      onCommentCountDelta: (delta) =>
          widget.viewModel.incrementCommentCount(post.id, delta),
    );
  }

  String _formatAge(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final query = widget.viewModel.searchQuery.trim();
        final accounts = _mergedAccounts();
        final allMatchingPosts = _latestPosts();
        final collegeTags = widget.viewModel.availableCampusTags
            .take(10)
            .toList(growable: false);

        final topInset = MediaQuery.paddingOf(context).top;
        final headerHeight = topInset + 109;
        _maxHeaderHideOffset = headerHeight + 16;

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScrollNotification,
                    child: RefreshIndicator(
                      edgeOffset: headerHeight,
                      onRefresh: _handleRefresh,
                      child: _buildTabBody(
                        context,
                        theme: theme,
                        query: query,
                        accounts: accounts,
                        allMatchingPosts: allMatchingPosts,
                        collegeTags: collegeTags,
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
                              padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
                              child: Row(
                                children: [
                                  FrostedGlassCircleButton(
                                    tooltip: 'Back to Home',
                                    icon: Icons.arrow_back_ios_new_rounded,
                                    onPressed: _handleBackTap,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: FrostedGlassSurface(
                                      borderRadius: 999,
                                      blurSigma: 14,
                                      showShadow: false,
                                      tintColor: isDark
                                          ? const Color(0xFF1A1B20)
                                          : Colors.white,
                                      backgroundOpacity: isDark ? 0.44 : 0.62,
                                      child: SizedBox(
                                        height: 48,
                                        child: TextField(
                                          controller: _searchController,
                                          onChanged:
                                              widget.viewModel.setSearchQuery,
                                          textInputAction:
                                              TextInputAction.search,
                                          style: theme.textTheme.bodyMedium,
                                          decoration: InputDecoration(
                                            hintText: 'Search',
                                            filled: false,
                                            isDense: true,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                              vertical: 13,
                                            ),
                                            border: InputBorder.none,
                                            enabledBorder: InputBorder.none,
                                            focusedBorder: InputBorder.none,
                                            prefixIcon: Icon(
                                              Icons.search_rounded,
                                              size: 20,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                            suffixIcon: query.isNotEmpty
                                                ? IconButton(
                                                    tooltip: 'Clear search',
                                                    onPressed: () {
                                                      _searchController.clear();
                                                      widget.viewModel
                                                          .setSearchQuery('');
                                                    },
                                                    icon: const Icon(
                                                      Icons.close_rounded,
                                                      size: 18,
                                                    ),
                                                  )
                                                : null,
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
      labels: _SearchTab.values.map((t) => t.label).toList(growable: false),
      selectedIndex: _selectedTab.index,
      onSelect: (index) => setState(() {
        _selectedTab = _SearchTab.values[index];
        _headerOffset.value = 0;
        _lastScrollOffset = 0;
      }),
    );
  }

  Widget _buildTabBody(
    BuildContext context, {
    required ThemeData theme,
    required String query,
    required List<AppProfile> accounts,
    required List<Post> allMatchingPosts,
    required List<String> collegeTags,
    required double topPadding,
  }) {
    switch (_selectedTab) {
      case _SearchTab.explore:
        if (query.isNotEmpty) {
          return _buildSearchResultsList(
            context,
            theme: theme,
            accounts: accounts,
            posts: allMatchingPosts,
            topPadding: topPadding,
          );
        }
        return _buildExploreOverview(
          context,
          theme: theme,
          collegeTags: collegeTags,
          topPadding: topPadding,
        );
      case _SearchTab.college:
        return _buildCollegeTab(
          context,
          theme: theme,
          collegeTags: collegeTags,
          topPadding: topPadding,
        );
      case _SearchTab.accounts:
        return _buildAccountsTab(
          context,
          theme: theme,
          accounts: accounts,
          topPadding: topPadding,
        );
      case _SearchTab.posts:
        return _buildPostsTimeline(
          context,
          theme: theme,
          posts: allMatchingPosts,
          topPadding: topPadding,
          emptyText: query.isEmpty
              ? 'No posts shared yet.'
              : 'No posts match "$query".',
        );
    }
  }

  Widget _buildExploreOverview(
    BuildContext context, {
    required ThemeData theme,
    required List<String> collegeTags,
    required double topPadding,
  }) {
    final allPosts = widget.viewModel.allPosts;
    final highlights = List<Post>.of(allPosts)
      ..sort((a, b) {
        if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
        final scoreA = a.likeCount * 2 + a.commentCount;
        final scoreB = b.likeCount * 2 + b.commentCount;
        if (scoreA != scoreB) return scoreB.compareTo(scoreA);
        return b.createdAt.compareTo(a.createdAt);
      });
    final topHighlights = highlights.take(4).toList(growable: false);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(top: topPadding, bottom: 118),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Semantics(
            header: true,
            child: Text(
              "Today's highlights",
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
          ),
        ),
        if (topHighlights.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Text(
              'Recent posts and campus highlights will show up here.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          for (final post in topHighlights)
            _HighlightRow(
              post: post,
              ageLabel: _formatAge(post.createdAt),
              onTap: () => _openPostDetail(post),
            ),
        Divider(
          height: 16,
          thickness: 0.8,
          color: theme.colorScheme.outlineVariant,
        ),
        if (collegeTags.isNotEmpty)
          for (final tag in collegeTags)
            _TrendingTopicRow(
              eyebrow: 'College · Trending',
              title: '#${tag.trim()}',
              subtitle:
                  '${CountFormatter.compact(_postCountForCollege(tag))} posts',
              onTap: () {
                if (widget.viewModel.selectedCampusTag != tag) {
                  widget.viewModel.setCampusTag(tag);
                }
                setState(() => _selectedTab = _SearchTab.college);
              },
            ),
        for (final kind in const <MediaKind>[
          MediaKind.image,
          MediaKind.document,
          MediaKind.video,
        ])
          _TrendingTopicRow(
            eyebrow: 'OpenCampus · Format',
            title: kind.label,
            subtitle:
                '${CountFormatter.compact(widget.viewModel.countByKind(kind))} uploads',
            onTap: () {
              setState(() => _selectedTab = _SearchTab.posts);
            },
          ),
      ],
    );
  }

  Widget _buildSearchResultsList(
    BuildContext context, {
    required ThemeData theme,
    required List<AppProfile> accounts,
    required List<Post> posts,
    required double topPadding,
  }) {
    if (accounts.isEmpty && posts.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(24, topPadding + 48, 24, 118),
        children: [
          Text(
            'No matching accounts, colleges, or posts found.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(top: topPadding, bottom: 118),
      children: [
        if (accounts.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Text(
              'Accounts',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final profile in accounts.take(3))
            _AccountResultRow(
              profile: profile,
              isMe: widget.viewModel.currentUserId == profile.id,
              isFollowing: widget.viewModel.isFollowing(profile.id),
              onTap: () => _openAuthorProfile(profile),
              onToggleFollow: () => _handleToggleFollow(profile.id),
            ),
          Divider(
            height: 1,
            thickness: 0.8,
            color: theme.colorScheme.outlineVariant,
          ),
        ],
        for (var i = 0; i < posts.length; i++) ...[
          if (i > 0)
            Divider(
              height: 1,
              thickness: 0.8,
              color: theme.colorScheme.outlineVariant,
            ),
          _buildPostCard(posts[i]),
        ],
      ],
    );
  }

  Widget _buildCollegeTab(
    BuildContext context, {
    required ThemeData theme,
    required List<String> collegeTags,
    required double topPadding,
  }) {
    final selectedTag = widget.viewModel.selectedCampusTag;
    final posts = _matchingPosts(collegeFilter: selectedTag);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(top: topPadding, bottom: 118),
      children: [
        if (collegeTags.isNotEmpty) ...[
          SizedBox(
            height: 54,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                _CollegeFilterChip(
                  label: 'All',
                  selected: selectedTag == null,
                  onTap: () {
                    if (selectedTag != null) {
                      widget.viewModel.setCampusTag(selectedTag);
                    }
                  },
                ),
                for (final tag in collegeTags) ...[
                  const SizedBox(width: 8),
                  _CollegeFilterChip(
                    label: tag,
                    selected: selectedTag == tag,
                    onTap: () => widget.viewModel.setCampusTag(tag),
                  ),
                ],
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 0.8,
            color: theme.colorScheme.outlineVariant,
          ),
        ],
        if (posts.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
            child: Text(
              selectedTag == null
                  ? 'No college posts yet.'
                  : 'No posts from $selectedTag yet.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          for (var i = 0; i < posts.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 0.8,
                color: theme.colorScheme.outlineVariant,
              ),
            _buildPostCard(posts[i]),
          ],
      ],
    );
  }

  Widget _buildAccountsTab(
    BuildContext context, {
    required ThemeData theme,
    required List<AppProfile> accounts,
    required double topPadding,
  }) {
    if (accounts.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(24, topPadding + 48, 24, 118),
        children: [
          Text(
            'No matching accounts found.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      key: const PageStorageKey<String>('explore-accounts-scroll'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(top: topPadding, bottom: 118),
      itemCount: accounts.length,
      separatorBuilder: (_, __) => Divider(
        height: 1,
        thickness: 0.6,
        color: theme.colorScheme.outlineVariant,
      ),
      itemBuilder: (context, index) {
        final profile = accounts[index];
        return _AccountResultRow(
          profile: profile,
          isMe: widget.viewModel.currentUserId == profile.id,
          isFollowing: widget.viewModel.isFollowing(profile.id),
          onTap: () => _openAuthorProfile(profile),
          onToggleFollow: () => _handleToggleFollow(profile.id),
        );
      },
    );
  }

  Widget _buildPostsTimeline(
    BuildContext context, {
    required ThemeData theme,
    required List<Post> posts,
    required String emptyText,
    required double topPadding,
  }) {
    if (posts.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(24, topPadding + 48, 24, 118),
        children: [
          Text(
            emptyText,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      key: PageStorageKey<String>('explore-posts-$emptyText'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(top: topPadding, bottom: 118),
      itemCount: posts.length,
      separatorBuilder: (_, __) => Divider(
        height: 1,
        thickness: 0.6,
        color: theme.colorScheme.outlineVariant,
      ),
      itemBuilder: (context, index) => _buildPostCard(posts[index]),
    );
  }

  Widget _buildPostCard(Post post) {
    final canModerate = widget.viewModel.currentUserIsStaff;
    return PostCard(
      post: post,
      flatTimeline: true,
      isOwner: widget.viewModel.currentUserId == post.authorId,
      canModerate: canModerate,
      onAuthorTap: () => _openAuthorProfile(post.author),
      onToggleLike: () => _handleLike(post),
      onToggleBookmark: () => _handleBookmark(post),
      onShare: () => PostActionsHelper.sharePost(context, post),
      onOpenAttachment: () => PostActionsHelper.openAttachment(context, post),
      onTogglePin: canModerate ? () => _handleTogglePin(post) : null,
      onDelete: () => _handleDelete(post),
      onOpenComments: () => _openPostDetail(post),
    );
  }
}

class _HighlightRow extends StatelessWidget {
  const _HighlightRow({
    required this.post,
    required this.ageLabel,
    required this.onTap,
  });

  final Post post;
  final String ageLabel;
  final VoidCallback onTap;

  IconData _iconFor(MediaKind kind) {
    switch (kind) {
      case MediaKind.image:
        return Icons.image_outlined;
      case MediaKind.video:
        return Icons.play_circle_outline_rounded;
      case MediaKind.document:
        return Icons.description_outlined;
      case MediaKind.audio:
        return Icons.graphic_eq_rounded;
      case MediaKind.text:
      case MediaKind.other:
        return Icons.notes_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final headline = post.caption.trim().isNotEmpty
        ? post.caption.trim()
        : (post.fileName?.trim().isNotEmpty == true
            ? post.fileName!.trim()
            : 'Shared by ${post.author.handleLabel}');
    final campus = post.author.campusTag.trim();
    final metaParts = <String>[
      ageLabel,
      if (campus.isNotEmpty) campus,
      '${CountFormatter.compact(post.likeCount)} likes',
    ];
    final hasImage =
        post.mediaKind == MediaKind.image && (post.mediaUrl ?? '').isNotEmpty;
    final videoThumb = MediaUrlHelper.videoThumbnailUrl(post, width: 320);
    final thumbUrl = hasImage
        ? MediaUrlHelper.thumbnailUrl(post.mediaUrl!, width: 320)
        : videoThumb;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    headline,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      UserAvatar(
                        name: post.author.primaryLabel,
                        avatarUrl: post.author.avatarUrl,
                        radius: 10,
                        decorative: true,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          metaParts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (thumbUrl != null || post.mediaKind != MediaKind.text) ...[
              const SizedBox(width: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 62,
                  height: 62,
                  color: scheme.surfaceContainerHigh,
                  child: thumbUrl != null
                      ? Stack(
                          fit: StackFit.expand,
                          children: [
                            LazyNetworkImage(
                              url: thumbUrl,
                              width: 62,
                              height: 62,
                              cacheWidth: 186,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Icon(
                                _iconFor(post.mediaKind),
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (videoThumb != null)
                              Center(
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color:
                                        Colors.black.withValues(alpha: 0.65),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 16,
                                  ),
                                ),
                              ),
                          ],
                        )
                      : Icon(
                          _iconFor(post.mediaKind),
                          color: scheme.onSurfaceVariant,
                        ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TrendingTopicRow extends StatelessWidget {
  const _TrendingTopicRow({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    eyebrow,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.more_vert_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountResultRow extends StatelessWidget {
  const _AccountResultRow({
    required this.profile,
    required this.isMe,
    required this.isFollowing,
    required this.onTap,
    required this.onToggleFollow,
  });

  final AppProfile profile;
  final bool isMe;
  final bool isFollowing;
  final VoidCallback onTap;
  final VoidCallback onToggleFollow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final subParts = <String>[
      profile.handleLabel,
      if (profile.campusTag.trim().isNotEmpty) profile.campusTag.trim(),
    ];

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            UserAvatar(
              name: profile.primaryLabel,
              avatarUrl: profile.avatarUrl,
              radius: 22,
              decorative: true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          profile.primaryLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (profile.hasBadge) ...[
                        const SizedBox(width: 5),
                        RoleBadge(profile: profile, compact: true),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subParts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (!isMe) ...[
              const SizedBox(width: 10),
              isFollowing
                  ? Semantics(
                      button: true,
                      excludeSemantics: true,
                      label: 'Following ${profile.primaryLabel}',
                      child: FrostedGlassSurface(
                        borderRadius: 999,
                        blurSigma: 14,
                        showShadow: false,
                        onTap: onToggleFollow,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: 48,
                            minWidth: 48,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Center(
                              child: Text(
                                'Following',
                                style: theme.textTheme.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  : FilledButton(
                      onPressed: onToggleFollow,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Follow'),
                    ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CollegeFilterChip extends StatelessWidget {
  const _CollegeFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FrostedPillChip(
      label: label,
      selected: selected,
      onTap: onTap,
    );
  }
}
