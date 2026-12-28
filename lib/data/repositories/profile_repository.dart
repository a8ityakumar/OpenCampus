import 'dart:typed_data';

import 'package:mime/mime.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/models/app_profile.dart';
import '../../domain/models/user_presence.dart';
import '../models/profile_api_model.dart';
import '../services/media_processing_service.dart';
import '../services/supabase_service.dart';

/// Repository responsible for member profiles and follower relationships.
class ProfileRepository {
  /// Creates a [ProfileRepository].
  ProfileRepository({
    required SupabaseService supabaseService,
    MediaProcessingService? mediaProcessingService,
  })  : _service = supabaseService,
        _mediaProcessor =
            mediaProcessingService ?? const MediaProcessingService();

  final SupabaseService _service;
  final MediaProcessingService _mediaProcessor;

  /// Checks whether [username] has never been used by another account.
  Future<bool> isUsernameAvailable({
    required String username,
    String? userId,
  }) {
    return _service.isUsernameAvailable(
      username: username,
      viewerId: userId,
    );
  }

  /// Loads the profile for [userId], or `null` if not yet created.
  Future<AppProfile?> getProfile(String userId) async {
    final json = await _service.fetchProfile(userId);
    if (json == null) return null;
    return ProfileApiModel.fromJson(json).toDomain();
  }

  /// Loads paginated recent member profiles for discovery and starting new chats.
  Future<List<AppProfile>> getAllProfiles({
    int offset = 0,
    int limit = 50,
  }) async {
    final rows = await _service.fetchAllProfiles(offset: offset, limit: limit);
    return rows
        .map((row) => ProfileApiModel.fromJson(row).toDomain())
        .toList(growable: false);
  }

  Future<String> _uploadProfileImage({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final processed = await _mediaProcessor.compressPhoto(
      bytes: bytes,
      fileName: fileName,
      mimeType: lookupMimeType(fileName, headerBytes: bytes.take(32).toList()),
      maxWidth: 1080,
      quality: 80,
    );
    final uploaded = await _service.uploadImageToImageKit(
      bytes: processed.bytes,
      fileName: processed.fileName,
    );
    return uploaded.url;
  }

  /// Updates the signed-in user's profile details and returns the saved [AppProfile].
  Future<AppProfile> saveProfile({
    required String userId,
    required String displayName,
    required String campusTag,
    String bio = '',
    String? statusNote,
    String? websiteUrl,
    String? username,
    Uint8List? avatarBytes,
    String? avatarFileName,
    Uint8List? bannerBytes,
    String? bannerFileName,
    bool clearBanner = false,
  }) async {
    String? avatarUrl;
    if (avatarBytes != null && avatarFileName != null) {
      avatarUrl = await _uploadProfileImage(
        bytes: avatarBytes,
        fileName: avatarFileName,
      );
    }

    String? bannerUrl;
    if (!clearBanner && bannerBytes != null && bannerFileName != null) {
      bannerUrl = await _uploadProfileImage(
        bytes: bannerBytes,
        fileName: bannerFileName,
      );
    }

    final json = await _service.upsertProfile(
      userId: userId,
      displayName: displayName,
      campusTag: campusTag,
      bio: bio,
      statusNote: statusNote,
      websiteUrl: websiteUrl,
      username: username,
      avatarUrl: avatarUrl,
      bannerUrl: bannerUrl,
      clearBannerUrl: clearBanner,
    );
    return ProfileApiModel.fromJson(json).toDomain();
  }

  /// Uploads a new profile banner image (or clears it when bytes are null).
  Future<AppProfile> saveBanner({
    required String userId,
    Uint8List? bannerBytes,
    String? bannerFileName,
  }) async {
    String? bannerUrl;
    if (bannerBytes != null && bannerFileName != null) {
      bannerUrl = await _uploadProfileImage(
        bytes: bannerBytes,
        fileName: bannerFileName,
      );
    }

    final json = await _service.updateBannerUrl(
      userId: userId,
      bannerUrl: bannerUrl,
    );
    return ProfileApiModel.fromJson(json).toDomain();
  }

  /// Saves the floating Instagram-style status note on [userId]'s avatar.
  Future<AppProfile> saveStatusNote({
    required String userId,
    required String statusNote,
  }) async {
    final json = await _service.updateStatusNote(
      userId: userId,
      statusNote: statusNote,
    );
    return ProfileApiModel.fromJson(json).toDomain();
  }

  /// Owner-only update for a member's [role] (`admin` or `member`) and verification.
  Future<AppProfile> setProfileAccess({
    required String targetUserId,
    required ProfileRole role,
    required bool isVerified,
  }) async {
    final json = await _service.setProfileAccess(
      targetUserId: targetUserId,
      role: role.dbValue,
      isVerified: isVerified,
    );
    return ProfileApiModel.fromJson(json).toDomain();
  }

  /// Returns aggregate follower and following counts for [userId].
  Future<({int followers, int following})> getFollowCounts(String userId) {
    return _service.fetchFollowCounts(userId);
  }

  /// Returns the user IDs that [userId] follows (restricted to the signed-in owner).
  Future<Set<String>> getFollowingIds(String userId) async {
    if (userId != _service.currentUser?.id) return const <String>{};
    final ids = await _service.fetchFollowingIds(userId);
    return ids.toSet();
  }

  /// Returns the user IDs that follow [userId] (restricted to the signed-in owner).
  Future<Set<String>> getFollowerIds(String userId) async {
    if (userId != _service.currentUser?.id) return const <String>{};
    final ids = await _service.fetchFollowerIds(userId);
    return ids.toSet();
  }

  /// Loads follower [AppProfile]s for the signed-in account owner only.
  Future<List<AppProfile>> getFollowerProfiles(String userId) async {
    if (userId != _service.currentUser?.id) return const <AppProfile>[];
    final ids = await _service.fetchFollowerIds(userId);
    if (ids.isEmpty) return const <AppProfile>[];
    final rows = await _service.fetchProfilesByIds(ids);
    return rows
        .map((row) => ProfileApiModel.fromJson(row).toDomain())
        .toList(growable: false);
  }

  /// Loads [AppProfile]s followed by the signed-in account owner only.
  Future<List<AppProfile>> getFollowingProfiles(String userId) async {
    if (userId != _service.currentUser?.id) return const <AppProfile>[];
    final ids = await _service.fetchFollowingIds(userId);
    if (ids.isEmpty) return const <AppProfile>[];
    final rows = await _service.fetchProfilesByIds(ids);
    return rows
        .map((row) => ProfileApiModel.fromJson(row).toDomain())
        .toList(growable: false);
  }

  /// Follows [targetUserId] as the currently signed-in user.
  Future<void> followUser(String targetUserId) async {
    final myId = _service.currentUser?.id;
    if (myId == null || myId == targetUserId) return;
    await _service.followUser(followerId: myId, followingId: targetUserId);
  }

  /// Unfollows [targetUserId] as the currently signed-in user.
  Future<void> unfollowUser(String targetUserId) async {
    final myId = _service.currentUser?.id;
    if (myId == null) return;
    await _service.unfollowUser(followerId: myId, followingId: targetUserId);
  }

  /// Subscribes to live changes on `public.follows`.
  RealtimeChannel watchFollowChanges(void Function() onChanged) {
    return _service.subscribeToFollowChanges(onChanged);
  }

  /// Searches member profiles server-side by username, display name, or campus tag.
  Future<List<AppProfile>> searchProfiles({
    required String query,
    int offset = 0,
    int limit = 25,
  }) async {
    final rows = await _service.searchProfilesServer(
      query: query,
      offset: offset,
      limit: limit,
    );
    return rows
        .map((row) => ProfileApiModel.fromJson(row).toDomain())
        .toList(growable: false);
  }

  /// Updates the caller's foreground online timestamp via `touch_presence`.
  Future<void> touchPresence() => _service.touchPresence();

  /// Updates whether other members can see the caller's online/last-seen status.
  Future<void> setPresenceVisibility(bool show) =>
      _service.setPresenceVisibility(show);

  /// Fetches presence for [userId]; returns `null` when unavailable or hidden.
  Future<UserPresence?> getUserPresence(
    String userId, {
    bool allowHiddenForOwner = false,
  }) async {
    try {
      final row = await _service.fetchUserPresence(userId);
      return UserPresence.fromJson(
        row,
        allowHiddenForOwner: allowHiddenForOwner,
      );
    } catch (_) {
      return null;
    }
  }

  /// Fetches presence rows for multiple [userIds] in one batched query.
  Future<Map<String, UserPresence?>> getUserPresencesByIds(
    List<String> userIds,
  ) async {
    if (userIds.isEmpty) return const <String, UserPresence?>{};
    try {
      final rows = await _service.fetchUserPresencesByIds(userIds);
      final map = <String, UserPresence?>{};
      for (final row in rows) {
        final uid = row['user_id'] as String?;
        if (uid == null || uid.isEmpty) continue;
        map[uid] = UserPresence.fromJson(row);
      }
      return map;
    } catch (_) {
      return const <String, UserPresence?>{};
    }
  }
}
