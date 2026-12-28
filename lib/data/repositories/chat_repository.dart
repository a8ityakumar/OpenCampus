import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/models/app_profile.dart';
import '../../domain/models/app_update_config.dart';
import '../../domain/models/direct_message.dart';
import '../../domain/models/user_presence.dart';
import '../models/profile_api_model.dart';
import '../services/supabase_service.dart';
import 'profile_repository.dart';

/// Repository managing direct message conversations, sends, deletes, and realtime updates.
class ChatRepository {
  /// Creates a [ChatRepository].
  ChatRepository({
    required SupabaseService supabaseService,
    required ProfileRepository profileRepository,
  })  : _service = supabaseService,
        _profileRepository = profileRepository;

  final SupabaseService _service;
  final ProfileRepository _profileRepository;

  /// Loads deduplicated conversation summaries for [userId] ordered newest-first,
  /// hydrated with peer profiles and online presence from `user_presence`.
  Future<List<ChatConversationSummary>> getConversations(
    String userId, {
    int limit = 200,
  }) async {
    final rows = await _service.fetchDirectMessagesForUser(
      userId,
      limit: limit,
    );
    if (rows.isEmpty) return const <ChatConversationSummary>[];

    final latestByPeer = <String, DirectMessage>{};
    final unreadByPeer = <String, int>{};
    for (final row in rows) {
      final msg = DirectMessage.fromJson(row);
      final peerId = msg.senderId == userId ? msg.recipientId : msg.senderId;
      if (peerId.isEmpty || peerId == userId) continue;
      latestByPeer.putIfAbsent(peerId, () => msg);
      if (msg.recipientId == userId && msg.readAt == null) {
        unreadByPeer[peerId] = (unreadByPeer[peerId] ?? 0) + 1;
      }
    }

    if (latestByPeer.isEmpty) return const <ChatConversationSummary>[];

    final peerIds = latestByPeer.keys.toList(growable: false);
    final profilesById = <String, AppProfile>{};
    Map<String, UserPresence?> presenceById = const <String, UserPresence?>{};

    // Fetch profiles and presence in two batched parallel queries instead of N+1 per peer.
    await Future.wait<void>(<Future<void>>[
      () async {
        try {
          final profileRows = await _service.fetchProfilesByIds(peerIds);
          for (final row in profileRows) {
            final profile = ProfileApiModel.fromJson(row).toDomain();
            profilesById[profile.id] = profile;
          }
        } catch (_) {
          // Fallback to minimal profile placeholders if lookup temporarily fails.
        }
      }(),
      () async {
        presenceById = await _profileRepository.getUserPresencesByIds(peerIds);
      }(),
    ]);

    final summaries = <ChatConversationSummary>[];
    for (final peerId in peerIds) {
      final msg = latestByPeer[peerId]!;
      final peer = profilesById[peerId] ??
          AppProfile(id: peerId, displayName: 'Member');
      final lastIsMine = msg.senderId == userId;
      summaries.add(
        ChatConversationSummary(
          peer: peer,
          lastMessage: msg.body,
          lastMessageAt: msg.createdAt,
          lastMessageIsMine: lastIsMine,
          presence: presenceById[peerId],
          unreadCount: lastIsMine ? 0 : (unreadByPeer[peerId] ?? 0),
          lastMessageReadAt: lastIsMine ? msg.readAt : null,
        ),
      );
    }

    summaries.sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
    return summaries;
  }

  /// Fetches message history between [userId] and [peerId] ordered oldest-first.
  Future<List<DirectMessage>> getMessages({
    required String userId,
    required String peerId,
    int limit = 100,
  }) async {
    final rows = await _service.fetchConversationMessages(
      userId: userId,
      peerId: peerId,
      limit: limit,
    );
    return rows.map(DirectMessage.fromJson).toList(growable: false);
  }

  /// Sends a direct message from [senderId] to [recipientId].
  Future<DirectMessage> sendMessage({
    required String senderId,
    required String recipientId,
    required String body,
  }) async {
    final trimmed = body.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Message cannot be empty.');
    }
    if (trimmed.length > 2000) {
      throw ArgumentError('Message cannot exceed 2000 characters.');
    }
    final row = await _service.sendDirectMessage(
      senderId: senderId,
      recipientId: recipientId,
      body: trimmed,
    );
    return DirectMessage.fromJson(row);
  }

  /// Deletes a direct message by [messageId] (sender only).
  Future<void> deleteMessage(String messageId) {
    return _service.deleteDirectMessage(messageId);
  }

  /// Marks all unread incoming messages from [peerId] as read.
  Future<void> markConversationRead(String peerId) {
    return _service.markDirectMessagesRead(peerId);
  }

  /// Subscribes to incoming direct messages addressed to [userId].
  RealtimeChannel watchIncomingMessages(
    String userId,
    void Function(DirectMessage message) onMessage, {
    String? channelSuffix,
  }) {
    return _service.subscribeToDirectMessages(
      userId,
      (record) => onMessage(DirectMessage.fromJson(record)),
      channelSuffix: channelSuffix,
    );
  }

  /// Subscribes to read-receipt UPDATE events on direct messages sent by [userId].
  RealtimeChannel watchMessageUpdates(
    String userId,
    void Function(DirectMessage message) onUpdate, {
    String? channelSuffix,
  }) {
    return _service.subscribeToDirectMessageUpdates(
      userId,
      (record) => onUpdate(DirectMessage.fromJson(record)),
      channelSuffix: channelSuffix,
    );
  }

  /// Subscribes to ephemeral typing broadcast events between [userA] and [userB].
  RealtimeChannel watchTyping({
    required String userA,
    required String userB,
    required void Function(String senderId, bool isTyping) onTyping,
  }) {
    return _service.createTypingChannel(
      userA: userA,
      userB: userB,
      onTyping: onTyping,
    );
  }

  /// Broadcasts a typing state over [channel] without writing to the database.
  Future<void> sendTyping({
    required RealtimeChannel channel,
    required String userId,
    required bool isTyping,
  }) async {
    try {
      await channel.sendBroadcastMessage(
        event: 'typing',
        payload: <String, dynamic>{
          'user_id': userId,
          'is_typing': isTyping,
        },
      );
    } catch (_) {}
  }

  /// Loads update configuration from `public.app_config`, or `null` if unavailable.
  Future<AppUpdateConfig?> getAppUpdateConfig() async {
    final row = await _service.fetchAppConfig();
    if (row == null) return null;
    return AppUpdateConfig.fromJson(row);
  }

  /// Removes a previously created Realtime channel.
  Future<String> removeRealtimeChannel(RealtimeChannel channel) {
    return _service.removeRealtimeChannel(channel);
  }
}
