import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_campus/data/repositories/auth_repository.dart';
import 'package:open_campus/data/repositories/chat_repository.dart';
import 'package:open_campus/data/repositories/feed_repository.dart';
import 'package:open_campus/data/repositories/profile_repository.dart';
import 'package:open_campus/domain/models/activity_notification.dart';
import 'package:open_campus/domain/models/app_profile.dart';
import 'package:open_campus/domain/models/direct_message.dart';
import 'package:open_campus/domain/models/media_kind.dart';
import 'package:open_campus/domain/models/post.dart';
import 'package:open_campus/domain/models/user_presence.dart';
import 'package:open_campus/ui/core/theme/app_theme.dart';
import 'package:open_campus/ui/features/chats/views/chat_thread_page.dart';
import 'package:open_campus/ui/features/chats/views/chats_page.dart';
import 'package:open_campus/ui/features/feed/view_models/feed_view_model.dart';
import 'package:open_campus/ui/features/profile/views/profile_header_widgets.dart';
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
  final User _user = _FakeUser('u1');

  @override
  Stream<AuthState> get authChanges => _controller.stream;

  @override
  User? get currentUser => _user;

  @override
  bool get isSignedIn => true;

  Future<void> dispose() => _controller.close();
}

class _FakeProfileRepository extends Fake implements ProfileRepository {
  UserPresence? peerPresence;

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
      );

  @override
  Future<List<AppProfile>> getAllProfiles({int limit = 100}) async =>
      const <AppProfile>[
        AppProfile(
          id: 'u2',
          displayName: 'Frappe Ash',
          username: 'frappeash',
        ),
      ];

  @override
  Future<List<AppProfile>> searchProfiles({
    required String query,
    int limit = 25,
  }) async =>
      const <AppProfile>[
        AppProfile(
          id: 'u3',
          displayName: 'Riya Sharma',
          username: 'riya',
        ),
      ];

  @override
  Future<UserPresence?> getUserPresence(
    String userId, {
    bool allowHiddenForOwner = false,
  }) async =>
      peerPresence;
}

class _FakeFeedRepository extends Fake implements FeedRepository {
  @override
  RealtimeChannel watchFeedChanges(void Function() onChanged) =>
      _FakeRealtimeChannel();

  @override
  RealtimeChannel watchUserNotifications(
    String userId,
    void Function(Map<String, dynamic> newRecord) onNotification,
  ) =>
      _FakeRealtimeChannel();

  @override
  Future<void> removeRealtimeChannel(RealtimeChannel channel) async {}

  @override
  Future<int> getUnreadNotificationCount() async => 0;

  @override
  Future<List<ActivityNotification>> getNotifications({
    int offset = 0,
    int limit = FeedRepository.notificationsPageSize,
  }) async =>
      const <ActivityNotification>[];

  @override
  Future<List<Post>> getPosts({
    MediaKind? mediaKind,
    String? authorId,
    int offset = 0,
    int limit = FeedRepository.defaultPageSize,
  }) async =>
      const <Post>[];
}

class _FakeChatRepository extends Fake implements ChatRepository {
  List<ChatConversationSummary> conversations =
      const <ChatConversationSummary>[];
  List<DirectMessage> threadMessages = const <DirectMessage>[];
  void Function(DirectMessage message)? onIncomingMessage;
  void Function(DirectMessage message)? onMessageUpdate;
  final List<String> markedReadPeerIds = <String>[];
  int removedChannels = 0;

  @override
  Future<void> markConversationRead(String peerId) async {
    markedReadPeerIds.add(peerId);
  }

  @override
  RealtimeChannel watchMessageUpdates(
    String userId,
    void Function(DirectMessage message) onUpdate, {
    String? channelSuffix,
  }) {
    onMessageUpdate = onUpdate;
    return _FakeRealtimeChannel();
  }

  @override
  Future<List<ChatConversationSummary>> getConversations(
    String userId, {
    int limit = 200,
  }) async =>
      conversations;

  @override
  Future<List<DirectMessage>> getMessages({
    required String userId,
    required String peerId,
    int limit = 100,
  }) async =>
      threadMessages;

  @override
  Future<DirectMessage> sendMessage({
    required String senderId,
    required String recipientId,
    required String body,
  }) async {
    return DirectMessage(
      id: 'm-sent',
      senderId: senderId,
      recipientId: recipientId,
      body: body.trim(),
      createdAt: DateTime.now(),
    );
  }

  @override
  RealtimeChannel watchIncomingMessages(
    String userId,
    void Function(DirectMessage message) onMessage, {
    String? channelSuffix,
  }) {
    onIncomingMessage = onMessage;
    return _FakeRealtimeChannel();
  }

  @override
  Future<String> removeRealtimeChannel(RealtimeChannel channel) async {
    removedChannels += 1;
    return 'ok';
  }
}

void main() {
  testWidgets('ChatsPage shows empty inbox state and Suggested users',
      (WidgetTester tester) async {
    final auth = _FakeAuthRepository();
    final profile = _FakeProfileRepository();
    final feed = _FakeFeedRepository();
    final chat = _FakeChatRepository();
    final vm = FeedViewModel(
      feedRepository: feed,
      authRepository: auth,
      profileRepository: profile,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: ChatsPage(
          authRepository: auth,
          profileRepository: profile,
          chatRepository: chat,
          feedViewModel: vm,
          onEnsureSignedIn: () async => true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chat'), findsNWidgets(2)); // header title + Suggested btn
    expect(find.text('Your inbox is empty'), findsOneWidget);
    expect(find.text('Suggested'), findsOneWidget);
    expect(find.text('Frappe Ash'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(chat.removedChannels, greaterThanOrEqualTo(1));
    vm.dispose();
    await auth.dispose();
  });

  testWidgets(
      'ChatThreadPage renders Online status, sends messages, and appends realtime incoming DM',
      (WidgetTester tester) async {
    final auth = _FakeAuthRepository();
    final profile = _FakeProfileRepository()
      ..peerPresence = UserPresence(
        lastSeenAt: DateTime.now().subtract(const Duration(seconds: 20)),
        showPresence: true,
      );
    final chat = _FakeChatRepository()
      ..threadMessages = <DirectMessage>[
        DirectMessage(
          id: 'm1',
          senderId: 'u2',
          recipientId: 'u1',
          body: 'Hey, notes bhej de',
          createdAt: DateTime.now().subtract(const Duration(minutes: 2)),
        ),
      ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: ChatThreadPage(
          peer: const AppProfile(
            id: 'u2',
            displayName: 'Riya Sharma',
            username: 'riya',
          ),
          chatRepository: chat,
          authRepository: auth,
          profileRepository: profile,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Hey, notes bhej de'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Sending now');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(find.text('Sending now'), findsOneWidget);

    // Incoming realtime message from peer appears without refresh
    chat.onIncomingMessage!(
      DirectMessage(
        id: 'm2',
        senderId: 'u2',
        recipientId: 'u1',
        body: 'Thanks!',
        createdAt: DateTime.now(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Thanks!'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(chat.removedChannels, greaterThanOrEqualTo(1));
    await auth.dispose();
  });

  testWidgets(
      'ChatsPage shows role badge, unread count badge, and Seen status',
      (WidgetTester tester) async {
    final auth = _FakeAuthRepository();
    final profile = _FakeProfileRepository();
    final feed = _FakeFeedRepository();
    final reportedUnreads = <int>[];
    final chat = _FakeChatRepository()
      ..conversations = <ChatConversationSummary>[
        ChatConversationSummary(
          peer: const AppProfile(
            id: 'u2',
            displayName: 'Aditya Owner',
            username: 'a8ityakumar',
            role: ProfileRole.owner,
            isVerified: true,
          ),
          lastMessage: 'Kal milte hain',
          lastMessageAt: DateTime.now().subtract(const Duration(minutes: 2)),
          lastMessageIsMine: false,
          unreadCount: 3,
        ),
        ChatConversationSummary(
          peer: const AppProfile(
            id: 'u3',
            displayName: 'Riya Sharma',
            username: 'riya',
            isVerified: true,
          ),
          lastMessage: 'Notes bhej diye',
          lastMessageAt: DateTime.now().subtract(const Duration(minutes: 10)),
          lastMessageIsMine: true,
          lastMessageReadAt:
              DateTime.now().subtract(const Duration(minutes: 5)),
        ),
      ];
    final vm = FeedViewModel(
      feedRepository: feed,
      authRepository: auth,
      profileRepository: profile,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: ChatsPage(
          authRepository: auth,
          profileRepository: profile,
          chatRepository: chat,
          feedViewModel: vm,
          onEnsureSignedIn: () async => true,
          onUnreadCountChanged: reportedUnreads.add,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('role-badge-gold')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('role-badge-blue')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('chat-unread-u2')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Seen'), findsOneWidget);
    expect(reportedUnreads.last, 3);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    vm.dispose();
    await auth.dispose();
  });

  testWidgets(
      'ChatThreadPage shows role badge, calls markConversationRead, and updates Seen live',
      (WidgetTester tester) async {
    final auth = _FakeAuthRepository();
    final profile = _FakeProfileRepository();
    final chat = _FakeChatRepository()
      ..threadMessages = <DirectMessage>[
        DirectMessage(
          id: 'm-mine',
          senderId: 'u1',
          recipientId: 'u2',
          body: 'Are you free?',
          createdAt: DateTime.now().subtract(const Duration(minutes: 8)),
        ),
      ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: ChatThreadPage(
          peer: const AppProfile(
            id: 'u2',
            displayName: 'Aditya Owner',
            username: 'a8ityakumar',
            role: ProfileRole.owner,
            isVerified: true,
          ),
          chatRepository: chat,
          authRepository: auth,
          profileRepository: profile,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('role-badge-gold')), findsOneWidget);
    expect(chat.markedReadPeerIds, <String>['u2']);
    expect(find.textContaining('Seen'), findsNothing);

    // Realtime UPDATE marks my sent message as read 5 minutes ago
    chat.onMessageUpdate!(
      DirectMessage(
        id: 'm-mine',
        senderId: 'u1',
        recipientId: 'u2',
        body: 'Are you free?',
        createdAt: DateTime.now().subtract(const Duration(minutes: 8)),
        readAt: DateTime.now().subtract(const Duration(minutes: 5)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Seen 5m ago'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await auth.dispose();
  });

  testWidgets(
      'ChatsPage never shows unread bubble on a conversation where my message is latest',
      (WidgetTester tester) async {
    final auth = _FakeAuthRepository();
    final profile = _FakeProfileRepository();
    final feed = _FakeFeedRepository();
    final reportedUnreads = <int>[];
    final chat = _FakeChatRepository()
      ..conversations = <ChatConversationSummary>[
        ChatConversationSummary(
          peer: const AppProfile(
            id: 'u2',
            displayName: 'Riya Sharma',
            username: 'riya',
          ),
          lastMessage: 'Hello!',
          lastMessageAt: DateTime.now(),
          lastMessageIsMine: true,
          unreadCount: 2, // Simulate stale unread incoming rows from before reply.
        ),
      ];
    final vm = FeedViewModel(
      feedRepository: feed,
      authRepository: auth,
      profileRepository: profile,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: ChatsPage(
          authRepository: auth,
          profileRepository: profile,
          chatRepository: chat,
          feedViewModel: vm,
          onEnsureSignedIn: () async => true,
          onUnreadCountChanged: reportedUnreads.add,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('chat-unread-u2')), findsNothing);
    expect(reportedUnreads.last, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    vm.dispose();
    await auth.dispose();
  });

  testWidgets('ProfileBannerHeader shows Message button only on other profiles',
      (WidgetTester tester) async {
    var tapped = false;
    const peer = AppProfile(
      id: 'u2',
      displayName: 'Riya Sharma',
      username: 'riya',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProfileBannerHeader(
              profile: peer,
              followerCount: 12,
              followingCount: 5,
              isOwnProfile: false,
              onPrimaryAction: () {},
              onMessageTap: () => tapped = true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Message'), findsOneWidget);
    await tester.tap(find.text('Message'));
    expect(tapped, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProfileBannerHeader(
              profile: peer,
              followerCount: 12,
              followingCount: 5,
              isOwnProfile: true,
              onPrimaryAction: () {},
              onMessageTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Message'), findsNothing);
  });
}
