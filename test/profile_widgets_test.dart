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
import 'package:open_campus/ui/core/utils/count_formatter.dart';
import 'package:open_campus/ui/core/widgets/frosted_glass.dart';
import 'package:open_campus/ui/core/widgets/role_badge.dart';
import 'package:open_campus/ui/features/feed/view_models/feed_view_model.dart';
import 'package:open_campus/ui/features/profile/views/author_profile_page.dart';
import 'package:open_campus/ui/features/profile/views/profile_header_widgets.dart';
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
  @override
  Stream<AuthState> get authChanges => const Stream<AuthState>.empty();

  @override
  User? get currentUser => _FakeUser();

  @override
  bool get isSignedIn => true;
}

class _FakeProfileRepository extends Fake implements ProfileRepository {
  @override
  RealtimeChannel watchFollowChanges(void Function() onChanged) =>
      _FakeRealtimeChannel();

  @override
  Future<Set<String>> getFollowingIds(String userId) async => const <String>{};

  @override
  Future<AppProfile?> getProfile(String userId) async => const AppProfile(
        id: 'u1',
        displayName: 'Aditya Kumar',
        username: 'a8ityakumar',
        campusTag: '18, Ghaziabad, ABESIT',
      );

  @override
  Future<({int followers, int following})> getFollowCounts(
          String userId) async =>
      (followers: 10900, following: 107);
}

class _FakeFeedRepository extends Fake implements FeedRepository {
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
      const <Post>[];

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
  const sampleProfile = AppProfile(
    id: 'u1',
    displayName: 'Aditya Kumar',
    username: 'a8ityakumar',
    campusTag: 'Design • Visual Arts',
    bio: 'Sharing notes, photography, and studio files.',
    websiteUrl: 'opencampus.app',
  );

  final samplePosts = <Post>[
    Post(
      id: 'p1',
      authorId: 'u1',
      author: sampleProfile,
      caption: 'Architecture brief',
      mediaKind: MediaKind.document,
      fileName: 'Design_Brief.pdf',
      fileSizeBytes: 24000,
      createdAt: DateTime(2026, 12, 12),
    ),
    Post(
      id: 'p2',
      authorId: 'u1',
      author: sampleProfile,
      caption: 'Acoustic sketch',
      mediaKind: MediaKind.audio,
      fileName: 'Track_01.mp3',
      createdAt: DateTime(2026, 12, 12),
    ),
  ];

  testWidgets(
      'CampusProfileHeroCard, ProfileSegmentBar, and MediaMosaicGrid render cleanly and pass a11y checks',
      (WidgetTester tester) async {
    final handle = tester.ensureSemantics();
    try {
      var editTapped = false;
      var shareTapped = false;
      var followersTapped = false;
      Post? tappedPost;
      var segment = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: StatefulBuilder(
            builder: (context, setState) {
              return Scaffold(
                body: FrostedBackdrop(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      CampusProfileHeroCard(
                        profile: sampleProfile,
                        postCount: 17,
                        followerCount: 187,
                        followingCount: 315,
                        isOwnProfile: true,
                        onTapFollowers: () => followersTapped = true,
                        onPrimaryAction: () => editTapped = true,
                        onSecondaryAction: () => shareTapped = true,
                      ),
                      const SizedBox(height: 12),
                      ProfileSegmentBar(
                        labels: const <String>['Uploads', 'Files & Media', 'Saved'],
                        selectedIndex: segment,
                        onSelect: (i) => setState(() => segment = i),
                      ),
                      const SizedBox(height: 12),
                      MediaMosaicGrid(
                        posts: samplePosts,
                        onTapPost: (post) => tappedPost = post,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );

      expect(find.text('Aditya Kumar'), findsOneWidget);
      expect(find.text('@a8ityakumar'), findsOneWidget);
      expect(find.text('17'), findsOneWidget);
      expect(find.text('187'), findsOneWidget);
      expect(find.text('315'), findsOneWidget);
      expect(find.text('Edit Profile'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.tap(find.text('Edit Profile'));
      await tester.pump();
      expect(editTapped, isTrue);

      await tester.tap(find.text('Share'));
      await tester.pump();
      expect(shareTapped, isTrue);

      await tester.tap(find.text('187'));
      await tester.pump();
      expect(followersTapped, isTrue);

      await tester.tap(find.text('Files & Media'));
      await tester.pumpAndSettle();
      expect(segment, 1);

      await tester.drag(find.byType(ListView).first, const Offset(0, -180));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Design_Brief.pdf'));
      await tester.pump();
      expect(tappedPost?.id, 'p1');
    } finally {
      handle.dispose();
    }
  });

  testWidgets(
      'CampusProfileHeroCard renders Follow action without Message in light theme with a11y',
      (WidgetTester tester) async {
    final handle = tester.ensureSemantics();
    try {
      var followed = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: FrostedBackdrop(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: CampusProfileHeroCard(
                  profile: sampleProfile,
                  postCount: 2,
                  followerCount: 10900,
                  followingCount: 19,
                  isOwnProfile: false,
                  isFollowing: false,
                  onPrimaryAction: () => followed = true,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Follow'), findsOneWidget);
      expect(find.text('Message'), findsNothing);
      expect(find.text('10.9k'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('10.9k'),
          matching: find.byType(InkWell),
        ),
        findsNothing,
      );

      expect(CountFormatter.compact(10900), '10.9k');
      expect(CountFormatter.compact(11000000), '11M');
      expect(CountFormatter.compact(2000000000), '2B');
      expect(CountFormatter.compact(999), '999');

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.tap(find.text('Follow'));
      await tester.pump();
      expect(followed, isTrue);
    } finally {
      handle.dispose();
    }
  });

  testWidgets(
      'ProfileBannerHeader renders banner, overlapping DP, details, bio bullets, Edit pill, compact counts, and passes a11y checks',
      (WidgetTester tester) async {
    final handle = tester.ensureSemantics();
    try {
      var bannerTapped = false;
      var avatarTapped = false;
      var editTapped = false;
      var followersTapped = false;
      var followingTapped = false;

      const richProfile = AppProfile(
        id: 'u1',
        displayName: 'Aditya',
        username: 'a8ityakumar',
        campusTag: '18, Ghaziabad, ABESIT',
        bio: "I'm a software developer\n• Building OpenCampus\n• Minimal UI",
        websiteUrl: 'github.com/a8ityakumar',
        role: ProfileRole.owner,
        isVerified: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: FrostedBackdrop(
              child: ListView(
                children: [
                  ProfileBannerHeader(
                    profile: richProfile,
                    followerCount: 10900,
                    followingCount: 107,
                    isOwnProfile: true,
                    onBannerTap: () => bannerTapped = true,
                    onAvatarTap: () => avatarTapped = true,
                    onPrimaryAction: () => editTapped = true,
                    onTapFollowers: () => followersTapped = true,
                    onTapFollowing: () => followingTapped = true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Aditya'), findsOneWidget);
      expect(find.text('@a8ityakumar'), findsOneWidget);
      expect(find.byType(RoleBadge), findsNothing);
      expect(find.text('18, Ghaziabad, ABESIT'), findsOneWidget);
      expect(
        find.text(
          "I'm a software developer\n• Building OpenCampus\n• Minimal UI",
        ),
        findsOneWidget,
      );
      expect(find.text('Add banner'), findsOneWidget);
      expect(find.text('github.com/a8ityakumar'), findsOneWidget);
      expect(
        tester
            .getRect(
              find.ancestor(
                of: find.text('Add banner'),
                matching: find.byType(InkWell),
              ),
            )
            .width,
        tester.getSize(find.byType(Scaffold)).width,
      );
      expect(find.text('Edit profile'), findsOneWidget);
      expect(find.text('10.9k'), findsOneWidget);
      expect(find.text('107'), findsOneWidget);

      final screenWidth = tester.getSize(find.byType(Scaffold)).width;
      final avatarRect = tester.getRect(
        find.bySemanticsLabel('Change profile photo'),
      );
      expect(avatarRect.center.dx, greaterThan(screenWidth / 2));

      final bannerBadgeRect = tester.getRect(find.text('Add banner'));
      expect(bannerBadgeRect.center.dx, lessThan(screenWidth / 2));

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.tap(find.text('Add banner'));
      await tester.pump();
      expect(bannerTapped, isTrue);

      await tester.tap(find.bySemanticsLabel('Change profile photo'));
      await tester.pump();
      expect(avatarTapped, isTrue);

      await tester.tap(find.text('Edit profile'));
      await tester.pump();
      expect(editTapped, isTrue);

      await tester.tap(find.text('10.9k'));
      await tester.pump();
      expect(followersTapped, isTrue);

      await tester.tap(find.text('107'));
      await tester.pump();
      expect(followingTapped, isTrue);
    } finally {
      handle.dispose();
    }
  });

  testWidgets(
      'Own AuthorProfilePage enables Edit button and opens Edit Profile sheet',
      (WidgetTester tester) async {
    final authRepo = _FakeAuthRepository();
    final profileRepo = _FakeProfileRepository();
    final feedRepo = _FakeFeedRepository();
    final feedViewModel = FeedViewModel(
      feedRepository: feedRepo,
      authRepository: authRepo,
      profileRepository: profileRepo,
    );
    await feedViewModel.initialize();
    addTearDown(feedViewModel.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: AuthorProfilePage(
          author: sampleProfile,
          feedRepository: feedRepo,
          authRepository: authRepo,
          feedViewModel: feedViewModel,
          profileRepository: profileRepo,
          onEnsureSignedIn: () async => true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bannerRect = tester.getRect(
      find.ancestor(
        of: find.text('Add banner'),
        matching: find.byType(InkWell),
      ),
    );
    expect(bannerRect.top, 0.0);
    expect(find.text('Aditya Kumar'), findsOneWidget);
    expect(find.text('@a8ityakumar'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('@a8ityakumar')).dy,
      greaterThan(tester.getTopLeft(find.text('Aditya Kumar')).dy),
    );

    expect(find.text('Edit profile'), findsOneWidget);
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();

    expect(find.text('Edit Profile'), findsOneWidget);
    expect(find.text('Save Profile'), findsOneWidget);
    expect(find.text('Add Banner'), findsOneWidget);
    expect(find.text('Change Photo'), findsOneWidget);

    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Followers'), findsWidgets);
    expect(find.text('Following'), findsWidgets);
    expect(find.text('Copy Profile Handle'), findsOneWidget);
    expect(find.text('Edit Profile & Banner'), findsNothing);
    expect(find.text('Show online & last seen'), findsNothing);
    expect(find.text('Log Out'), findsNothing);
    expect(find.text('Delete Account'), findsNothing);
  });
}
