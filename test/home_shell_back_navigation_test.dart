import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_campus/data/repositories/auth_repository.dart';
import 'package:open_campus/data/repositories/feed_repository.dart';
import 'package:open_campus/data/repositories/profile_repository.dart';
import 'package:open_campus/domain/models/activity_notification.dart';
import 'package:open_campus/domain/models/app_profile.dart';
import 'package:open_campus/domain/models/media_kind.dart';
import 'package:open_campus/domain/models/post.dart';
import 'package:open_campus/ui/core/theme/app_theme.dart';
import 'package:open_campus/ui/core/widgets/floating_pill_dock.dart';
import 'package:open_campus/ui/features/explore/views/explore_page.dart';
import 'package:open_campus/ui/features/feed/views/feed_page.dart';
import 'package:open_campus/ui/features/home/views/home_shell.dart';
import 'package:open_campus/ui/features/profile/views/author_profile_page.dart';
import 'package:open_campus/ui/features/profile/views/profile_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeRealtimeChannel extends Fake implements RealtimeChannel {
  @override
  Future<String> unsubscribe([Duration? timeout]) async => 'ok';
}

class _FakeUser extends Fake implements User {
  @override
  String get id => 'u1';

  @override
  String? get email => 'aditya@campus.edu';
}

class _FakeAuthRepository extends Fake implements AuthRepository {
  _FakeAuthRepository(this._user);

  final User? _user;

  @override
  Stream<AuthState> get authChanges => const Stream<AuthState>.empty();

  @override
  User? get currentUser => _user;

  @override
  bool get isSignedIn => _user != null;
}

class _FakeProfileRepository extends Fake implements ProfileRepository {
  static const _me = AppProfile(
    id: 'u1',
    displayName: 'Aditya Kumar',
    username: 'a8ityakumar',
    campusTag: 'ABESIT',
  );

  static const _creator = AppProfile(
    id: 'u2',
    displayName: 'Creator',
    username: 'creator',
    campusTag: 'ABESIT',
  );

  @override
  RealtimeChannel watchFollowChanges(void Function() onChanged) =>
      _FakeRealtimeChannel();

  @override
  Future<Set<String>> getFollowingIds(String userId) async => const <String>{};

  @override
  Future<AppProfile?> getProfile(String userId) async {
    return userId == 'u2' ? _creator : _me;
  }

  @override
  Future<({int followers, int following})> getFollowCounts(
      String userId) async {
    return (followers: 10, following: 4);
  }

  @override
  Future<List<AppProfile>> getAllProfiles({
    int offset = 0,
    int limit = 50,
  }) async =>
      const <AppProfile>[_me, _creator];
}

class _FakeFeedRepository extends Fake implements FeedRepository {
  _FakeFeedRepository(this._posts);

  final List<Post> _posts;

  @override
  RealtimeChannel watchFeedChanges(void Function() onChanged) =>
      _FakeRealtimeChannel();

  @override
  Future<List<Post>> getPosts({
    MediaKind? mediaKind,
    String? authorId,
    int offset = 0,
    int limit = FeedRepository.defaultPageSize,
  }) async {
    if (offset > 0) return const <Post>[];
    if (authorId != null) {
      return _posts
          .where((post) => post.authorId == authorId)
          .toList(growable: false);
    }
    return _posts;
  }

  @override
  Future<List<Post>> getBookmarkedPosts({
    int offset = 0,
    int limit = FeedRepository.defaultPageSize,
  }) async =>
      const <Post>[];

  @override
  Future<List<ActivityNotification>> getNotifications({
    int offset = 0,
    int limit = FeedRepository.notificationsPageSize,
  }) async =>
      const <ActivityNotification>[];

  @override
  Future<int> getUnreadNotificationCount() async => 0;

  @override
  RealtimeChannel watchUserNotifications(
    String userId,
    void Function(Map<String, dynamic> newRecord) onNotification,
  ) =>
      _FakeRealtimeChannel();

  @override
  Future<void> removeRealtimeChannel(RealtimeChannel channel) async {}

  @override
  Future<void> markAllNotificationsRead() async {}
}

Future<void> _pressSystemBack(WidgetTester tester) async {
  final message = const JSONMethodCodec().encodeMethodCall(
    const MethodCall('popRoute'),
  );
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.navigation.name,
    message,
    (_) {},
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'Back button pops pushed screens first, returns Search/Accounts tabs to Home, then confirms before leaving app',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const me = AppProfile(
      id: 'u1',
      displayName: 'Aditya Kumar',
      username: 'a8ityakumar',
      campusTag: 'ABESIT',
    );
    const creator = AppProfile(
      id: 'u2',
      displayName: 'Creator',
      username: 'creator',
      campusTag: 'ABESIT',
    );
    final posts = <Post>[
      Post(
        id: 'p1',
        authorId: 'u2',
        caption: 'Hello from OpenCampus',
        mediaKind: MediaKind.text,
        createdAt: DateTime.utc(2026, 12, 14),
        author: creator,
      ),
      Post(
        id: 'p2',
        authorId: 'u1',
        caption: 'Owner post',
        mediaKind: MediaKind.text,
        createdAt: DateTime.utc(2026, 12, 14),
        author: me,
      ),
    ];

    var exitAppCalled = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: HomeShell(
          authRepository: _FakeAuthRepository(_FakeUser()),
          profileRepository: _FakeProfileRepository(),
          feedRepository: _FakeFeedRepository(posts),
          onExitApp: () => exitAppCalled = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FeedPage), findsOneWidget);

    // 1. Open a pushed route (AuthorProfilePage) -> Back pops back to Home first.
    await tester.tap(find.text('@creator').first);
    await tester.pumpAndSettle();
    expect(find.byType(AuthorProfilePage), findsOneWidget);

    await _pressSystemBack(tester);
    expect(find.byType(AuthorProfilePage), findsNothing);
    expect(find.text('Do you want to leave the app?'), findsNothing);
    expect(exitAppCalled, isFalse);

    // 2. Switch to Search tab -> Back returns to Home tab.
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingPillDock),
        matching: find.bySemanticsLabel('Search'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ExplorePage), findsOneWidget);

    await _pressSystemBack(tester);
    expect(find.byType(FeedPage), findsOneWidget);
    expect(find.text('Do you want to leave the app?'), findsNothing);
    expect(exitAppCalled, isFalse);

    // 3. Dock has no Account/Space button; tapping top-right DP opens ProfilePage -> Back returns to Home.
    expect(
      find.descendant(
        of: find.byType(FloatingPillDock),
        matching: find.bySemanticsLabel('Space'),
      ),
      findsNothing,
    );
    await tester.tap(find.byKey(const Key('feed-account-dp-button')));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);

    await _pressSystemBack(tester);
    expect(find.byType(ProfilePage), findsNothing);
    expect(find.byType(FeedPage), findsOneWidget);
    expect(find.text('Do you want to leave the app?'), findsNothing);
    expect(exitAppCalled, isFalse);

    // 4. Press Back on Home -> shows exit confirmation; "No" keeps app open.
    await _pressSystemBack(tester);
    expect(find.text('Do you want to leave the app?'), findsOneWidget);

    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(find.text('Do you want to leave the app?'), findsNothing);
    expect(exitAppCalled, isFalse);

    // 5. Press Back on Home again -> tap "Yes" -> closes app.
    await _pressSystemBack(tester);
    expect(find.text('Do you want to leave the app?'), findsOneWidget);

    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(exitAppCalled, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
