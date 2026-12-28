import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_campus/data/repositories/auth_repository.dart';
import 'package:open_campus/data/repositories/feed_repository.dart';
import 'package:open_campus/data/repositories/profile_repository.dart';
import 'package:open_campus/domain/models/activity_notification.dart';
import 'package:open_campus/domain/models/app_profile.dart';
import 'package:open_campus/domain/models/media_kind.dart';
import 'package:open_campus/domain/models/post.dart';
import 'package:open_campus/ui/core/theme/app_theme.dart';
import 'package:open_campus/ui/features/explore/views/explore_page.dart';
import 'package:open_campus/ui/features/feed/view_models/feed_view_model.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeRealtimeChannel extends Fake implements RealtimeChannel {
  @override
  Future<String> unsubscribe([Duration? timeout]) async => 'ok';
}

class _FakeUser extends Fake implements User {
  @override
  String get id => 'u1';
}

class _FakeAuthRepository extends Fake implements AuthRepository {
  @override
  Stream<AuthState> get authChanges => const Stream<AuthState>.empty();

  @override
  User? get currentUser => _FakeUser();

  @override
  bool get isSignedIn => true;
}

class _FakeProfileRepository extends Fake implements ProfileRepository {
  static const _me = AppProfile(
    id: 'u1',
    displayName: 'Aditya Kumar',
    username: 'a8ityakumar',
    campusTag: 'ABESIT',
    role: ProfileRole.owner,
    isVerified: true,
  );

  static const _riya = AppProfile(
    id: 'u2',
    displayName: 'Riya Sharma',
    username: 'riya',
    campusTag: 'IITD',
  );

  @override
  RealtimeChannel watchFollowChanges(void Function() onChanged) =>
      _FakeRealtimeChannel();

  @override
  Future<Set<String>> getFollowingIds(String userId) async => const <String>{};

  @override
  Future<AppProfile?> getProfile(String userId) async =>
      userId == 'u2' ? _riya : _me;

  @override
  Future<List<AppProfile>> getAllProfiles({
    int offset = 0,
    int limit = 50,
  }) async =>
      const <AppProfile>[_me, _riya];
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
  }) async =>
      offset > 0 ? const <Post>[] : _posts;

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

void main() {
  testWidgets(
      'ExplorePage renders minimal Search bar, Explore/College/Accounts/Posts underline tabs, highlights, and passes a11y checks',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final handle = tester.ensureSemantics();
    try {
      const me = AppProfile(
        id: 'u1',
        displayName: 'Aditya Kumar',
        username: 'a8ityakumar',
        campusTag: 'ABESIT',
        role: ProfileRole.owner,
        isVerified: true,
      );
      const riya = AppProfile(
        id: 'u2',
        displayName: 'Riya Sharma',
        username: 'riya',
        campusTag: 'IITD',
      );
      final posts = <Post>[
        Post(
          id: 'p1',
          authorId: 'u1',
          author: me,
          caption: 'Campus design showcase starts Friday',
          mediaKind: MediaKind.text,
          likeCount: 24,
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        ),
        Post(
          id: 'p2',
          authorId: 'u2',
          author: riya,
          caption: 'Robotics lab notes uploaded',
          mediaKind: MediaKind.document,
          fileName: 'Robotics_Notes.pdf',
          likeCount: 9,
          createdAt: DateTime.now().subtract(const Duration(hours: 5)),
        ),
      ];

      final authRepo = _FakeAuthRepository();
      final profileRepo = _FakeProfileRepository();
      final feedRepo = _FakeFeedRepository(posts);
      final viewModel = FeedViewModel(
        feedRepository: feedRepo,
        authRepository: authRepo,
        profileRepository: profileRepo,
      );
      await viewModel.initialize();
      addTearDown(viewModel.dispose);

      var backPressed = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: ExplorePage(
            viewModel: viewModel,
            feedRepository: feedRepo,
            authRepository: authRepo,
            profileRepository: profileRepo,
            onEnsureSignedIn: () async => true,
            onBackPressed: () => backPressed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Search'), findsOneWidget);
      expect(find.text('Explore'), findsOneWidget);
      expect(find.text('College'), findsOneWidget);
      expect(find.text('Accounts'), findsOneWidget);
      expect(find.text('Posts'), findsOneWidget);
      expect(find.text("Today's highlights"), findsOneWidget);
      expect(find.text('#ABESIT'), findsOneWidget);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.tap(find.text('Accounts'));
      await tester.pumpAndSettle();
      expect(find.text('Riya Sharma'), findsOneWidget);
      expect(find.text('Follow'), findsOneWidget);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.tap(find.text('College'));
      await tester.pumpAndSettle();
      expect(find.text('ABESIT'), findsWidgets);

      await tester.tap(find.text('Posts'));
      await tester.pumpAndSettle();
      expect(find.text('Campus design showcase starts Friday'), findsOneWidget);

      await tester.tap(find.byTooltip('Back to Home'));
      await tester.pumpAndSettle();
      expect(find.text("Today's highlights"), findsOneWidget);

      await tester.tap(find.byTooltip('Back to Home'));
      await tester.pumpAndSettle();
      expect(backPressed, isTrue);
    } finally {
      handle.dispose();
    }
  });
}
