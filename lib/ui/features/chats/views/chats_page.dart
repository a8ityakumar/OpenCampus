import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/chat_repository.dart';
import '../../../../data/repositories/profile_repository.dart';
import '../../../../domain/models/app_profile.dart';
import '../../../../domain/models/direct_message.dart';
import '../../../../domain/models/user_presence.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/frosted_glass.dart';
import '../../../core/widgets/role_badge.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../feed/view_models/feed_view_model.dart';
import 'chat_thread_page.dart';

/// Direct-messages inbox with role/verified ticks, unread highlights,
/// live Seen indicators, search, and Suggested empty state.
class ChatsPage extends StatefulWidget {
  /// Creates a [ChatsPage].
  const ChatsPage({
    super.key,
    required this.authRepository,
    required this.profileRepository,
    required this.chatRepository,
    required this.feedViewModel,
    required this.onEnsureSignedIn,
    this.onOpenProfileTab,
    this.onLongPressAccount,
    this.onUnreadCountChanged,
  });

  /// Repository supplying active auth session.
  final AuthRepository authRepository;

  /// Repository for searching users and loading presence/suggested members.
  final ProfileRepository profileRepository;

  /// Repository managing direct message conversations and realtime streams.
  final ChatRepository chatRepository;

  /// Shared feed view model for current user profile snapshot.
  final FeedViewModel feedViewModel;

  /// Prompts sign-in when a guest attempts to open chats or start a DM.
  final Future<bool> Function() onEnsureSignedIn;

  /// Optional callback when tapping the left account avatar.
  final VoidCallback? onOpenProfileTab;

  /// Optional callback when long-pressing the left account avatar to switch accounts.
  final VoidCallback? onLongPressAccount;

  /// Notifies the parent shell whenever total unread DMs change.
  final ValueChanged<int>? onUnreadCountChanged;

  @override
  State<ChatsPage> createState() => _ChatsPageState();
}

class _ChatsPageState extends State<ChatsPage> {
  final TextEditingController _searchController = TextEditingController();
  StreamSubscription<AuthState>? _authSub;
  Timer? _searchDebounce;
  RealtimeChannel? _insertChannel;
  RealtimeChannel? _updateChannel;
  final Map<String, RealtimeChannel> _typingChannels =
      <String, RealtimeChannel>{};
  final Map<String, Timer> _typingTimers = <String, Timer>{};
  final Set<String> _typingPeerIds = <String>{};
  String? _subscribedUserId;
  String? _loadedUserId;
  int _loadEpoch = 0;

  List<ChatConversationSummary> _conversations =
      const <ChatConversationSummary>[];
  List<AppProfile> _suggestedProfiles = const <AppProfile>[];
  List<AppProfile> _searchProfiles = const <AppProfile>[];
  bool _isLoading = true;
  bool _isSearching = false;
  String _query = '';

  String? get _myId => widget.authRepository.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _loadedUserId = _myId;
    _authSub = widget.authRepository.authChanges.listen((_) {
      _handleAuthChanged();
    });
    _loadInbox();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _searchDebounce?.cancel();
    _searchController.dispose();
    _removeSubscriptions();
    super.dispose();
  }

  void _handleAuthChanged() {
    final nextUserId = _myId;
    if (nextUserId == _loadedUserId) return;
    _resetForUserChange(nextUserId);
    unawaited(_loadInbox());
  }

  void _resetForUserChange(String? nextUserId) {
    _loadedUserId = nextUserId;
    _loadEpoch += 1;
    _searchDebounce?.cancel();
    _removeSubscriptions();
    _conversations = const <ChatConversationSummary>[];
    _suggestedProfiles = const <AppProfile>[];
    _searchProfiles = const <AppProfile>[];
    _query = '';
    _searchController.clear();
    _isSearching = false;
    _isLoading = nextUserId != null;
    if (mounted) {
      setState(() {});
    }
    _emitUnreadCount(const <ChatConversationSummary>[]);
  }

  void _emitUnreadCount(List<ChatConversationSummary> list) {
    final total =
        list.fold<int>(0, (sum, c) => sum + (c.hasUnread ? c.unreadCount : 0));
    widget.onUnreadCountChanged?.call(total);
  }

  void _removeSubscriptions() {
    for (final timer in _typingTimers.values) {
      timer.cancel();
    }
    _typingTimers.clear();
    _typingPeerIds.clear();
    for (final ch in _typingChannels.values) {
      unawaited(widget.chatRepository.removeRealtimeChannel(ch));
    }
    _typingChannels.clear();
    final inCh = _insertChannel;
    _insertChannel = null;
    if (inCh != null) {
      unawaited(widget.chatRepository.removeRealtimeChannel(inCh));
    }
    final updCh = _updateChannel;
    _updateChannel = null;
    if (updCh != null) {
      unawaited(widget.chatRepository.removeRealtimeChannel(updCh));
    }
    _subscribedUserId = null;
  }

  void _syncSubscriptions(String? userId) {
    if (userId == null) {
      _removeSubscriptions();
      return;
    }
    if (_subscribedUserId == userId &&
        _insertChannel != null &&
        _updateChannel != null) {
      return;
    }
    _removeSubscriptions();
    _subscribedUserId = userId;
    _insertChannel = widget.chatRepository.watchIncomingMessages(
      userId,
      (_) => unawaited(_loadInbox(silent: true)),
      channelSuffix: 'inbox-in',
    );
    _updateChannel = widget.chatRepository.watchMessageUpdates(
      userId,
      (updated) {
        if (!mounted || updated.readAt == null) return;
        final idx = _conversations.indexWhere(
          (c) => c.peer.id == updated.recipientId && c.lastMessageIsMine,
        );
        if (idx == -1) {
          unawaited(_loadInbox(silent: true));
          return;
        }
        final next = List<ChatConversationSummary>.from(_conversations);
        next[idx] = next[idx].copyWith(lastMessageReadAt: updated.readAt);
        setState(() => _conversations = next);
      },
      channelSuffix: 'inbox-upd',
    );
  }

  Future<void> _loadInbox({bool silent = false}) async {
    final myId = _myId;
    if (myId != _loadedUserId) {
      _resetForUserChange(myId);
      silent = false;
    }
    final epoch = ++_loadEpoch;
    _syncSubscriptions(myId);

    if (myId == null) {
      if (mounted) {
        setState(() {
          _conversations = const <ChatConversationSummary>[];
          _suggestedProfiles = const <AppProfile>[];
          _isLoading = false;
        });
        _emitUnreadCount(const <ChatConversationSummary>[]);
      }
      return;
    }

    if (!silent && mounted) {
      setState(() => _isLoading = true);
    }

    try {
      final results = await Future.wait<dynamic>(<Future<dynamic>>[
        widget.chatRepository.getConversations(myId),
        widget.profileRepository.getAllProfiles(limit: 25),
      ]);
      if (!mounted || epoch != _loadEpoch || _myId != myId) return;
      final conversations = results[0] as List<ChatConversationSummary>;
      final allProfiles = results[1] as List<AppProfile>;
      final peerIds = conversations.map((c) => c.peer.id).toSet();
      final suggested = allProfiles
          .where((p) => p.id != myId && !peerIds.contains(p.id))
          .take(10)
          .toList(growable: false);
      setState(() {
        _conversations = conversations;
        _suggestedProfiles = suggested;
        _isLoading = false;
      });
      _syncTypingChannels(myId, conversations);
      _emitUnreadCount(conversations);
    } catch (_) {
      if (mounted && epoch == _loadEpoch && _myId == myId) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _syncTypingChannels(
    String myId,
    List<ChatConversationSummary> conversations,
  ) {
    for (final convo in conversations) {
      final peerId = convo.peer.id;
      if (_typingChannels.containsKey(peerId)) continue;
      try {
        final channel = widget.chatRepository.watchTyping(
          userA: myId,
          userB: peerId,
          onTyping: (senderId, isTyping) {
            if (!mounted || senderId != peerId) return;
            _typingTimers[peerId]?.cancel();
            if (isTyping) {
              setState(() => _typingPeerIds.add(peerId));
              _typingTimers[peerId] = Timer(const Duration(seconds: 3), () {
                if (mounted) {
                  setState(() => _typingPeerIds.remove(peerId));
                }
              });
            } else {
              setState(() => _typingPeerIds.remove(peerId));
            }
          },
        );
        _typingChannels[peerId] = channel;
      } catch (_) {}
    }
  }

  void _onSearchChanged(String raw) {
    final query = raw.trim();
    setState(() => _query = query);
    _searchDebounce?.cancel();
    if (query.isEmpty) {
      setState(() {
        _searchProfiles = const <AppProfile>[];
        _isSearching = false;
      });
      return;
    }
    setState(() => _isSearching = true);
    _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final found = await widget.profileRepository.searchProfiles(
          query: query,
          limit: 20,
        );
        if (!mounted || _query != query) return;
        final myId = _myId;
        setState(() {
          _searchProfiles =
              found.where((p) => p.id != myId).toList(growable: false);
          _isSearching = false;
        });
      } catch (_) {
        if (mounted && _query == query) {
          setState(() => _isSearching = false);
        }
      }
    });
  }

  Future<void> _openThread(AppProfile peer, {UserPresence? presence}) async {
    if (!await widget.onEnsureSignedIn() || !mounted) return;
    // Optimistically clear unread highlight right as the user opens the chat.
    final idx = _conversations.indexWhere((c) => c.peer.id == peer.id);
    if (idx != -1 && _conversations[idx].unreadCount > 0) {
      final next = List<ChatConversationSummary>.from(_conversations);
      next[idx] = next[idx].copyWith(unreadCount: 0);
      setState(() => _conversations = next);
      _emitUnreadCount(next);
    }

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatThreadPage(
          peer: peer,
          chatRepository: widget.chatRepository,
          authRepository: widget.authRepository,
          profileRepository: widget.profileRepository,
          initialPresence: presence,
        ),
      ),
    );
    if (mounted) {
      await _loadInbox(silent: true);
    }
  }

  String _formatRelativeTime(DateTime timestamp) {
    final diff = DateTime.now().difference(timestamp);
    if (diff.inMinutes < 1) return 'now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';
    return '${(diff.inDays / 7).floor()}w';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final myProfile = widget.feedViewModel.currentProfile;
    final queryLower = _query.toLowerCase();

    final filteredConversations = queryLower.isEmpty
        ? _conversations
        : _conversations.where((c) {
            return c.peer.primaryLabel.toLowerCase().contains(queryLower) ||
                c.peer.handleLabel.toLowerCase().contains(queryLower) ||
                c.lastMessage.toLowerCase().contains(queryLower);
          }).toList(growable: false);

    final existingPeerIds = _conversations.map((c) => c.peer.id).toSet();
    final newChatMatches = _query.isEmpty
        ? const <AppProfile>[]
        : _searchProfiles
            .where((p) => !existingPeerIds.contains(p.id))
            .toList(growable: false);

    return Scaffold(
      body: FrostedBackdrop(
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                    child: SizedBox(
                      height: 40,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: GestureDetector(
                              onTap: widget.onOpenProfileTab,
                              onLongPress: widget.onLongPressAccount,
                              child: UserAvatar(
                                name: myProfile?.primaryLabel ?? 'Me',
                                avatarUrl: myProfile?.avatarUrl,
                                radius: 17,
                              ),
                            ),
                          ),
                          Text(
                            'Chat',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontSize: 18,
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                    child: FrostedGlassSurface(
                      borderRadius: 999,
                      blurSigma: 16,
                      tintColor:
                          isDark ? const Color(0xFF141519) : Colors.white,
                      backgroundOpacity: isDark ? 0.80 : 0.90,
                      showShadow: false,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: SizedBox(
                        height: 44,
                        child: Row(
                          children: [
                            Icon(
                              Icons.search_rounded,
                              size: 20,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                onChanged: _onSearchChanged,
                                decoration: InputDecoration(
                                  hintText: 'Search',
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  filled: false,
                                  isDense: true,
                                  hintStyle:
                                      theme.textTheme.bodyMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                            if (_query.isNotEmpty)
                              IconButton(
                                tooltip: 'Clear search',
                                onPressed: () {
                                  _searchController.clear();
                                  _onSearchChanged('');
                                },
                                icon: Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _loadInbox,
                      child: _myId == null
                          ? ListView(
                              padding: const EdgeInsets.all(28),
                              children: [
                                const SizedBox(height: 64),
                                Icon(
                                  Icons.chat_bubble_outline_rounded,
                                  size: 38,
                                  color: scheme.onSurfaceVariant,
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  'Sign in to chat',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Message anyone on OpenCampus directly.',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Center(
                                  child: FilledButton(
                                    onPressed: () async {
                                      final ok =
                                          await widget.onEnsureSignedIn();
                                      if (ok && mounted) await _loadInbox();
                                    },
                                    child: const Text('Sign in'),
                                  ),
                                ),
                              ],
                            )
                          : _isLoading
                              ? const ChatsSkeletonList()
                              : Builder(
                                  builder: (context) {
                                    final rows = <Widget>[];
                                    if (filteredConversations.isNotEmpty) {
                                      for (final convo
                                          in filteredConversations) {
                                        rows.add(
                                          _ConversationTile(
                                            summary: convo,
                                            isTyping: _typingPeerIds
                                                .contains(convo.peer.id),
                                            timeLabel: _formatRelativeTime(
                                              convo.lastMessageAt,
                                            ),
                                            onTap: () => _openThread(
                                              convo.peer,
                                              presence: convo.presence,
                                            ),
                                          ),
                                        );
                                      }
                                    }
                                    if (_query.isNotEmpty) {
                                      if (_isSearching) {
                                        rows.add(
                                          const Padding(
                                            padding: EdgeInsets.all(20),
                                            child: Center(
                                              child: SizedBox(
                                                width: 22,
                                                height: 22,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                ),
                                              ),
                                            ),
                                          ),
                                        );
                                      } else if (newChatMatches.isNotEmpty) {
                                        rows.add(
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              16,
                                              18,
                                              16,
                                              8,
                                            ),
                                            child: Text(
                                              'Start a new chat',
                                              style: theme.textTheme.titleSmall
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        );
                                        for (final person in newChatMatches) {
                                          rows.add(
                                            _SuggestedUserTile(
                                              profile: person,
                                              onChatTap: () =>
                                                  _openThread(person),
                                            ),
                                          );
                                        }
                                      } else if (filteredConversations
                                          .isEmpty) {
                                        rows.add(
                                          EmptyStateView(
                                            icon: Icons.search_off_rounded,
                                            title: 'No matches found',
                                            subtitle:
                                                'No chats or people found for "$_query".',
                                            actionLabel: 'Clear search',
                                            onAction: () {
                                              _searchController.clear();
                                              _onSearchChanged('');
                                            },
                                          ),
                                        );
                                      }
                                    } else if (_conversations.isEmpty) {
                                      rows.add(
                                        const EmptyStateView(
                                          icon:
                                              Icons.chat_bubble_outline_rounded,
                                          title: 'Your inbox is empty',
                                          subtitle:
                                              'Conversations you have will show up here.',
                                          padding: EdgeInsets.fromLTRB(
                                            24,
                                            28,
                                            24,
                                            28,
                                          ),
                                        ),
                                      );
                                      rows.add(
                                        Divider(
                                          height: 1,
                                          indent: 16,
                                          endIndent: 16,
                                          color: scheme.outlineVariant,
                                        ),
                                      );
                                      if (_suggestedProfiles.isNotEmpty) {
                                        rows.add(
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              16,
                                              18,
                                              16,
                                              10,
                                            ),
                                            child: Text(
                                              'Suggested',
                                              style: theme.textTheme.titleSmall
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 16,
                                              ),
                                            ),
                                          ),
                                        );
                                        for (final person
                                            in _suggestedProfiles) {
                                          rows.add(
                                            _SuggestedUserTile(
                                              profile: person,
                                              onChatTap: () =>
                                                  _openThread(person),
                                            ),
                                          );
                                        }
                                      }
                                    }
                                    return ListView.builder(
                                      key: const PageStorageKey<String>(
                                        'chats-inbox-scroll',
                                      ),
                                      cacheExtent: 600,
                                      addAutomaticKeepAlives: false,
                                      padding: const EdgeInsets.fromLTRB(
                                        0,
                                        0,
                                        0,
                                        120,
                                      ),
                                      itemCount: rows.length,
                                      itemBuilder: (_, index) => rows[index],
                                    );
                                  },
                                ),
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

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.summary,
    required this.timeLabel,
    required this.onTap,
    this.isTyping = false,
  });

  final ChatConversationSummary summary;
  final String timeLabel;
  final VoidCallback onTap;
  final bool isTyping;

  String _unreadLabel(int count) {
    if (count <= 1) return '1 new message';
    if (count <= 3) return '$count new messages';
    return '4+ new messages';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final online = summary.isPeerOnline;
    final unread = summary.hasUnread;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                UserAvatar(
                  name: summary.peer.primaryLabel,
                  avatarUrl: summary.peer.avatarUrl,
                  radius: 24,
                ),
                if (online)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: const Color(0xFF22C55E),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: theme.scaffoldBackgroundColor,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
              ],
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
                          summary.peer.primaryLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight:
                                unread ? FontWeight.w800 : FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      if (summary.peer.hasBadge) ...[
                        const SizedBox(width: 4),
                        RoleBadge(profile: summary.peer, compact: true),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isTyping
                              ? 'typing...'
                              : (unread
                                  ? _unreadLabel(summary.unreadCount)
                                  : summary.previewText),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isTyping
                                ? const Color(0xFF22C55E)
                                : (unread
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant),
                            fontWeight: (isTyping || unread)
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (summary.isLastMessageSeen) ...[
                        const SizedBox(width: 6),
                        Text(
                          'Seen',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.secondary,
                            fontWeight: FontWeight.w600,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  timeLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: unread ? scheme.onSurface : scheme.onSurfaceVariant,
                    fontWeight: unread ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
                if (unread) ...[
                  const SizedBox(height: 5),
                  Container(
                    key: ValueKey<String>('chat-unread-${summary.peer.id}'),
                    constraints: const BoxConstraints(
                      minWidth: 18,
                      minHeight: 18,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3B82F6),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      summary.unreadCount > 99
                          ? '99+'
                          : '${summary.unreadCount}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        height: 1.0,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SuggestedUserTile extends StatelessWidget {
  const _SuggestedUserTile({
    required this.profile,
    required this.onChatTap,
  });

  final AppProfile profile;
  final VoidCallback onChatTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          UserAvatar(
            name: profile.primaryLabel,
            avatarUrl: profile.avatarUrl,
            radius: 23,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        profile.primaryLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    if (profile.hasBadge) ...[
                      const SizedBox(width: 4),
                      RoleBadge(profile: profile, compact: true),
                    ],
                  ],
                ),
                Text(
                  profile.handleLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FilledButton.tonal(
            onPressed: onChatTap,
            style: FilledButton.styleFrom(
              backgroundColor:
                  isDark ? const Color(0xFF2B313B) : const Color(0xFFE9ECF1),
              foregroundColor: scheme.onSurface,
              minimumSize: const Size(74, 34),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: const StadiumBorder(),
              textStyle: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('Chat'),
          ),
        ],
      ),
    );
  }
}
