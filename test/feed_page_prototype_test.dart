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
import 'package:open_campus/ui/core/widgets/frosted_glass.dart';
import 'package:open_campus/ui/core/widgets/user_avatar.dart';
import 'package:open_campus/ui/features/feed/view_models/feed_view_model.dart';
import 'package:open_campus/ui/features/feed/views/feed_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeAuthRepository extends Fake implements AuthRepository {
  _FakeAuthRepository({this.signedInUser});

  final User? signedInUser;

  @override
  Stream<AuthState> get authChanges => const Stream<AuthState>.empty();

  @override
  User? get currentUser => signedInUser;

  @override
  bool get isSignedIn => signedInUser != null;
}

class _FakeUser extends Fake implements User {
  @override
  String get id => 'u1';

  @override
  String? get email => 'aditya@campus.edu';
}

class _FakeProfileRepository extends Fake implements ProfileRepository {
  @override
  Future<Set<String>> getFollowingIds(String userId) async => const <String>{};

  @override
  Future<AppProfile?> getProfile(String userId) async => const AppProfile(
        id: 'u1',
        displayName: 'Zara Campus',
        username: 'zara',
      );
}

class _FakeFeedRepository extends Fake implements FeedRepository {
  _FakeFeedRepository(this._posts);

  final List<Post> _posts;

  @override
  Future<List<Post>> getPosts({
    MediaKind? mediaKind,
    String? authorId,
    int offset = 0,
    int limit = FeedRepository.defaultPageSize,
  }) async {
    return offset > 0 ? const <Post>[] : _posts;
  }

  @override
  Future<List<ActivityNotification>> getNotifications({
    int offset = 0,
    int limit = FeedRepository.notificationsPageSize,
  }) async {
    return const <ActivityNotification>[];
  }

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

class _FakeRealtimeChannel extends Fake implements RealtimeChannel {
  @override
  Future<String> unsubscribe([Duration? timeout]) async => 'ok';
}

void main() {
  testWidgets(
      'FeedPage prototype renders pitch-black dark mode, All/Images/Documents/Videos underline tabs, and passes a11y checks',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final handle = tester.ensureSemantics();
    try {
      const author = AppProfile(
        id: 'u1',
        displayName: 'Aditya Kumar',
        username: 'a8ityakumar',
      );
      final posts = <Post>[
        Post(
          id: 'p1',
          authorId: 'u1',
          author: author,
          caption: 'Call??',
          mediaKind: MediaKind.document,
          mediaUrl: 'https://example.com/notes.pdf',
          fileName: 'Architecture_Notes.pdf',
          createdAt: DateTime.now().subtract(const Duration(hours: 19)),
          likeCount: 1300000,
          commentCount: 273,
        ),
        Post(
          id: 'p2',
          authorId: 'u1',
          author: author,
          caption: 'Campus reel',
          mediaKind: MediaKind.video,
          mediaUrl: 'https://example.com/tour.mp4',
          fileName: 'tour.mp4',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        ),
      ];

      final feedVm = FeedViewModel(
        feedRepository: _FakeFeedRepository(posts),
        authRepository: _FakeAuthRepository(),
      );
      await feedVm.refresh();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: FeedPage(
            viewModel: feedVm,
            feedRepository: _FakeFeedRepository(posts),
            authRepository: _FakeAuthRepository(),
            onEnsureSignedIn: () async => true,
            onCreateTap: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, Colors.black);
      expect(find.text('OpenCampus'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Images'), findsOneWidget);
      expect(find.text('Documents'), findsOneWidget);
      expect(find.text('Videos'), findsOneWidget);
      expect(find.text('Share something on OpenCampus...'), findsNothing);
      expect(find.text('@a8ityakumar'), findsNWidgets(2));
      expect(find.text('1.3M'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byIcon(Icons.favorite_border_rounded),
          matching: find.byType(FrostedGlassSurface),
        ),
        findsNothing,
      );

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.tap(find.text('Documents'));
      await tester.pumpAndSettle();
      expect(find.text('Architecture_Notes.pdf'), findsOneWidget);
      expect(find.text('tour.mp4'), findsNothing);

      await tester.tap(find.text('Videos'));
      await tester.pumpAndSettle();
      expect(find.text('tour.mp4'), findsOneWidget);
      expect(find.text('Architecture_Notes.pdf'), findsNothing);

      feedVm.dispose();
    } finally {
      handle.dispose();
    }
  });

  testWidgets(
      'Top-right DP button shows signed-in profile avatar and triggers long-press account switcher',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final authRepo = _FakeAuthRepository(signedInUser: _FakeUser());
    final feedRepo = _FakeFeedRepository(const <Post>[]);
    final profileRepo = _FakeProfileRepository();
    final feedVm = FeedViewModel(
      feedRepository: feedRepo,
      authRepository: authRepo,
      profileRepository: profileRepo,
    );
    await feedVm.refresh();

    var longPressed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: FeedPage(
          viewModel: feedVm,
          feedRepository: feedRepo,
          authRepository: authRepo,
          profileRepository: profileRepo,
          onEnsureSignedIn: () async => true,
          onLongPressAccount: () => longPressed = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final dpFinder = find.byKey(const Key('feed-account-dp-button'));
    expect(dpFinder, findsOneWidget);
    final avatar = tester.widget<UserAvatar>(
      find.descendant(of: dpFinder, matching: find.byType(UserAvatar)),
    );
    expect(avatar.name, 'Zara Campus');

    await tester.longPress(dpFinder);
    await tester.pumpAndSettle();
    expect(longPressed, isTrue);

    feedVm.dispose();
  });
}
