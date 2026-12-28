import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/utils/media_url_helper.dart';
import '../../domain/models/activity_notification.dart';
import '../../domain/models/app_profile.dart';
import '../../domain/models/media_kind.dart';
import '../../domain/models/post.dart';
import '../../domain/models/post_comment.dart';
import '../models/comment_api_model.dart';
import '../models/post_api_model.dart';
import '../models/profile_api_model.dart';
import '../services/media_processing_service.dart';
import '../services/supabase_service.dart';

/// Photo payload item for multi-image slideshow uploads.
class CarouselImageInput {
  /// Creates a [CarouselImageInput].
  const CarouselImageInput({
    required this.bytes,
    required this.fileName,
    this.mimeType,
  });

  /// Raw selected image bytes.
  final Uint8List bytes;

  /// Original file name.
  final String fileName;

  /// Optional MIME type override.
  final String? mimeType;
}

/// Repository handling feed retrieval, media uploads (ImageKit/B2/Supabase),
/// likes, bookmarks, and comments.
class FeedRepository {
  /// Creates a [FeedRepository].
  FeedRepository({
    required SupabaseService supabaseService,
    MediaProcessingService? mediaProcessingService,
  })  : _service = supabaseService,
        _mediaProcessor =
            mediaProcessingService ?? const MediaProcessingService();

  final SupabaseService _service;
  final MediaProcessingService _mediaProcessor;

  /// Page size used for incremental feed pagination.
  static const int defaultPageSize = 20;

  /// Fetches paginated feed posts, optionally filtered by [mediaKind] or [authorId].
  Future<List<Post>> getPosts({
    MediaKind? mediaKind,
    String? authorId,
    int offset = 0,
    int limit = defaultPageSize,
  }) async {
    final rows = await _service.fetchPosts(
      mediaKindFilter: mediaKind?.dbValue,
      authorIdFilter: authorId,
      offset: offset,
      limit: limit,
    );
    final currentUserId = _service.currentUser?.id;
    return rows
        .map(
          (row) => PostApiModel.fromJson(row).toDomain(
            currentUserId: currentUserId,
          ),
        )
        .toList(growable: false);
  }

  /// Fetches a single [Post] by [postId], or `null` if not found.
  Future<Post?> getPostById(String postId) async {
    final row = await _service.fetchPostById(postId);
    if (row == null) return null;
    return PostApiModel.fromJson(row).toDomain(
      currentUserId: _service.currentUser?.id,
    );
  }

  /// Searches posts server-side across all pages by caption, filename, or author.
  Future<List<Post>> searchPosts({
    required String query,
    int offset = 0,
    int limit = defaultPageSize,
  }) async {
    final rows = await _service.searchPostsServer(
      query: query,
      offset: offset,
      limit: limit,
    );
    final currentUserId = _service.currentUser?.id;
    return rows
        .map(
          (row) => PostApiModel.fromJson(row).toDomain(
            currentUserId: currentUserId,
          ),
        )
        .toList(growable: false);
  }

  /// Fetches paginated posts bookmarked by the currently signed-in user.
  Future<List<Post>> getBookmarkedPosts({
    int offset = 0,
    int limit = defaultPageSize,
  }) async {
    final user = _service.currentUser;
    if (user == null) return const <Post>[];
    final rows = await _service.fetchBookmarkedPosts(
      user.id,
      offset: offset,
      limit: limit,
    );
    return rows
        .map(
          (row) => PostApiModel.fromJson(row).toDomain(currentUserId: user.id),
        )
        .toList(growable: false);
  }

  /// Creates a post with an optional attachment ([fileBytes] and/or [localFilePath]).
  ///
  /// - Photos (`jpg`/`png`/`webp`/`gif`) are compressed + EXIF-stripped and
  ///   uploaded via ImageKit.
  /// - MP4 videos (`<=60s`) are compressed to 720p (`<=25 MB`) and uploaded to
  ///   Backblaze B2 with an ImageKit thumbnail.
  /// - General documents/audio/other files remain on Supabase Storage.
  Future<Post> createPost({
    required String caption,
    Uint8List? fileBytes,
    String? fileName,
    String? explicitMimeType,
    String? localFilePath,
    List<CarouselImageInput>? imageFiles,
    void Function(String status)? onProgress,
  }) async {
    final user = _service.currentUser;
    if (user == null) {
      throw const AuthException('Please sign in to upload or post.');
    }

    String? mediaUrl;
    List<String>? mediaUrls;
    String? storagePath;
    String? mimeType;
    int? fileSizeBytes;
    String? savedFileName = fileName != null ? p.basename(fileName) : null;
    var mediaKind = MediaKind.text;

    final hasCarouselImages = imageFiles != null && imageFiles.isNotEmpty;
    final hasFileInput = (fileBytes != null ||
            (localFilePath != null && localFilePath.trim().isNotEmpty)) &&
        fileName != null &&
        fileName.trim().isNotEmpty;

    if (hasCarouselImages) {
      mediaKind = MediaKind.image;
      final uploadedUrls = <String>[];
      final uploadedIds = <String>[];
      var totalSize = 0;

      for (var i = 0; i < imageFiles.length; i++) {
        final item = imageFiles[i];
        final baseName = p.basename(item.fileName);
        final detectedMime = item.mimeType ??
            lookupMimeType(
              baseName,
              headerBytes: item.bytes.take(32).toList(),
            ) ??
            'image/jpeg';

        onProgress?.call(
          imageFiles.length > 1
              ? 'Optimizing photo ${i + 1}/${imageFiles.length}…'
              : 'Optimizing photo…',
        );
        final processed = await _mediaProcessor.compressPhoto(
          bytes: item.bytes,
          fileName: baseName,
          mimeType: detectedMime,
          maxWidth: 1080,
          quality: 80,
        );

        onProgress?.call(
          imageFiles.length > 1
              ? 'Uploading photo ${i + 1}/${imageFiles.length}…'
              : 'Uploading photo…',
        );
        final uploaded = await _service.uploadImageToImageKit(
          bytes: processed.bytes,
          fileName: processed.fileName,
        );
        uploadedUrls.add(uploaded.url);
        if (uploaded.fileId.isNotEmpty) {
          uploadedIds.add(uploaded.fileId);
        }
        totalSize += processed.bytes.lengthInBytes;
        savedFileName ??= processed.fileName;
        mimeType ??= processed.mimeType;
      }

      mediaUrl = uploadedUrls.first;
      mediaUrls = uploadedUrls;
      storagePath = uploadedIds.isNotEmpty ? uploadedIds.first : null;
      fileSizeBytes = totalSize;
    } else if (hasFileInput) {
      final baseName = p.basename(fileName);
      final safeName = baseName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final extension = p.extension(baseName);
      mimeType = explicitMimeType ??
          (fileBytes != null
              ? lookupMimeType(baseName, headerBytes: fileBytes.take(32).toList())
              : lookupMimeType(baseName)) ??
          'application/octet-stream';
      mediaKind = MediaKind.infer(mimeType: mimeType, extension: extension);

      if (mediaKind == MediaKind.image) {
        onProgress?.call('Optimizing photo…');
        final rawBytes = fileBytes ?? await File(localFilePath!).readAsBytes();
        final processed = await _mediaProcessor.compressPhoto(
          bytes: rawBytes,
          fileName: baseName,
          mimeType: mimeType,
          maxWidth: 1080,
          quality: 80,
        );
        onProgress?.call('Uploading photo…');
        final uploaded = await _service.uploadImageToImageKit(
          bytes: processed.bytes,
          fileName: processed.fileName,
        );
        mediaUrl = uploaded.url;
        storagePath = uploaded.fileId;
        savedFileName = processed.fileName;
        fileSizeBytes = processed.bytes.lengthInBytes;
        mimeType = processed.mimeType;
      } else if (mediaKind == MediaKind.video) {
        File? tempSource;
        try {
          var sourcePath = localFilePath?.trim() ?? '';
          if (sourcePath.isEmpty && fileBytes != null) {
            tempSource = File(
              p.join(
                Directory.systemTemp.path,
                'oc_vid_${DateTime.now().millisecondsSinceEpoch}_$safeName',
              ),
            );
            await tempSource.writeAsBytes(fileBytes, flush: true);
            sourcePath = tempSource.path;
          }
          if (sourcePath.isEmpty) {
            throw const MediaValidationException(
              'Unable to read selected video file.',
            );
          }

          final processed = await _mediaProcessor.processVideo(
            filePath: sourcePath,
            fileName: baseName,
            mimeType: mimeType,
            onProgress: onProgress,
          );

          if (processed.thumbnailBytes != null &&
              processed.thumbnailBytes!.isNotEmpty) {
            onProgress?.call('Uploading thumbnail…');
            final thumbUploaded = await _service.uploadImageToImageKit(
              bytes: processed.thumbnailBytes!,
              fileName: processed.thumbnailFileName,
            );
            mediaUrl = thumbUploaded.url;
          }

          onProgress?.call('Uploading video…');
          storagePath = await _service.uploadVideoToB2(
            bytes: processed.videoBytes,
          );
          savedFileName = processed.videoFileName;
          fileSizeBytes = processed.videoBytes.lengthInBytes;
          mimeType = 'video/mp4';
        } finally {
          if (tempSource != null) {
            try {
              if (await tempSource.exists()) {
                await tempSource.delete();
              }
            } catch (_) {}
          }
        }
      } else {
        onProgress?.call('Uploading file…');
        final rawBytes = fileBytes ?? await File(localFilePath!).readAsBytes();
        if (rawBytes.lengthInBytes > MediaUrlHelper.maxGeneralUploadBytes) {
          throw const MediaValidationException(
            'File exceeds the 50 MB upload limit.',
          );
        }
        storagePath =
            '${user.id}/${DateTime.now().millisecondsSinceEpoch}_$safeName';
        fileSizeBytes = rawBytes.lengthInBytes;
        mediaUrl = await _service.uploadBytes(
          storagePath: storagePath,
          bytes: rawBytes,
          contentType: mimeType,
        );
      }
    }

    onProgress?.call('Publishing post…');
    final inserted = await _service.insertPost(
      authorId: user.id,
      caption: caption,
      mediaKind: mediaKind.dbValue,
      mediaUrl: mediaUrl,
      mediaUrls: mediaUrls,
      storagePath: storagePath,
      fileName: savedFileName,
      fileSizeBytes: fileSizeBytes,
      mimeType: mimeType,
    );

    unawaited(_service.invalidateFeedCache());
    return PostApiModel.fromJson(inserted).toDomain(currentUserId: user.id);
  }

  /// Resolves a signed Backblaze B2 video playback URL (cached per session).
  Future<String> getVideoPlayUrl({
    required String storagePath,
    bool forceRefresh = false,
  }) {
    return _service.getVideoPlayUrl(
      storagePath: storagePath,
      forceRefresh: forceRefresh,
    );
  }

  /// Deletes [post] immediately and runs legacy Storage cleanup asynchronously
  /// (backed server-side by the `background_jobs` queue migration).
  Future<void> deletePost(Post post) async {
    await _service.deletePost(post.id);
    unawaited(_service.invalidateFeedCache());
    final path = post.storagePath?.trim() ?? '';
    if (path.isNotEmpty &&
        !MediaUrlHelper.isB2VideoStoragePath(path) &&
        !MediaUrlHelper.isImageKitUrl(post.mediaUrl)) {
      unawaited(
        _service.deleteUploadedObject(path).catchError((_) {}),
      );
    }
  }

  /// Toggles like status for [postId] on behalf of the current user.
  Future<void> setLiked({
    required String postId,
    required bool shouldLike,
  }) async {
    final user = _service.currentUser;
    if (user == null) {
      throw const AuthException('Please sign in to like posts.');
    }
    if (shouldLike) {
      await _service.likePost(postId: postId, userId: user.id);
    } else {
      await _service.unlikePost(postId: postId, userId: user.id);
    }
    unawaited(_service.invalidateFeedCache());
  }

  /// Toggles bookmark status for [postId] on behalf of the current user.
  Future<void> setBookmarked({
    required String postId,
    required bool shouldBookmark,
  }) async {
    final user = _service.currentUser;
    if (user == null) {
      throw const AuthException('Please sign in to save posts.');
    }
    if (shouldBookmark) {
      await _service.bookmarkPost(postId: postId, userId: user.id);
    } else {
      await _service.unbookmarkPost(postId: postId, userId: user.id);
    }
    unawaited(_service.invalidateFeedCache());
  }

  /// Fetches paginated comments for [postId].
  Future<List<PostComment>> getComments(
    String postId, {
    int offset = 0,
    int limit = 30,
  }) async {
    final rows = await _service.fetchComments(
      postId,
      offset: offset,
      limit: limit,
    );
    return rows
        .map((row) => CommentApiModel.fromJson(row).toDomain())
        .toList(growable: false);
  }

  /// Adds a comment to [postId] and returns the created [PostComment].
  Future<PostComment> addComment({
    required String postId,
    required String body,
  }) async {
    final user = _service.currentUser;
    if (user == null) {
      throw const AuthException('Please sign in to comment.');
    }
    final row = await _service.insertComment(
      postId: postId,
      authorId: user.id,
      body: body,
    );
    return CommentApiModel.fromJson(row).toDomain();
  }

  /// Deletes a comment by [commentId].
  Future<void> deleteComment(String commentId) {
    return _service.deleteComment(commentId);
  }

  /// Fetches exact unread notification count for the signed-in user.
  Future<int> getUnreadNotificationCount() async {
    final user = _service.currentUser;
    if (user == null) return 0;
    try {
      return await _service.fetchUnreadNotificationCount(user.id);
    } on PostgrestException {
      return 0;
    }
  }

  /// Marks a single notification [notificationId] as read (`is_read = true`).
  Future<void> markNotificationRead(String notificationId) {
    return _service.markNotificationRead(notificationId);
  }

  /// Marks all unread notifications for the signed-in user as read.
  Future<void> markAllNotificationsRead() async {
    final user = _service.currentUser;
    if (user == null) return;
    await _service.markAllNotificationsRead(user.id);
  }

  /// Subscribes to Realtime INSERT events on `public.notifications` for [userId].
  RealtimeChannel watchUserNotifications(
    String userId,
    void Function(Map<String, dynamic> newRecord) onNotification,
  ) {
    return _service.subscribeToNotifications(userId, onNotification);
  }

  /// Unsubscribes and removes a Realtime [channel].
  Future<void> removeRealtimeChannel(RealtimeChannel channel) async {
    await _service.removeRealtimeChannel(channel);
  }

  /// Loads notifications from `public.notifications` (falling back cleanly to
  /// legacy like/comment/follow queries only if `notifications` table is absent).
  static const int notificationsPageSize = 10;

  Future<List<ActivityNotification>> getNotifications({
    int offset = 0,
    int limit = notificationsPageSize,
  }) async {
    final user = _service.currentUser;
    if (user == null) return const <ActivityNotification>[];

    try {
      final rows = await _service.fetchNotifications(
        user.id,
        offset: offset,
        limit: limit,
      );
      if (rows.isEmpty) return const <ActivityNotification>[];

      final actorIds = rows
          .map((row) => row['actor_id'])
          .whereType<String>()
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList(growable: false);
      final profilesById = <String, AppProfile>{};
      if (actorIds.isNotEmpty) {
        final profileRows = await _service.fetchProfilesByIds(actorIds);
        for (final pRow in profileRows) {
          final parsed = ProfileApiModel.fromJson(pRow).toDomain();
          profilesById[parsed.id] = parsed;
        }
      }

      final items = <ActivityNotification>[];
      for (final row in rows) {
        final id = row['id']?.toString();
        final actorId = row['actor_id'] as String?;
        final createdRaw = row['created_at'] as String?;
        final typeRaw = (row['type'] as String?)?.toLowerCase();
        if (id == null || actorId == null || createdRaw == null) continue;

        final kind = switch (typeRaw) {
          'comment' => ActivityKind.comment,
          'follow' => ActivityKind.follow,
          _ => ActivityKind.like,
        };
        items.add(
          ActivityNotification(
            id: id,
            kind: kind,
            actor: profilesById[actorId] ??
                AppProfile(id: actorId, displayName: 'Member'),
            createdAt: DateTime.parse(createdRaw).toLocal(),
            postId: row['post_id'] as String?,
            commentId: row['comment_id'] as String?,
            isRead: row['is_read'] == true,
          ),
        );
      }
      return items;
    } on PostgrestException catch (error) {
      final code = error.code ?? '';
      if (code != '42P01' && code != 'PGRST205') {
        rethrow;
      }
    }

    return _getLegacyMergedNotifications(user.id);
  }

  Future<List<ActivityNotification>> _getLegacyMergedNotifications(
    String userId,
  ) async {
    final results = await Future.wait<List<Map<String, dynamic>>>(
      <Future<List<Map<String, dynamic>>>>[
        _service.fetchPostLikeNotifications(userId),
        _service.fetchCommentNotifications(userId),
        _service.fetchFollowNotifications(userId),
      ],
    );

    final items = <ActivityNotification>[];

    AppProfile parseActor(dynamic raw, String fallbackId) {
      if (raw is Map<String, dynamic>) {
        return ProfileApiModel.fromJson(raw).toDomain();
      }
      return AppProfile(id: fallbackId, displayName: 'Member');
    }

    String? parsePostPreview(dynamic rawPost) {
      if (rawPost is Map<String, dynamic>) {
        final caption = (rawPost['caption'] as String?)?.trim() ?? '';
        if (caption.isNotEmpty) return caption;
        final fileName = (rawPost['file_name'] as String?)?.trim() ?? '';
        if (fileName.isNotEmpty) return fileName;
      }
      return null;
    }

    for (final row in results[0]) {
      final postId = row['post_id'] as String?;
      final actorId = row['user_id'] as String?;
      final createdRaw = row['created_at'] as String?;
      if (postId == null || actorId == null || createdRaw == null) continue;
      items.add(
        ActivityNotification(
          id: 'like_${postId}_$actorId',
          kind: ActivityKind.like,
          actor: parseActor(row['profiles'], actorId),
          createdAt: DateTime.parse(createdRaw),
          postId: postId,
          postPreview: parsePostPreview(row['posts']),
        ),
      );
    }

    for (final row in results[1]) {
      final commentId = row['id'] as String?;
      final postId = row['post_id'] as String?;
      final actorId = row['author_id'] as String?;
      final createdRaw = row['created_at'] as String?;
      if (commentId == null ||
          postId == null ||
          actorId == null ||
          createdRaw == null) {
        continue;
      }
      items.add(
        ActivityNotification(
          id: 'comment_$commentId',
          kind: ActivityKind.comment,
          actor: parseActor(row['profiles'], actorId),
          createdAt: DateTime.parse(createdRaw),
          postId: postId,
          postPreview: parsePostPreview(row['posts']),
          commentBody: (row['body'] as String?)?.trim(),
        ),
      );
    }

    for (final row in results[2]) {
      final actorId = row['follower_id'] as String?;
      final createdRaw = row['created_at'] as String?;
      if (actorId == null || createdRaw == null) continue;
      items.add(
        ActivityNotification(
          id: 'follow_$actorId',
          kind: ActivityKind.follow,
          actor: parseActor(row['profiles'], actorId),
          createdAt: DateTime.parse(createdRaw),
        ),
      );
    }

    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  /// Subscribes to live post table changes.
  RealtimeChannel watchFeedChanges(void Function() onChanged) {
    return _service.subscribeToPostChanges(onChanged);
  }

  /// Pins or unpins a post to the top of Home (Owner & Admin moderation).
  Future<void> setPostPinned({
    required String postId,
    required bool isPinned,
  }) async {
    await _service.setPostPinned(postId: postId, isPinned: isPinned);
    unawaited(_service.invalidateFeedCache());
  }
}
