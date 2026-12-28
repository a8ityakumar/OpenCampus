import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_campus/data/repositories/profile_repository.dart';
import 'package:open_campus/domain/models/app_profile.dart';
import 'package:open_campus/domain/models/media_kind.dart';
import 'package:open_campus/domain/models/post.dart';
import 'package:open_campus/ui/core/theme/app_theme.dart';
import 'package:open_campus/ui/core/widgets/role_badge.dart';
import 'package:open_campus/ui/features/feed/views/post_card.dart';
import 'package:open_campus/ui/features/profile/views/admin_console_sheet.dart';
import 'package:open_campus/ui/features/profile/views/profile_header_widgets.dart';

class _FakeProfileRepository extends Fake implements ProfileRepository {
  _FakeProfileRepository(this._members);

  List<AppProfile> _members;
  String? lastTargetId;
  ProfileRole? lastAssignedRole;
  bool? lastAssignedVerified;

  @override
  Future<List<AppProfile>> getAllProfiles({
    int offset = 0,
    int limit = 50,
  }) async {
    return _members;
  }

  @override
  Future<AppProfile> setProfileAccess({
    required String targetUserId,
    required ProfileRole role,
    required bool isVerified,
  }) async {
    lastTargetId = targetUserId;
    lastAssignedRole = role;
    lastAssignedVerified = isVerified;
    late AppProfile updatedProfile;
    _members = _members.map((member) {
      if (member.id == targetUserId) {
        updatedProfile = member.copyWith(role: role, isVerified: isVerified);
        return updatedProfile;
      }
      return member;
    }).toList(growable: false);
    return updatedProfile;
  }
}

void main() {
  group('ProfileRole domain model', () {
    test('parses roles and exposes owner/admin/staff privileges cleanly', () {
      expect(ProfileRole.fromDbValue('owner').isOwner, isTrue);
      expect(ProfileRole.fromDbValue('owner').isStaff, isTrue);
      expect(ProfileRole.fromDbValue('admin').isAdmin, isTrue);
      expect(ProfileRole.fromDbValue('admin').isStaff, isTrue);
      expect(ProfileRole.fromDbValue('admin').isOwner, isFalse);
      expect(ProfileRole.fromDbValue('unknown'), ProfileRole.member);
      expect(ProfileRole.fromDbValue(null).isStaff, isFalse);
    });
  });

  group('Role badges and PostCard moderation', () {
    testWidgets(
        'PostCard displays Owner badge, Pinned banner, and staff Pin/Delete buttons with a11y',
        (WidgetTester tester) async {
      final handle = tester.ensureSemantics();
      try {
        var pinTapped = false;
        var deleteTapped = false;

        final post = Post(
          id: 'p-1',
          authorId: 'u-owner',
          author: const AppProfile(
            id: 'u-owner',
            displayName: 'Aditya',
            username: 'a8ityakumar',
            role: ProfileRole.owner,
            isVerified: true,
          ),
          caption: 'Welcome to OpenCampus v1.9!',
          mediaKind: MediaKind.text,
          createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
          isPinned: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: PostCard(
                post: post,
                isOwner: false,
                canModerate: true,
                onToggleLike: () {},
                onOpenComments: () {},
                onTogglePin: () => pinTapped = true,
                onDelete: () => deleteTapped = true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('role-badge-gold')), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Platform Owner')), findsOneWidget);
        expect(find.text('Pinned announcement'), findsOneWidget);
        expect(find.byTooltip('Post options'), findsOneWidget);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        await tester.tap(find.byTooltip('Post options'));
        await tester.pumpAndSettle();
        expect(find.text('Unpin post'), findsOneWidget);
        expect(find.text('Remove post (Moderation)'), findsOneWidget);
        await tester.tap(find.text('Unpin post'));
        await tester.pumpAndSettle();
        expect(pinTapped, isTrue);

        await tester.tap(find.byTooltip('Post options'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Remove post (Moderation)'));
        await tester.tap(find.text('Remove post (Moderation)'));
        await tester.pumpAndSettle();
        expect(deleteTapped, isTrue);
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
        'Owner & Admin use golden scalloped seal badge while verified members use blue badge',
        (WidgetTester tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Column(
                children: const [
                  RoleBadge.fromRole(
                    role: ProfileRole.admin,
                    isVerified: true,
                    compact: true,
                  ),
                  RoleBadge.fromRole(
                    role: ProfileRole.member,
                    isVerified: true,
                    compact: true,
                  ),
                  SizedBox(height: 8),
                  CampusProfileHeroCard(
                    profile: AppProfile(
                      id: 'u-owner',
                      displayName: 'Aditya',
                      username: 'a8ityakumar',
                      role: ProfileRole.owner,
                      isVerified: true,
                    ),
                    postCount: 3,
                    followerCount: 120,
                    followingCount: 15,
                    isOwnProfile: true,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('role-badge-gold')), findsNWidgets(2));
        expect(find.byKey(const ValueKey<String>('role-badge-blue')), findsOneWidget);
        expect(find.bySemanticsLabel('Community Admin'), findsOneWidget);
        expect(find.bySemanticsLabel('Verified profile'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Platform Owner')), findsOneWidget);

        await expectLater(tester, meetsGuideline(textContrastGuideline));
      } finally {
        handle.dispose();
      }
    });
  });

  group('AdminConsoleSheet', () {
    testWidgets(
        'Owner Console lists profiles, updates Admin role & verified status, and meets a11y',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final handle = tester.ensureSemantics();
      final repo = _FakeProfileRepository(const <AppProfile>[
        AppProfile(
          id: 'owner-1',
          displayName: 'Aditya',
          username: 'a8ityakumar',
          role: ProfileRole.owner,
          isVerified: true,
        ),
        AppProfile(
          id: 'student-1',
          displayName: 'Riya Sharma',
          username: 'riya',
          campusTag: 'CSE',
          role: ProfileRole.member,
          isVerified: false,
        ),
      ]);

      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: AdminConsoleSheet(profileRepository: repo),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Owner Console'), findsOneWidget);
        expect(find.text('2 Members'), findsOneWidget);
        expect(find.text('0 Admins'), findsOneWidget);
        expect(find.text('Riya Sharma'), findsOneWidget);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        await tester.tap(find.text('Make Admin'));
        await tester.pumpAndSettle();

        expect(repo.lastTargetId, 'student-1');
        expect(repo.lastAssignedRole, ProfileRole.admin);
        expect(find.text('1 Admins'), findsOneWidget);

        await tester.tap(find.text('Verify profile'));
        await tester.pumpAndSettle();

        expect(repo.lastAssignedVerified, isTrue);
        expect(find.text('2 Verified'), findsOneWidget);
      } finally {
        handle.dispose();
      }
    });
  });
}
