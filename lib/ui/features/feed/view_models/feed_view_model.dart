import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/utils/app_error_mapper.dart';
import '../../../../core/utils/search_keywords.dart';
import '../../../../data/repositories/account_repository.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/feed_repository.dart';
import '../../../../data/repositories/profile_repository.dart';
import '../../../../domain/models/activity_notification.dart';
import '../../../../domain/models/app_profile.dart';
import '../../../../domain/models/media_kind.dart';
import '../../../../domain/models/post.dart';

/// ViewModel managing the social feed, search, filtering, follows, likes, bookmarks, and live updates.
class FeedViewModel extends ChangeNotifier {
  /// Creates a [FeedViewModel].
  FeedViewModel({
    required FeedRepository feedRepository,
    required AuthRepository authRepository,
    ProfileRepository? profileRepository,
    AccountRepository? accountRepository,
  })  : _feedRepository = feedRepository,
        _authRepository = authRepository,
        _profileRepository = profileRepository,
        _accountRepository = accountRepository;

  final FeedRepository _feedRepository;
  final AuthRepository _authRepository;
  final ProfileRepository? _profileRepository;
  final AccountRepository? _accountRepository;

  StreamSubscription<AuthState>? _authSub;
  RealtimeChannel? _feedChannel;
  RealtimeChannel? _followChannel;
  RealtimeChannel? _notificationChannel;
  String? _subscribedNotificationUserId;
  String? _lastAuthUserId;
  int _refreshEpoch = 0;
  final StreamController<ActivityNotification> _liveNotificationController =
      StreamController<ActivityNotification>.broadcast();
  final Set<String> _popupShownIds = <String>{};
  bool _hasSeededPopupIds = false;

  AppProfile? _currentProfile;
  List<Post> _allPosts = const <Post>[];
  List<ActivityNotification> _notifications = const <ActivityNotification>[];
  int _unreadNotificationCount = 0;
  bool _hasMoreNotifications = false;
  bool _isLoadingMoreNotifications = false;
  Set<String> _followingIds = const <String>{};
  MediaKind? _selectedFilter;
  String? _selectedCampusTag;
  bool _followingOnly = false;
  String _searchQuery = '';
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasMorePosts = true;
  Timer? _searchDebounce;
  bool _isSearchingServer = false;
  String _lastServerSearchQuery = '';
  List<Post> _serverSearchPosts = const <Post>[];
  List<AppProfile> _serverSearchProfiles = const <AppProfile>[];
  String? _errorMessage;

  /// Profile of the currently active signed-in user (used for header DP, etc.),
  /// falling back to the cached multi-account snapshot during initial load.
  AppProfile? get currentProfile {
    if (_currentProfile != null) return _currentProfile;
    final saved = _accountRepository?.activeSavedAccount;
    if (saved == null) return null;
    return AppProfile(
      id: saved.id,
      displayName: saved.displayName ?? saved.primaryLabel,
      username: saved.username,
      avatarUrl: saved.avatarUrl,
      role: saved.role,
      isVerified: saved.isVerified,
    );
  }

  /// Whether the active signed-in user has Owner or Admin moderation rights.
  bool get currentUserIsStaff => currentProfile?.isStaff ?? false;

  /// Whether the active signed-in user is a platform Owner.
  bool get currentUserIsOwner => currentProfile?.isOwner ?? false;

  /// All loaded posts before local search or campus filtering.
  List<Post> get allPosts => _allPosts;

  /// Recent activity notifications (likes, comments, new followers).
  List<ActivityNotification> get notifications => _notifications;

  /// Exact unread notification count (`is_read = false`) from Supabase.
  int get unreadNotificationCount => _unreadNotificationCount;

  /// Whether older notifications may be loaded via [loadMoreNotifications].
  bool get hasMoreNotifications => _hasMoreNotifications;

  /// Whether the next page of notifications is currently loading.
  bool get isLoadingMoreNotifications => _isLoadingMoreNotifications;

  /// Stream emitting newly arrived realtime notifications while signed in.
  Stream<ActivityNotification> get liveNotifications =>
      _liveNotificationController.stream;

  /// Whether there are unread notifications.
  bool get hasUnreadNotifications =>
      _unreadNotificationCount > 0 ||
      _notifications.any((item) => !item.isRead);

  /// Marks loaded notifications as seen locally.
  void markNotificationsSeen() {
    unawaited(markAllNotificationsRead());
  }

  /// Member IDs the current user follows.
  Set<String> get followingIds => _followingIds;

  /// Whether the feed is filtered to followed accounts only.
  bool get followingOnly => _followingOnly;

  /// Returns `true` when the signed-in user follows [userId].
  bool isFollowing(String userId) => _followingIds.contains(userId);

  /// Posts filtered by [selectedFilter], [followingOnly], [selectedCampusTag],
  /// and keyword-based [searchQuery]. When browsing without a search query,
  /// posts from the viewer's own college are boosted higher in the feed.
  List<Post> get posts {
    final query = _searchQuery.trim().toLowerCase();
    final keywords = SearchKeywords.tokenize(query);
    final source = (query.isNotEmpty &&
            _lastServerSearchQuery == query &&
            _serverSearchPosts.isNotEmpty)
        ? _mergePosts(_allPosts, _serverSearchPosts)
        : _allPosts;

    if (keywords.isEmpty) {
      return source.where((post) {
        if (_followingOnly && !_followingIds.contains(post.authorId)) {
          return false;
        }
        if (_selectedFilter != null && post.mediaKind != _selectedFilter) {
          return false;
        }
        if (_selectedCampusTag != null &&
            post.author.campusTag.trim().toLowerCase() !=
                _selectedCampusTag!.toLowerCase()) {
          return false;
        }
        return true;
      }).toList(growable: false);
    }

    final scored = <({Post post, int score})>[];
    for (final post in source) {
      if (_followingOnly && !_followingIds.contains(post.authorId)) continue;
      if (_selectedFilter != null && post.mediaKind != _selectedFilter) {
        continue;
      }
      if (_selectedCampusTag != null &&
          post.author.campusTag.trim().toLowerCase() !=
              _selectedCampusTag!.toLowerCase()) {
        continue;
      }
      final haystack = <String>[
        post.caption,
        post.fileName ?? '',
        post.author.primaryLabel,
        post.author.username ?? '',
        post.author.campusTag,
      ].join(' ');
      final score = SearchKeywords.matchScore(
        rawQuery: query,
        keywords: keywords,
        haystack: haystack,
      );
      if (score > 0) {
        scored.add((post: post, score: score));
      }
    }

    scored.sort((a, b) {
      if (a.score != b.score) return b.score.compareTo(a.score);
      if (a.post.isPinned != b.post.isPinned) {
        return a.post.isPinned ? -1 : 1;
      }
      return b.post.createdAt.compareTo(a.post.createdAt);
    });
    return scored.map((e) => e.post).toList(growable: false);
  }

  List<Post> _mergePosts(List<Post> primary, List<Post> extra) {
    final byId = <String, Post>{
      for (final p in primary) p.id: p,
      for (final p in extra) p.id: p,
    };
    return _sortPosts(byId.values.toList(growable: false));
  }

  /// Distinct non-empty campus/community tags present across loaded posts.
  List<String> get availableCampusTags {
    final seen = <String>{};
    final tags = <String>[];
    for (final post in _allPosts) {
      final tag = post.author.campusTag.trim();
      if (tag.isNotEmpty && seen.add(tag.toLowerCase())) {
        tags.add(tag);
      }
    }
    return tags;
  }

  /// Counts loaded posts matching [kind], or all posts when [kind] is `null`.
  int countByKind(MediaKind? kind) {
    if (kind == null) return _allPosts.length;
    return _allPosts.where((p) => p.mediaKind == kind).length;
  }

  /// Currently active media filter, or `null` when showing all posts.
  MediaKind? get selectedFilter => _selectedFilter;

  /// Currently selected campus/community filter tag, if any.
  String? get selectedCampusTag => _selectedCampusTag;

  /// Current search query used in Explore.
  String get searchQuery => _searchQuery;

  /// Whether the feed is currently fetching data.
  bool get isLoading => _isLoading;

  /// Whether another page of older posts is currently loading.
  bool get isLoadingMore => _isLoadingMore;

  /// Whether more posts may be available to paginate on scroll.
  bool get hasMorePosts => _hasMorePosts;

  /// Whether a server-side search query is currently in flight.
  bool get isSearchingServer => _isSearchingServer;

  /// Profiles returned by server-side search for the active query.
  List<AppProfile> get serverSearchProfiles => _serverSearchProfiles;

  /// Latest feed error message, if any.
  String? get errorMessage => _errorMessage;

  /// Current authenticated user ID, or `null` when browsing as a guest.
  String? get currentUserId => _authRepository.currentUser?.id;

  /// Whether a user session is active.
  bool get isSignedIn => _authRepository.isSignedIn;

  /// Starts listening to auth and database updates and performs initial load.
  Future<void> initialize() async {
    _lastAuthUserId = currentUserId;
    _authSub ??= _authRepository.authChanges.listen((_) {
      _handleAuthChanged();
    });
    _feedChannel ??= _feedRepository.watchFeedChanges(() {
      refresh(silent: true);
    });
    _followChannel ??= _profileRepository?.watchFollowChanges(() {
      refreshFollowing();
    });
    await refresh();
  }

  void _handleAuthChanged() {
    final nextUserId = currentUserId;
    if (nextUserId != _lastAuthUserId) {
      _resetForUserChange(nextUserId);
    }
    unawaited(refresh());
  }

  void _resetForUserChange(String? nextUserId) {
    _lastAuthUserId = nextUserId;
    _refreshEpoch += 1;
    _searchDebounce?.cancel();
    _currentProfile = null;
    _allPosts = const <Post>[];
    _notifications = const <ActivityNotification>[];
    _unreadNotificationCount = 0;
    _hasMoreNotifications = false;
    _isLoadingMoreNotifications = false;
    _followingIds = const <String>{};
    _followingOnly = false;
    _serverSearchPosts = const <Post>[];
    _serverSearchProfiles = const <AppProfile>[];
    _lastServerSearchQuery = '';
    _isSearchingServer = false;
    _hasMorePosts = true;
    _isLoadingMore = false;
    _isLoading = true;
    _errorMessage = null;
    _popupShownIds.clear();
    _hasSeededPopupIds = false;
    unawaited(_syncNotificationSubscription(nextUserId));
    notifyListeners();
  }

  /// Toggles between all posts and followed creators only.
  void setFollowingOnly(bool value) {
    if (_followingOnly == value) return;
    _followingOnly = value;
    notifyListeners();
  }

  /// Updates the active [MediaKind] filter without blocking the UI.
  void setFilter(MediaKind? kind) {
    if (_selectedFilter == kind) return;
    _selectedFilter = kind;
    notifyListeners();
  }

  /// Updates the active campus/community tag filter.
  void setCampusTag(String? tag) {
    final next = (_selectedCampusTag == tag) ? null : tag;
    _selectedCampusTag = next;
    notifyListeners();
  }

  /// Updates the live search query string and runs a debounced server search.
  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    _searchDebounce?.cancel();

    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      _lastServerSearchQuery = '';
      _serverSearchPosts = const <Post>[];
      _serverSearchProfiles = const <AppProfile>[];
      _isSearchingServer = false;
      notifyListeners();
      return;
    }

    notifyListeners();
    _searchDebounce = Timer(
      const Duration(milliseconds: 300),
      () => _runServerSearch(trimmed),
    );
  }

  Future<void> _runServerSearch(String query) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return;

    _isSearchingServer = true;
    notifyListeners();

    try {
      final postsFuture = _feedRepository.searchPosts(
        query: query,
        offset: 0,
        limit: FeedRepository.defaultPageSize,
      );
      final profilesFuture = _profileRepository != null
          ? _profileRepository.searchProfiles(query: query)
          : Future<List<AppProfile>>.value(const <AppProfile>[]);
      final results = await Future.wait<dynamic>(<Future<dynamic>>[
        postsFuture,
        profilesFuture,
      ]);
      if (_searchQuery.trim().toLowerCase() != normalized) return;
      _lastServerSearchQuery = normalized;
      _serverSearchPosts = results[0] as List<Post>;
      _serverSearchProfiles = results[1] as List<AppProfile>;
    } catch (_) {
      // Keep local matches when offline or server search is unavailable.
    } finally {
      if (_searchQuery.trim().toLowerCase() == normalized) {
        _isSearchingServer = false;
        notifyListeners();
      }
    }
  }

  /// Clears active Explore filters.
  void clearFilters() {
    _selectedFilter = null;
    _selectedCampusTag = null;
    _followingOnly = false;
    _searchDebounce?.cancel();
    _searchQuery = '';
    _lastServerSearchQuery = '';
    _serverSearchPosts = const <Post>[];
    _serverSearchProfiles = const <AppProfile>[];
    _isSearchingServer = false;
    notifyListeners();
  }

  /// Reloads the set of user IDs that the signed-in user follows.
  Future<void> refreshFollowing() async {
    final userId = currentUserId;
    final profileRepo = _profileRepository;
    if (userId == null || profileRepo == null) {
      if (_followingIds.isNotEmpty) {
        _followingIds = const <String>{};
        notifyListeners();
      }
      return;
    }
    try {
      _followingIds = await profileRepo.getFollowingIds(userId);
      notifyListeners();
    } catch (_) {
      // Keep cached follow state on transient offline errors.
    }
  }

  /// Fetches first page of posts, follow graph, and notifications from Supabase.
  Future<void> refresh({bool silent = false}) async {
    final userId = currentUserId;
    if (userId != _lastAuthUserId) {
      _resetForUserChange(userId);
      silent = false;
    }
    final epoch = ++_refreshEpoch;

    if (!silent) {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();
    }

    try {
      final postsFuture = _feedRepository.getPosts(
        offset: 0,
        limit: FeedRepository.defaultPageSize,
      );
      final profileRepo = _profileRepository;
      await _syncNotificationSubscription(userId);
      if (epoch != _refreshEpoch || currentUserId != userId) return;
      if (userId != null && profileRepo != null) {
        final results = await Future.wait<dynamic>(<Future<dynamic>>[
          postsFuture,
          profileRepo.getFollowingIds(userId),
          _feedRepository.getNotifications(),
          profileRepo.getProfile(userId),
          _feedRepository.getUnreadNotificationCount(),
        ]);
        if (epoch != _refreshEpoch || currentUserId != userId) return;
        final firstPage = results[0] as List<Post>;
        _currentProfile = results[3] as AppProfile?;
        if (_currentProfile != null) {
          _accountRepository?.updateProfileSnapshot(_currentProfile!);
        }
        _allPosts = _sortPosts(firstPage);
        _hasMorePosts = firstPage.length >= FeedRepository.defaultPageSize;
        _followingIds = results[1] as Set<String>;
        final firstNotifications = results[2] as List<ActivityNotification>;
        _notifications = firstNotifications;
        _hasMoreNotifications =
            firstNotifications.length >= FeedRepository.notificationsPageSize;
        if (!_hasSeededPopupIds) {
          _popupShownIds.addAll(_notifications.map((n) => n.id));
          _hasSeededPopupIds = true;
        }
        _unreadNotificationCount = results[4] as int;
      } else {
        final firstPage = await postsFuture;
        if (epoch != _refreshEpoch || currentUserId != userId) return;
        _allPosts = _sortPosts(firstPage);
        _hasMorePosts = firstPage.length >= FeedRepository.defaultPageSize;
        _followingIds = const <String>{};
        _notifications = const <ActivityNotification>[];
        _unreadNotificationCount = 0;
        _hasMoreNotifications = false;
        _currentProfile = null;
      }
      _errorMessage = null;
    } catch (error) {
      if (epoch != _refreshEpoch || currentUserId != userId) return;
      _errorMessage = AppErrorMapper.friendly(
        error,
        fallback: 'Could not load feed. Pull down to retry.',
      );
    } finally {
      if (epoch == _refreshEpoch) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Loads the next 20 posts when scrolling near the end of the feed.
  Future<void> loadMorePosts() async {
    if (_isLoading || _isLoadingMore || !_hasMorePosts) return;
    _isLoadingMore = true;
    notifyListeners();

    try {
      final nextPage = await _feedRepository.getPosts(
        offset: _allPosts.length,
        limit: FeedRepository.defaultPageSize,
      );
      if (nextPage.length < FeedRepository.defaultPageSize) {
        _hasMorePosts = false;
      }
      if (nextPage.isNotEmpty) {
        _allPosts = _mergePosts(_allPosts, nextPage);
      }
    } catch (_) {
      // Preserve loaded posts cleanly when offline or transient failure.
    } finally {
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  Future<void> _syncNotificationSubscription(String? userId) async {
    if (userId == null) {
      final existing = _notificationChannel;
      _notificationChannel = null;
      _subscribedNotificationUserId = null;
      _popupShownIds.clear();
      _hasSeededPopupIds = false;
      if (existing != null) {
        await _feedRepository.removeRealtimeChannel(existing);
      }
      return;
    }

    if (_subscribedNotificationUserId == userId &&
        _notificationChannel != null) {
      return;
    }

    final previous = _notificationChannel;
    _notificationChannel = null;
    _subscribedNotificationUserId = userId;
    _popupShownIds.clear();
    _hasSeededPopupIds = false;
    if (previous != null) {
      await _feedRepository.removeRealtimeChannel(previous);
    }
    _notificationChannel = _feedRepository.watchUserNotifications(
      userId,
      _handleRealtimeNotification,
    );
  }

  Future<void> _handleRealtimeNotification(Map<String, dynamic> record) async {
    final id = record['id']?.toString();
    final actorId = record['actor_id'] as String?;
    final recipientId = record['user_id'] as String?;
    if (id == null || actorId == null) return;
    if (recipientId != null && recipientId != currentUserId) return;
    if (actorId == currentUserId) return;

    final isRead = record['is_read'] == true;
    final alreadyInList = _notifications.any((item) => item.id == id);
    final shouldShowPopup = !_popupShownIds.contains(id) && !isRead;
    if (alreadyInList && !shouldShowPopup) return;

    AppProfile actor = AppProfile(id: actorId, displayName: 'Member');
    try {
      final fetched = await _profileRepository?.getProfile(actorId);
      if (fetched != null) actor = fetched;
    } catch (_) {}

    final typeRaw = (record['type'] as String?)?.toLowerCase();
    final kind = switch (typeRaw) {
      'comment' => ActivityKind.comment,
      'follow' => ActivityKind.follow,
      _ => ActivityKind.like,
    };
    final createdRaw = record['created_at'] as String?;
    final createdAt = createdRaw != null
        ? (DateTime.tryParse(createdRaw)?.toLocal() ?? DateTime.now())
        : DateTime.now();

    final item = ActivityNotification(
      id: id,
      kind: kind,
      actor: actor,
      createdAt: createdAt,
      postId: record['post_id'] as String?,
      commentId: record['comment_id'] as String?,
      isRead: isRead,
    );

    if (!alreadyInList && !_notifications.any((n) => n.id == id)) {
      _notifications = <ActivityNotification>[item, ..._notifications];
      if (!isRead) {
        _unreadNotificationCount += 1;
      }
      notifyListeners();
    }

    if (shouldShowPopup && _popupShownIds.add(id)) {
      _liveNotificationController.add(item);
    }
  }

  /// Loads the next batch of older notifications when the user taps "Show more".
  Future<void> loadMoreNotifications() async {
    if (_isLoadingMoreNotifications || !_hasMoreNotifications || !isSignedIn) {
      return;
    }
    _isLoadingMoreNotifications = true;
    notifyListeners();
    try {
      final nextPage = await _feedRepository.getNotifications(
        offset: _notifications.length,
        limit: FeedRepository.notificationsPageSize,
      );
      if (nextPage.length < FeedRepository.notificationsPageSize) {
        _hasMoreNotifications = false;
      }
      if (nextPage.isNotEmpty) {
        final seenIds = _notifications.map((n) => n.id).toSet();
        final fresh = nextPage
            .where((n) => seenIds.add(n.id))
            .toList(growable: false);
        if (fresh.isNotEmpty) {
          _notifications = <ActivityNotification>[..._notifications, ...fresh];
        }
      }
    } catch (_) {
      // Preserve loaded notifications on transient errors.
    } finally {
      _isLoadingMoreNotifications = false;
      notifyListeners();
    }
  }

  /// Marks [item] read locally and persists `is_read = true` to Supabase.
  Future<void> markNotificationRead(ActivityNotification item) async {
    if (item.isRead) return;
    _notifications = _notifications
        .map((n) => n.id == item.id ? n.copyWith(isRead: true) : n)
        .toList(growable: false);
    if (_unreadNotificationCount > 0) {
      _unreadNotificationCount -= 1;
    }
    notifyListeners();
    try {
      await _feedRepository.markNotificationRead(item.id);
    } catch (_) {}
  }

  /// Marks all notifications read locally and persists to Supabase.
  Future<void> markAllNotificationsRead() async {
    if (_unreadNotificationCount == 0 &&
        _notifications.every((item) => item.isRead)) {
      return;
    }
    _notifications = _notifications
        .map((n) => n.isRead ? n : n.copyWith(isRead: true))
        .toList(growable: false);
    _unreadNotificationCount = 0;
    notifyListeners();
    try {
      await _feedRepository.markAllNotificationsRead();
    } catch (_) {}
  }

  /// Optimistically follows or unfollows [targetUserId] and syncs to Supabase.
  Future<void> toggleFollow(String targetUserId) async {
    final profileRepo = _profileRepository;
    if (profileRepo == null || targetUserId == currentUserId) return;

    final previous = Set<String>.from(_followingIds);
    final shouldFollow = !previous.contains(targetUserId);
    final updated = Set<String>.from(previous);
    if (shouldFollow) {
      updated.add(targetUserId);
    } else {
      updated.remove(targetUserId);
    }

    _followingIds = updated;
    notifyListeners();

    try {
      if (shouldFollow) {
        await profileRepo.followUser(targetUserId);
      } else {
        await profileRepo.unfollowUser(targetUserId);
      }
    } catch (_) {
      _followingIds = previous;
      notifyListeners();
      rethrow;
    }
  }

  /// Prepends a newly published [post] immediately after creation while keeping
  /// pinned staff posts above regular timeline posts.
  void prependPost(Post post) {
    _allPosts = _sortPosts(<Post>[post, ..._allPosts]);
    notifyListeners();
  }

  /// Optimistically toggles pinned status of [post] (Owner & Admin moderation).
  Future<void> togglePin(Post post) async {
    final shouldPin = !post.isPinned;
    final previous = _allPosts;
    _allPosts = _sortPosts(
      _allPosts
          .map(
            (item) =>
                item.id == post.id ? item.copyWith(isPinned: shouldPin) : item,
          )
          .toList(growable: false),
    );
    notifyListeners();

    try {
      await _feedRepository.setPostPinned(
        postId: post.id,
        isPinned: shouldPin,
      );
    } catch (_) {
      _allPosts = previous;
      notifyListeners();
      rethrow;
    }
  }

  static const int _sameCollegeBoostMs = 36 * 60 * 60 * 1000;
  static const int _maxEngagementBoostMs = 12 * 60 * 60 * 1000;

  double _recommendationScore(Post post, String viewerCampus) {
    var score = post.createdAt.millisecondsSinceEpoch.toDouble();
    final postCampus = post.author.campusTag.trim().toLowerCase();
    if (viewerCampus.isNotEmpty &&
        postCampus.isNotEmpty &&
        postCampus == viewerCampus) {
      score += _sameCollegeBoostMs;
    }
    final engagementMs =
        (post.likeCount * 3600000) + (post.commentCount * 7200000);
    score += engagementMs.clamp(0, _maxEngagementBoostMs);
    return score;
  }

  List<Post> _sortPosts(List<Post> source) {
    final viewerCampus = currentProfile?.campusTag.trim().toLowerCase() ?? '';
    final copy = List<Post>.from(source);
    copy.sort((a, b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      final scoreCmp = _recommendationScore(b, viewerCampus)
          .compareTo(_recommendationScore(a, viewerCampus));
      if (scoreCmp != 0) return scoreCmp;
      return b.createdAt.compareTo(a.createdAt);
    });
    return copy;
  }

  /// Updates the comment count on [postId] locally after a comment is added.
  void incrementCommentCount(String postId, int delta) {
    _allPosts = _allPosts
        .map((post) {
          if (post.id != postId) return post;
          final next = (post.commentCount + delta).clamp(0, 1000000);
          return post.copyWith(commentCount: next);
        })
        .toList(growable: false);
    notifyListeners();
  }

  /// Optimistically toggles the like state of [post] and syncs to Supabase.
  Future<void> toggleLike(Post post) async {
    final shouldLike = !post.isLikedByMe;
    final optimistic = post.copyWith(
      isLikedByMe: shouldLike,
      likeCount: (post.likeCount + (shouldLike ? 1 : -1)).clamp(0, 1000000),
    );

    _allPosts = _allPosts
        .map((item) => item.id == post.id ? optimistic : item)
        .toList(growable: false);
    notifyListeners();

    try {
      await _feedRepository.setLiked(postId: post.id, shouldLike: shouldLike);
    } catch (error) {
      final isDuplicateLike = shouldLike &&
          ((error is PostgrestException && error.code == '23505') ||
              error.toString().toLowerCase().contains('duplicate key'));
      if (isDuplicateLike) {
        // Already liked on the server — keep the like active and show no error.
        return;
      }
      _allPosts = _allPosts
          .map((item) => item.id == post.id ? post : item)
          .toList(growable: false);
      notifyListeners();
      rethrow;
    }
  }

  /// Optimistically toggles the saved/bookmark state of [post] and syncs to Supabase.
  Future<void> toggleBookmark(Post post) async {
    final shouldBookmark = !post.isBookmarkedByMe;
    final optimistic = post.copyWith(isBookmarkedByMe: shouldBookmark);

    _allPosts = _allPosts
        .map((item) => item.id == post.id ? optimistic : item)
        .toList(growable: false);
    notifyListeners();

    try {
      await _feedRepository.setBookmarked(
        postId: post.id,
        shouldBookmark: shouldBookmark,
      );
    } catch (_) {
      _allPosts = _allPosts
          .map((item) => item.id == post.id ? post : item)
          .toList(growable: false);
      notifyListeners();
      rethrow;
    }
  }

  /// Deletes [post] from Supabase and removes it from the feed list.
  Future<void> deletePost(Post post) async {
    await _feedRepository.deletePost(post);
    _allPosts =
        _allPosts.where((item) => item.id != post.id).toList(growable: false);
    notifyListeners();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _authSub?.cancel();
    _feedChannel?.unsubscribe();
    _followChannel?.unsubscribe();
    final notifChannel = _notificationChannel;
    if (notifChannel != null) {
      unawaited(_feedRepository.removeRealtimeChannel(notifChannel));
    }
    _liveNotificationController.close();
    super.dispose();
  }
}
