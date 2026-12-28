import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../data/repositories/account_repository.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/chat_repository.dart';
import '../../../../data/repositories/feed_repository.dart';
import '../../../../data/repositories/profile_repository.dart';
import '../../../../domain/models/activity_notification.dart';
import '../../../../domain/models/app_update_config.dart';
import '../../../../domain/models/post.dart';
import '../../../core/widgets/app_update_dialog.dart';
import '../../../core/widgets/floating_pill_dock.dart';
import '../../../core/widgets/frosted_glass.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../auth/views/account_switcher_sheet.dart';
import '../../auth/views/auth_sheet.dart';
import '../../chats/views/chats_page.dart';
import '../../composer/views/composer_sheet.dart';
import '../../explore/views/explore_page.dart';
import '../../feed/view_models/feed_view_model.dart';
import '../../feed/views/feed_page.dart';
import '../../feed/views/post_detail_sheet.dart';
import '../../profile/views/author_profile_page.dart';
import '../../profile/views/profile_page.dart';

/// Root shell with pure pitch-black OLED canvas, swipeable pages, and floating pill dock.
class HomeShell extends StatefulWidget {
  /// Creates a [HomeShell].
  const HomeShell({
    super.key,
    required this.authRepository,
    required this.profileRepository,
    required this.feedRepository,
    this.chatRepository,
    this.accountRepository,
    this.onExitApp,
  });

  /// Repository managing auth sessions.
  final AuthRepository authRepository;

  /// Repository managing user profiles and followers.
  final ProfileRepository profileRepository;

  /// Repository managing posts, uploads, likes, bookmarks, and comments.
  final FeedRepository feedRepository;

  /// Repository managing direct messages and live chat updates.
  final ChatRepository? chatRepository;

  /// Repository managing saved multi-account sessions on this device.
  final AccountRepository? accountRepository;

  /// Optional override invoked when the user confirms exiting the app.
  final VoidCallback? onExitApp;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  late final FeedViewModel _feedViewModel;
  StreamSubscription<AuthState>? _authSub;
  StreamSubscription<ActivityNotification>? _notificationSub;
  Timer? _bannerDismissTimer;
  Timer? _presenceTimer;
  ActivityNotification? _activeBanner;
  AppUpdateConfig? _forceUpdateConfig;
  String? _activeUserId;
  int _unreadEpoch = 0;
  int _selectedIndex = 0;
  int _previousIndex = 0;
  int _unreadChatsCount = 0;
  bool _isExitDialogOpen = false;

  static const List<DockDestination> _baseDestinations = <DockDestination>[
    DockDestination(
      label: 'Home',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
    ),
    DockDestination(
      label: 'Search',
      icon: Icons.search_rounded,
      selectedIcon: Icons.search_rounded,
    ),
  ];

  List<DockDestination> get _destinations => widget.chatRepository != null
      ? <DockDestination>[
          ..._baseDestinations,
          DockDestination(
            label: 'Chats',
            icon: Icons.chat_bubble_outline_rounded,
            selectedIcon: Icons.chat_bubble_rounded,
            badgeCount: _unreadChatsCount,
          ),
        ]
      : _baseDestinations;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activeUserId = widget.authRepository.currentUser?.id;
    _authSub = widget.authRepository.authChanges.listen((_) {
      _handleAuthChanged();
    });
    _feedViewModel = FeedViewModel(
      feedRepository: widget.feedRepository,
      authRepository: widget.authRepository,
      profileRepository: widget.profileRepository,
      accountRepository: widget.accountRepository,
    )..initialize();
    _notificationSub = _feedViewModel.liveNotifications.listen(
      _showNotificationPopup,
    );
    _startPresenceHeartbeat();
    _refreshUnreadChatsCount();
    _checkForAppUpdate();
  }

  void _handleAuthChanged() {
    final nextUserId = widget.authRepository.currentUser?.id;
    if (nextUserId == _activeUserId) return;
    _activeUserId = nextUserId;
    _unreadEpoch += 1;
    _bannerDismissTimer?.cancel();
    if (mounted) {
      setState(() {
        _activeBanner = null;
        _unreadChatsCount = 0;
      });
    } else {
      _activeBanner = null;
      _unreadChatsCount = 0;
    }
    if (nextUserId == null) {
      _stopPresenceHeartbeat();
    } else {
      _startPresenceHeartbeat();
      _refreshUnreadChatsCount();
    }
  }

  Future<void> _checkForAppUpdate() async {
    final chatRepo = widget.chatRepository;
    if (chatRepo == null) return;
    try {
      final config = await chatRepo.getAppUpdateConfig();
      if (!mounted || config == null) return;
      if (config.requiresForceUpdate()) {
        setState(() => _forceUpdateConfig = config);
        return;
      }
      if (config.hasOptionalUpdate()) {
        final shouldShow =
            await AppUpdatePrompt.shouldShowOptional(config.latestVersion);
        if (!mounted || !shouldShow) return;
        await showDialog<void>(
          context: context,
          barrierDismissible: true,
          builder: (dialogContext) => AppUpdatePrompt(
            config: config,
            isForced: false,
            onDismissOptional: () => Navigator.of(dialogContext).pop(),
          ),
        );
      }
    } catch (_) {
      // Never block app launch when offline or app_config is unavailable.
    }
  }

  Future<void> _refreshUnreadChatsCount() async {
    final chatRepo = widget.chatRepository;
    final myId = widget.authRepository.currentUser?.id;
    final epoch = ++_unreadEpoch;
    if (chatRepo == null || myId == null) {
      if (mounted && _unreadChatsCount != 0) {
        setState(() => _unreadChatsCount = 0);
      }
      return;
    }
    try {
      final convos = await chatRepo.getConversations(myId);
      if (!mounted ||
          epoch != _unreadEpoch ||
          widget.authRepository.currentUser?.id != myId) {
        return;
      }
      final total = convos.fold<int>(
        0,
        (sum, c) => sum + (c.hasUnread ? c.unreadCount : 0),
      );
      if (total != _unreadChatsCount) {
        setState(() => _unreadChatsCount = total);
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPresenceHeartbeat();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _stopPresenceHeartbeat();
    }
  }

  void _startPresenceHeartbeat() {
    _presenceTimer?.cancel();
    _touchPresence();
    _presenceTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _touchPresence(),
    );
  }

  void _stopPresenceHeartbeat() {
    _presenceTimer?.cancel();
    _presenceTimer = null;
  }

  Future<void> _touchPresence() async {
    if (!widget.authRepository.isSignedIn) return;
    try {
      await widget.profileRepository.touchPresence();
    } catch (_) {
      // Ignore transient offline errors or test fakes without presence RPC.
    }
  }

  void _showNotificationPopup(ActivityNotification item) {
    if (!mounted) return;
    _bannerDismissTimer?.cancel();
    setState(() => _activeBanner = item);
    _bannerDismissTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _activeBanner?.id == item.id) {
        setState(() => _activeBanner = null);
      }
    });
  }

  Future<void> _handleTapBanner(ActivityNotification item) async {
    _bannerDismissTimer?.cancel();
    setState(() => _activeBanner = null);
    await _feedViewModel.markNotificationRead(item);
    if (!mounted) return;

    if (item.kind == ActivityKind.follow || item.postId == null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AuthorProfilePage(
            author: item.actor,
            feedRepository: widget.feedRepository,
            authRepository: widget.authRepository,
            feedViewModel: _feedViewModel,
            profileRepository: widget.profileRepository,
            chatRepository: widget.chatRepository,
            onEnsureSignedIn: _ensureSignedIn,
          ),
        ),
      );
      return;
    }

    var targetPost = _feedViewModel.allPosts.cast<Post?>().firstWhere(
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
        canModerate: _feedViewModel.currentUserIsStaff,
        onCommentCountDelta: (delta) =>
            _feedViewModel.incrementCommentCount(targetPost!.id, delta),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSub?.cancel();
    _stopPresenceHeartbeat();
    _bannerDismissTimer?.cancel();
    _notificationSub?.cancel();
    _feedViewModel.dispose();
    super.dispose();
  }

  Future<bool> _ensureSignedIn() async {
    if (widget.authRepository.isSignedIn) return true;
    return AuthSheet.show(
      context,
      authRepository: widget.authRepository,
    );
  }

  void _selectTab(int index) {
    if (index == _selectedIndex) return;
    setState(() {
      _previousIndex = _selectedIndex;
      _selectedIndex = index;
    });
  }

  Future<void> _openAccountSwitcher() async {
    final accountRepo = widget.accountRepository;
    if (accountRepo == null) {
      await _ensureSignedIn();
      return;
    }
    final changed = await AccountSwitcherSheet.show(
      context,
      accountRepository: accountRepo,
      authRepository: widget.authRepository,
    );
    if (changed && mounted) {
      await _feedViewModel.refresh();
    }
  }

  Future<void> _openCreateComposer() async {
    if (!await _ensureSignedIn() || !mounted) return;
    final created = await ComposerSheet.show(
      context,
      feedRepository: widget.feedRepository,
    );
    if (created != null && mounted) {
      _feedViewModel.prependPost(created);
      _selectTab(0);
    }
  }

  Future<void> _handleBackPressed() async {
    if (_isExitDialogOpen) return;

    if (_selectedIndex != 0) {
      FocusManager.instance.primaryFocus?.unfocus();
      _selectTab(0);
      return;
    }

    await _confirmExitApp();
  }

  Future<void> _confirmExitApp() async {
    if (_isExitDialogOpen || !mounted) return;
    _isExitDialogOpen = true;
    try {
      final shouldLeave = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          final scheme = Theme.of(dialogContext).colorScheme;
          return AlertDialog(
            backgroundColor: scheme.surfaceContainerHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: scheme.outlineVariant),
            ),
            title: const Text('Leave OpenCampus?'),
            content: const Text('Do you want to leave the app?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('No'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Yes'),
              ),
            ],
          );
        },
      );
      if (shouldLeave == true && mounted) {
        if (widget.onExitApp != null) {
          widget.onExitApp!();
        } else {
          await SystemNavigator.pop(animated: true);
        }
      }
    } finally {
      _isExitDialogOpen = false;
    }
  }

  void _openAccountPage() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfilePage(
          authRepository: widget.authRepository,
          profileRepository: widget.profileRepository,
          feedRepository: widget.feedRepository,
          feedViewModel: _feedViewModel,
          chatRepository: widget.chatRepository,
          accountRepository: widget.accountRepository,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      FeedPage(
        viewModel: _feedViewModel,
        feedRepository: widget.feedRepository,
        authRepository: widget.authRepository,
        profileRepository: widget.profileRepository,
        chatRepository: widget.chatRepository,
        onEnsureSignedIn: _ensureSignedIn,
        onOpenProfileTab: _openAccountPage,
        onLongPressAccount:
            widget.accountRepository != null ? _openAccountSwitcher : null,
        onCreateTap: _openCreateComposer,
      ),
      ExplorePage(
        viewModel: _feedViewModel,
        feedRepository: widget.feedRepository,
        authRepository: widget.authRepository,
        profileRepository: widget.profileRepository,
        chatRepository: widget.chatRepository,
        onEnsureSignedIn: _ensureSignedIn,
        onBackPressed: () => _selectTab(0),
      ),
      if (widget.chatRepository != null)
        ChatsPage(
          authRepository: widget.authRepository,
          profileRepository: widget.profileRepository,
          chatRepository: widget.chatRepository!,
          feedViewModel: _feedViewModel,
          onEnsureSignedIn: _ensureSignedIn,
          onOpenProfileTab: _openAccountPage,
          onLongPressAccount:
              widget.accountRepository != null ? _openAccountSwitcher : null,
          onUnreadCountChanged: (count) {
            if (mounted && count != _unreadChatsCount) {
              setState(() => _unreadChatsCount = count);
            }
          },
        ),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBackPressed();
      },
      child: Scaffold(
        extendBody: true,
        body: FrostedBackdrop(
          child: Stack(
            children: [
              _SlidingTabStack(
                index: _selectedIndex,
                previousIndex: _previousIndex,
                duration: frostedMotionDuration(
                  context,
                  const Duration(milliseconds: 240),
                ),
                children: pages,
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: FloatingPillDock(
                  destinations: _destinations,
                  selectedIndex: _selectedIndex,
                  onSelect: _selectTab,
                  onCreateTap: _openCreateComposer,
                ),
              ),
              if (_activeBanner != null)
                Positioned(
                  top: 0,
                  left: 12,
                  right: 12,
                  child: SafeArea(
                    bottom: false,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: _RealtimeNotificationBanner(
                            notification: _activeBanner!,
                            onTap: () => _handleTapBanner(_activeBanner!),
                            onDismiss: () {
                              _bannerDismissTimer?.cancel();
                              setState(() => _activeBanner = null);
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_forceUpdateConfig != null)
                Positioned.fill(
                  child: AppUpdatePrompt(
                    config: _forceUpdateConfig!,
                    isForced: true,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SlidingTabStack extends StatefulWidget {
  const _SlidingTabStack({
    required this.index,
    required this.previousIndex,
    required this.duration,
    required this.children,
  });

  final int index;
  final int previousIndex;
  final Duration duration;
  final List<Widget> children;

  @override
  State<_SlidingTabStack> createState() => _SlidingTabStackState();
}

class _SlidingTabStackState extends State<_SlidingTabStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  int? _outgoingIndex;
  bool _movingForward = true;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed &&
            _outgoingIndex != null &&
            mounted) {
          setState(() => _outgoingIndex = null);
        }
      });
    _curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void didUpdateWidget(covariant _SlidingTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.index != oldWidget.index) {
      _movingForward = widget.index >= oldWidget.index;
      if (widget.duration == Duration.zero) {
        _outgoingIndex = null;
        _controller.value = 1.0;
      } else {
        _outgoingIndex = oldWidget.index;
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = theme.brightness == Brightness.dark
        ? Colors.black
        : theme.scaffoldBackgroundColor;
    final incomingIndex = widget.index;
    final outgoingIndex = _outgoingIndex;
    final isAnimating = outgoingIndex != null && _controller.isAnimating;

    return ClipRect(
      child: AnimatedBuilder(
        animation: _curved,
        builder: (context, _) {
          final t = _curved.value;
          return Stack(
            fit: StackFit.expand,
            children: [
              for (var i = 0; i < widget.children.length; i++)
                Offstage(
                  key: ValueKey<int>(i),
                  offstage: !(i == incomingIndex ||
                      (isAnimating && i == outgoingIndex)),
                  child: IgnorePointer(
                    ignoring: i != incomingIndex,
                    child: FractionalTranslation(
                      translation: i == incomingIndex
                          ? Offset(
                              isAnimating
                                  ? (_movingForward ? 1.0 - t : -(1.0 - t))
                                  : 0.0,
                              0.0,
                            )
                          : (isAnimating && i == outgoingIndex
                              ? Offset(_movingForward ? -t : t, 0.0)
                              : Offset.zero),
                      child: RepaintBoundary(
                        child: ColoredBox(
                          color: bg,
                          child: TickerMode(
                            enabled: i == incomingIndex,
                            child: widget.children[i],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _RealtimeNotificationBanner extends StatelessWidget {
  const _RealtimeNotificationBanner({
    required this.notification,
    required this.onTap,
    required this.onDismiss,
  });

  final ActivityNotification notification;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final actorName = notification.actor.primaryLabel;

    final String message = switch (notification.kind) {
      ActivityKind.like => '$actorName liked your post ❤️',
      ActivityKind.comment => '$actorName commented on your post 💬',
      ActivityKind.follow => '$actorName started following you 👤',
    };

    return FrostedGlassSurface(
      borderRadius: 18,
      blurSigma: 18,
      tintColor: isDark ? const Color(0xFF15161B) : Colors.white,
      backgroundOpacity: isDark ? 0.72 : 0.86,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      child: Row(
        children: [
          UserAvatar(
            name: actorName,
            avatarUrl: notification.actor.avatarUrl,
            radius: 18,
            decorative: true,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                Text(
                  notification.kind == ActivityKind.follow
                      ? 'Tap to view profile'
                      : 'Tap to open post',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Dismiss notification',
            onPressed: onDismiss,
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
