import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_campus/data/repositories/auth_repository.dart';
import 'package:open_campus/data/repositories/feed_repository.dart';
import 'package:open_campus/domain/models/activity_notification.dart';
import 'package:open_campus/domain/models/app_profile.dart';
import 'package:open_campus/domain/models/media_kind.dart';
import 'package:open_campus/domain/models/post.dart';
import 'package:open_campus/ui/core/theme/app_theme.dart';
import 'package:open_campus/ui/core/widgets/frosted_glass.dart';
import 'package:open_campus/ui/features/feed/view_models/feed_view_model.dart';
import 'package:open_campus/ui/features/feed/views/feed_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeAuthRepository extends Fake implements AuthRepository {
  @override
  Stream<AuthState> get authChanges => const Stream<AuthState>.empty();

  @override
  User? get currentUser => null;

  @override
  bool get isSignedIn => false;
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
  Future<void> removeRealtimeChannel(RealtimeChannel channel) async {}

  @override
  Future<void> markAllNotificationsRead() async {}
}

void main() {
  testWidgets(
    'Frosted glass widgets use real-time BackdropFilter and fall back on high contrast',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const FrostedBackdrop(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: Column(
                children: <Widget>[
                  FrostedGlassHeader(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Header'),
                    ),
                  ),
                  SizedBox(height: 16),
                  FrostedGlassSurface(
                    blurSigma: 16,
                    padding: EdgeInsets.all(16),
                    child: Text('Frosted Card'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.byType(BackdropFilter), findsNWidgets(2));
      final headerFilter = tester.widget<BackdropFilter>(
        find.byType(BackdropFilter).first,
      );
      expect(headerFilter.filter, isA<ImageFilter>());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const MediaQuery(
            data: MediaQueryData(highContrast: true),
            child: Scaffold(
              body: FrostedGlassSurface(
                padding: EdgeInsets.all(16),
                child: Text('High Contrast Card'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('High Contrast Card'), findsOneWidget);
    },
  );

  testWidgets(
    'frostedMotionDuration respects disableAnimations accessibility setting',
    (WidgetTester tester) async {
      Duration? normalDuration;
      Duration? reducedDuration;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: false),
          child: Builder(
            builder: (BuildContext context) {
              normalDuration = frostedMotionDuration(
                context,
                const Duration(milliseconds: 220),
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(normalDuration, const Duration(milliseconds: 220));

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (BuildContext context) {
              reducedDuration = frostedMotionDuration(
                context,
                const Duration(milliseconds: 220),
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(reducedDuration, Duration.zero);
    },
  );

  testWidgets(
    'Frosted glass controls pass Material accessibility guidelines in light and dark themes',
    (WidgetTester tester) async {
      final handle = tester.ensureSemantics();
      try {
        for (final ThemeData theme in <ThemeData>[
          AppTheme.light(),
          AppTheme.dark(),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: FrostedBackdrop(
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: ListView(
                    padding: const EdgeInsets.all(16),
                    children: <Widget>[
                      FrostedGlassBar(
                        leading: FrostedGlassCircleButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: 'Back',
                          onPressed: () {},
                        ),
                        title: const Text('Campus'),
                        actions: <Widget>[
                          FrostedGlassCircleButton(
                            icon: Icons.tune_rounded,
                            tooltip: 'Filter feed',
                            onPressed: () {},
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 10,
                        children: <Widget>[
                          FrostedPillChip(
                            label: 'Notes',
                            selected: true,
                            onTap: () {},
                          ),
                          FrostedPillChip(
                            label: 'Events',
                            selected: false,
                            onTap: () {},
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const FrostedGlassSheet(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('Sheet content'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        }
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'FeedPage overlays FrostedGlassHeader over scrollable list so posts pass behind it',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const author = AppProfile(
        id: 'u1',
        displayName: 'Aditya Kumar',
        username: 'a8ityakumar',
      );
      final posts = List<Post>.generate(
        8,
        (int index) => Post(
          id: 'p$index',
          authorId: 'u1',
          author: author,
          caption: 'Campus update #$index',
          mediaKind: MediaKind.document,
          mediaUrl: 'https://example.com/doc$index.pdf',
          fileName: 'Notes_$index.pdf',
          createdAt: DateTime.now().subtract(Duration(hours: index + 1)),
        ),
      );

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

      expect(find.byType(FrostedGlassHeader), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(FrostedGlassHeader),
          matching: find.text('All'),
        ),
        findsOneWidget,
      );

      final double initialFirstPostTop =
          tester.getTopLeft(find.text('Campus update #0')).dy;
      final double headerBottom =
          tester.getBottomLeft(find.byType(FrostedGlassHeader)).dy;
      expect(initialFirstPostTop, greaterThanOrEqualTo(headerBottom));

      // Scrolling down slides the merged header (title + filter tabs) up out of view.
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(find.byType(FrostedGlassHeader)).dy,
        lessThanOrEqualTo(0),
      );

      // Scrolling back up moves the merged header down 1:1 with the drag offset.
      final double hiddenTop =
          tester.getTopLeft(find.byType(FrostedGlassHeader)).dy;
      await tester.drag(find.byType(ListView), const Offset(0, 120));
      await tester.pumpAndSettle();
      final double partialTop =
          tester.getTopLeft(find.byType(FrostedGlassHeader)).dy;
      expect(partialTop, greaterThan(hiddenTop));
      expect(partialTop, lessThanOrEqualTo(0));

      // Scrolling further up brings the header all the way back to y = 0.
      await tester.drag(find.byType(ListView), const Offset(0, 180));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(FrostedGlassHeader)).dy, 0);
    },
  );
}
