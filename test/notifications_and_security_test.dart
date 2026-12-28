import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_campus/core/utils/app_error_mapper.dart';
import 'package:open_campus/core/utils/safe_url_launcher.dart';
import 'package:open_campus/data/repositories/auth_repository.dart';
import 'package:open_campus/data/repositories/feed_repository.dart';
import 'package:open_campus/data/repositories/profile_repository.dart';
import 'package:open_campus/domain/models/activity_notification.dart';
import 'package:open_campus/domain/models/app_profile.dart';
import 'package:open_campus/domain/models/media_kind.dart';
import 'package:open_campus/domain/models/post.dart';
import 'package:open_campus/domain/models/user_presence.dart';
import 'package:open_campus/ui/core/theme/app_theme.dart';
import 'package:open_campus/ui/features/auth/view_models/auth_view_model.dart';
import 'package:open_campus/ui/features/feed/view_models/feed_view_model.dart';
import 'package:open_campus/ui/features/home/views/home_shell.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeRealtimeChannel extends Fake implements RealtimeChannel {
  @override
  Future<String> unsubscribe([Duration? timeout]) async => 'ok';
}

class _FakeUser extends Fake implements User {
  _FakeUser(this.id);

  @override
  final String id;

  @override
  String? get email => '$id@campus.edu';
}

class _FakeAuthRepository extends Fake implements AuthRepository {
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();
  User? _user = _FakeUser('u1');
  String? lastResetEmail;

  void setUser(User? user) {
    _user = user;
    _controller.add(
      AuthState(
        user == null ? AuthChangeEvent.signedOut : AuthChangeEvent.signedIn,
        null,
      ),
    );
  }

  @override
  Stream<AuthState> get authChanges => _controller.stream;

  @override
  User? get currentUser => _user;

  @override
  bool get isSignedIn => _user != null;

  @override
  Future<void> resetPasswordForEmail(String email) async {
    lastResetEmail = email;
  }

  Future<void> dispose() => _controller.close();
}

class _FakeProfileRepository extends Fake implements ProfileRepository {
  final List<String> searchedQueries = <String>[];
  int touchPresenceCount = 0;

  @override
  RealtimeChannel watchFollowChanges(void Function() onChanged) =>
      _FakeRealtimeChannel();

  @override
  Future<Set<String>> getFollowingIds(String userId) async => const <String>{};

  @override
  Future<AppProfile?> getProfile(String userId) async {
    if (userId == 'u2') {
      return const AppProfile(
        id: 'u2',
        displayName: 'Riya Sharma',
        username: 'riya',
      );
    }
    return const AppProfile(
      id: 'u1',
      displayName: 'Aditya Kumar',
      username: 'a8ityakumar',
    );
  }

  @override
  Future<List<AppProfile>> getAllProfiles({
    int offset = 0,
    int limit = 50,
  }) async =>
      const <AppProfile>[];

  @override
  Future<List<AppProfile>> searchProfiles({
    required String query,
    int offset = 0,
    int limit = 25,
  }) async {
    searchedQueries.add(query);
    return const <AppProfile>[
      AppProfile(id: 'u2', displayName: 'Riya Sharma', username: 'riya'),
    ];
  }

  @override
  Future<void> touchPresence() async {
    touchPresenceCount += 1;
  }
}

class _FakeFeedRepository extends Fake implements FeedRepository {
  void Function(Map<String, dynamic>)? onRealtimeNotification;
  int unreadCount = 2;
  List<ActivityNotification> notificationsToReturn =
      const <ActivityNotification>[];
  int removedChannels = 0;
  String? lastMarkedReadId;
  bool markedAllRead = false;
  final List<int> requestedOffsets = <int>[];
  final List<String> searchedPostQueries = <String>[];

  late final List<Post> allDbPosts = List<Post>.generate(
    25,
    (index) => Post(
      id: 'p$index',
      authorId: 'u2',
      author: const AppProfile(
        id: 'u2',
        displayName: 'Riya Sharma',
        username: 'riya',
      ),
      caption: 'Lecture summary #$index',
      mediaKind: MediaKind.text,
      createdAt: DateTime.now().subtract(Duration(minutes: index)),
    ),
  );

  @override
  RealtimeChannel watchFeedChanges(void Function() onChanged) =>
      _FakeRealtimeChannel();

  @override
  RealtimeChannel watchUserNotifications(
    String userId,
    void Function(Map<String, dynamic> newRecord) onNotification,
  ) {
    onRealtimeNotification = onNotification;
    return _FakeRealtimeChannel();
  }

  @override
  Future<void> removeRealtimeChannel(RealtimeChannel channel) async {
    removedChannels += 1;
  }

  @override
  Future<int> getUnreadNotificationCount() async => unreadCount;

  @override
  Future<List<ActivityNotification>> getNotifications({
    int offset = 0,
    int limit = FeedRepository.notificationsPageSize,
  }) async =>
      notificationsToReturn;

  @override
  Future<void> markNotificationRead(String notificationId) async {
    lastMarkedReadId = notificationId;
  }

  @override
  Future<void> markAllNotificationsRead() async {
    markedAllRead = true;
  }

  @override
  Future<List<Post>> getPosts({
    MediaKind? mediaKind,
    String? authorId,
    int offset = 0,
    int limit = FeedRepository.defaultPageSize,
  }) async {
    requestedOffsets.add(offset);
    return allDbPosts.skip(offset).take(limit).toList(growable: false);
  }

  @override
  Future<List<Post>> searchPosts({
    required String query,
    int offset = 0,
    int limit = FeedRepository.defaultPageSize,
  }) async {
    searchedPostQueries.add(query);
    return <Post>[allDbPosts.last];
  }
}

void main() {
  test('SafeUrlLauncher restricts links to https:// only', () {
    expect(
      SafeUrlLauncher.parseHttpsUri('https://opencampus.app/notes')?.toString(),
      'https://opencampus.app/notes',
    );
    expect(
      SafeUrlLauncher.parseHttpsUri(
        'github.com/a8ityakumar',
        allowImplicitHttps: true,
      )?.toString(),
      'https://github.com/a8ityakumar',
    );
    expect(SafeUrlLauncher.parseHttpsUri('http://insecure.example'), isNull);
    expect(SafeUrlLauncher.parseHttpsUri('tel:+919999999999'), isNull);
    expect(SafeUrlLauncher.parseHttpsUri('intent://scan/#Intent'), isNull);
    expect(SafeUrlLauncher.parseHttpsUri('file:///etc/passwd'), isNull);
    expect(SafeUrlLauncher.parseHttpsUri('javascript:alert(1)'), isNull);
  });

  test('AppErrorMapper formats 429 rate limits and 401 session errors cleanly',
      () {
    expect(
      AppErrorMapper.friendly(
        const AuthException('rate limit exceeded', statusCode: '429'),
      ),
      contains('Too many requests'),
    );
    expect(
      AppErrorMapper.friendly(
        const PostgrestException(message: 'JWT expired', code: '401'),
      ),
      contains('session expired'),
    );
  });

  test('UserPresence handles visibility toggle, Online (<2m), and Last seen', () {
    final now = DateTime(2026, 12, 19, 18, 30);

    expect(
      UserPresence.fromJson(<String, dynamic>{
        'last_seen_at': now.toUtc().toIso8601String(),
        'show_presence': false,
      }),
      isNull,
    );

    final online = UserPresence.fromJson(<String, dynamic>{
      'last_seen_at': now.subtract(const Duration(seconds: 45)).toUtc().toIso8601String(),
      'show_presence': true,
    })!;
    expect(online.isOnlineAt(now), isTrue);
    expect(online.formatStatus(now), 'Online');

    final fiveMinAgo = UserPresence.fromJson(<String, dynamic>{
      'last_seen_at': now.subtract(const Duration(minutes: 5)).toUtc().toIso8601String(),
      'show_presence': true,
    })!;
    expect(fiveMinAgo.isOnlineAt(now), isFalse);
    expect(fiveMinAgo.formatStatus(now), 'Last seen 5 min ago');
  });

  test('AuthViewModel.sendPasswordReset dispatches reset email cleanly',
      () async {
    final auth = _FakeAuthRepository();
    final vm = AuthViewModel(authRepository: auth);

    final sent = await vm.sendPasswordReset('  student@campus.edu ');
    expect(sent, isTrue);
    expect(auth.lastResetEmail, 'student@campus.edu');
    expect(vm.infoMessage, contains('Password reset link sent'));

    vm.dispose();
    await auth.dispose();
  });

  test(
      'FeedViewModel subscribes to notifications, paginates 20 items, searches server-side, and unsubscribes on sign-out',
      () async {
    final auth = _FakeAuthRepository();
    final profile = _FakeProfileRepository();
    final feed = _FakeFeedRepository();

    final vm = FeedViewModel(
      feedRepository: feed,
      authRepository: auth,
      profileRepository: profile,
    );
    await vm.initialize();

    expect(feed.requestedOffsets, <int>[0]);
    expect(vm.allPosts.length, 20);
    expect(vm.hasMorePosts, isTrue);
    expect(vm.unreadNotificationCount, 2);
    expect(feed.onRealtimeNotification, isNotNull);

    // Realtime incoming like notification increments unread count & emits popup event
    final popups = <ActivityNotification>[];
    final sub = vm.liveNotifications.listen(popups.add);

    feed.onRealtimeNotification!(<String, dynamic>{
      'id': 'notif-1',
      'user_id': 'u1',
      'actor_id': 'u2',
      'type': 'like',
      'post_id': 'p0',
      'is_read': false,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(vm.unreadNotificationCount, 3);
    expect(popups.single.actor.displayName, 'Riya Sharma');
    expect(popups.single.kind, ActivityKind.like);

    // Mark single & all read
    await vm.markNotificationRead(popups.single);
    expect(feed.lastMarkedReadId, 'notif-1');
    expect(vm.unreadNotificationCount, 2);
    await vm.markAllNotificationsRead();
    expect(feed.markedAllRead, isTrue);
    expect(vm.unreadNotificationCount, 0);

    // Pagination loads next page cleanly
    await vm.loadMorePosts();
    expect(feed.requestedOffsets, <int>[0, 20]);
    expect(vm.allPosts.length, 25);
    expect(vm.hasMorePosts, isFalse);

    // Server search runs after debounce
    vm.setSearchQuery('Lecture summary #24');
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(feed.searchedPostQueries, <String>['Lecture summary #24']);
    expect(profile.searchedQueries, <String>['Lecture summary #24']);

    // Logout removes notification channel
    auth.setUser(null);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(feed.removedChannels, greaterThanOrEqualTo(1));

    await sub.cancel();
    vm.dispose();
    await auth.dispose();
  });

  testWidgets('HomeShell shows live popup banner on incoming Realtime notification',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final auth = _FakeAuthRepository();
    final profile = _FakeProfileRepository();
    final feed = _FakeFeedRepository();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: HomeShell(
          authRepository: auth,
          profileRepository: profile,
          feedRepository: feed,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(profile.touchPresenceCount, greaterThanOrEqualTo(1));

    feed.onRealtimeNotification!(<String, dynamic>{
      'id': 'notif-live',
      'user_id': 'u1',
      'actor_id': 'u2',
      'type': 'follow',
      'is_read': false,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Riya Sharma started following you 👤'), findsOneWidget);

    // Advance past 4s auto-dismiss timer so no pending timers leak
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Riya Sharma started following you 👤'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await auth.dispose();
  });

  test(
      'FeedViewModel still emits popup when refresh fetched notification before Realtime INSERT',
      () async {
    final auth = _FakeAuthRepository();
    final profile = _FakeProfileRepository();
    final feed = _FakeFeedRepository();
    final vm = FeedViewModel(
      feedRepository: feed,
      authRepository: auth,
      profileRepository: profile,
    );

    final initialNotif = ActivityNotification(
      id: 'notif-initial',
      kind: ActivityKind.like,
      actor: const AppProfile(
        id: 'u2',
        displayName: 'Riya Sharma',
        username: 'riya',
      ),
      createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
      postId: 'p0',
      isRead: false,
    );
    feed.notificationsToReturn = <ActivityNotification>[initialNotif];
    feed.unreadCount = 1;
    await vm.initialize();

    final popups = <ActivityNotification>[];
    final sub = vm.liveNotifications.listen(popups.add);

    // Initial seeded notification must NOT pop up if Realtime replays it.
    feed.onRealtimeNotification!(<String, dynamic>{
      'id': 'notif-initial',
      'user_id': 'u1',
      'actor_id': 'u2',
      'type': 'like',
      'post_id': 'p0',
      'is_read': false,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(popups, isEmpty);

    // Simulate auto-refresh fetching a brand-new notification BEFORE Realtime fires.
    final raceNotif = ActivityNotification(
      id: 'notif-race',
      kind: ActivityKind.comment,
      actor: const AppProfile(
        id: 'u2',
        displayName: 'Riya Sharma',
        username: 'riya',
      ),
      createdAt: DateTime.now(),
      postId: 'p0',
      isRead: false,
    );
    feed.notificationsToReturn = <ActivityNotification>[raceNotif, initialNotif];
    feed.unreadCount = 2;
    await vm.refresh(silent: true);
    expect(vm.notifications.length, 2);
    expect(vm.unreadNotificationCount, 2);

    // Now Realtime INSERT arrives for notif-race -> popup MUST fire once,
    // without duplicating list entry or double-counting unread badge.
    feed.onRealtimeNotification!(<String, dynamic>{
      'id': 'notif-race',
      'user_id': 'u1',
      'actor_id': 'u2',
      'type': 'comment',
      'post_id': 'p0',
      'is_read': false,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(popups.length, 1);
    expect(popups.single.id, 'notif-race');
    expect(vm.notifications.length, 2);
    expect(vm.unreadNotificationCount, 2);

    // Firing the same event again must NOT show a duplicate popup.
    feed.onRealtimeNotification!(<String, dynamic>{
      'id': 'notif-race',
      'user_id': 'u1',
      'actor_id': 'u2',
      'type': 'comment',
      'post_id': 'p0',
      'is_read': false,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(popups.length, 1);

    await sub.cancel();
    vm.dispose();
    await auth.dispose();
  });
}
