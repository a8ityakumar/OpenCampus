import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_config.dart';
import '../../core/utils/media_url_helper.dart';
import '../../core/utils/username_validator.dart';

/// Stateless wrapper around the [SupabaseClient] for database, auth, and storage.
class SupabaseService {
  /// Creates a [SupabaseService] backed by [client] and optional [httpClient].
  SupabaseService({
    SupabaseClient? client,
    http.Client? httpClient,
  })  : _client = client ?? Supabase.instance.client,
        _httpClient = httpClient ?? http.Client();

  final SupabaseClient _client;
  final http.Client _httpClient;
  static final Map<String, String> _b2PlayUrlCache = <String, String>{};

  /// Clears cached B2 playback URLs (e.g. in tests or on session reset).
  @visibleForTesting
  static void clearPlayUrlCache() => _b2PlayUrlCache.clear();

  static const String _legacyProfileColumns =
      'id, username, display_name, campus_tag, bio, status_note, website_url, avatar_url';

  static const String _profileColumns =
      '$_legacyProfileColumns, role, is_verified, banner_url';

  static String _buildPostSelect({required bool includeExtended}) {
    final profileCols =
        includeExtended ? _profileColumns : _legacyProfileColumns;
    final extendedCols = includeExtended ? 'is_pinned, media_urls,' : '';
    return '''
    id,
    author_id,
    caption,
    media_url,
    storage_path,
    media_kind,
    file_name,
    file_size_bytes,
    mime_type,
    $extendedCols
    created_at,
    profiles!posts_author_id_fkey($profileCols),
    post_likes(user_id),
    post_bookmarks(user_id),
    comments(count)
  ''';
  }

  bool _isMissingColumnError(PostgrestException error) {
    final code = error.code ?? '';
    final msg = error.message.toLowerCase();
    return code == '42703' ||
        code == 'PGRST204' ||
        msg.contains('does not exist') ||
        msg.contains('could not find');
  }

  Future<T> _withSchemaFallback<T>(
    Future<T> Function(bool includeExtended) run,
  ) async {
    try {
      return await run(true);
    } on PostgrestException catch (error) {
      if (_isMissingColumnError(error)) {
        return run(false);
      }
      rethrow;
    }
  }

  /// Returns the currently authenticated user, or `null` when signed out.
  User? get currentUser => _client.auth.currentUser;

  /// Returns the active auth session containing access and refresh tokens, or `null`.
  Session? get currentSession => _client.auth.currentSession;

  /// Emits auth state transitions from Supabase Auth.
  Stream<AuthState> get onAuthStateChange => _client.auth.onAuthStateChange;

  /// Signs in an existing user using [email] and [password].
  Future<AuthResponse> signInWithEmail({
    required String email,
    required String password,
  }) {
    return _client.auth.signInWithPassword(
      email: email,
      password: password,
    );
  }

  /// Sends a password reset email link to [email].
  Future<void> resetPasswordForEmail(String email) {
    return _client.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: kIsWeb ? null : SupabaseConfig.redirectUri,
    );
  }

  /// Deletes the authenticated user's account via backend RPC / Edge Function
  /// and clears local session state.
  Future<void> deleteOwnAccount() async {
    try {
      await _client.rpc('delete_own_account');
    } on PostgrestException catch (error) {
      final code = error.code ?? '';
      if (code == 'PGRST202' || code == '42883') {
        final res = await _client.functions.invoke('delete-account');
        if (res.status >= 400) {
          throw AuthException(
            _extractFunctionError(res.data) ??
                'Could not delete account right now.',
          );
        }
      } else {
        rethrow;
      }
    }
    await signOut(scope: SignOutScope.local);
  }

  /// Registers a new account with [email], [password], and optional [displayName],
  /// [campusTag], and unique [username].
  Future<AuthResponse> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
    String? campusTag,
    String? username,
  }) {
    final normalizedHandle = UsernameValidator.normalize(username);
    final metadata = <String, dynamic>{
      if (displayName != null && displayName.trim().isNotEmpty)
        'full_name': displayName.trim(),
      if (campusTag != null && campusTag.trim().isNotEmpty)
        'campus_tag': campusTag.trim(),
      if (normalizedHandle.isNotEmpty) 'username': normalizedHandle,
    };
    return _client.auth.signUp(
      email: email,
      password: password,
      data: metadata.isEmpty ? null : metadata,
      emailRedirectTo: kIsWeb ? null : SupabaseConfig.redirectUri,
    );
  }

  /// Checks whether [username] has never been used (past or present) by another user.
  Future<bool> isUsernameAvailable({
    required String username,
    String? viewerId,
  }) async {
    final normalized = UsernameValidator.normalize(username);
    if (UsernameValidator.validate(normalized, required: true) != null) {
      return false;
    }
    final result = await _client.rpc(
      'is_username_available',
      params: <String, dynamic>{
        'candidate': normalized,
        if (viewerId != null) 'viewer_id': viewerId,
      },
    );
    return result == true;
  }

  /// Starts OAuth sign-in with Google via the system browser, prompting account selection.
  Future<bool> signInWithGoogle() {
    return _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: kIsWeb ? null : SupabaseConfig.redirectUri,
      authScreenLaunchMode:
          kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
      queryParams: const <String, String>{'prompt': 'select_account'},
    );
  }

  /// Restores an existing user session from a saved [refreshToken].
  Future<AuthResponse> switchSession(String refreshToken) {
    _b2PlayUrlCache.clear();
    return _client.auth.setSession(refreshToken);
  }

  /// Signs out the current user. Defaults to [SignOutScope.global] so the
  /// active refresh token is revoked server-side as well as locally.
  Future<void> signOut({SignOutScope scope = SignOutScope.global}) {
    _b2PlayUrlCache.clear();
    return _client.auth.signOut(scope: scope);
  }

  /// Fetches a single profile row for [userId].
  Future<Map<String, dynamic>?> fetchProfile(String userId) {
    return _withSchemaFallback(
      (ext) => _client
          .from('profiles')
          .select(ext ? _profileColumns : _legacyProfileColumns)
          .eq('id', userId)
          .maybeSingle(),
    );
  }

  /// Fetches directory profiles ordered by most recently updated.
  Future<List<Map<String, dynamic>>> fetchAllProfiles({
    int offset = 0,
    int limit = 50,
  }) {
    final end = offset + limit - 1;
    return _withSchemaFallback(
      (ext) => _client
          .from('profiles')
          .select(ext ? _profileColumns : _legacyProfileColumns)
          .order('updated_at', ascending: false)
          .range(offset, end),
    );
  }

  /// Fetches profiles for a list of member [userIds].
  Future<List<Map<String, dynamic>>> fetchProfilesByIds(List<String> userIds) {
    if (userIds.isEmpty) return Future<List<Map<String, dynamic>>>.value(const []);
    return _withSchemaFallback(
      (ext) => _client
          .from('profiles')
          .select(ext ? _profileColumns : _legacyProfileColumns)
          .inFilter('id', userIds),
    );
  }

  /// Updates [targetUserId]'s [role] (`admin` or `member`) and [isVerified] status.
  /// Enforced server-side for the `owner` role only via `owner_set_profile_access`.
  Future<Map<String, dynamic>> setProfileAccess({
    required String targetUserId,
    required String role,
    required bool isVerified,
  }) async {
    final result = await _client.rpc(
      'owner_set_profile_access',
      params: <String, dynamic>{
        'target_user_id': targetUserId,
        'new_role': role,
        'new_verified': isVerified,
      },
    );
    if (result is Map<String, dynamic>) {
      return result;
    }
    if (result is Map) {
      return Map<String, dynamic>.from(result);
    }
    final refreshed = await fetchProfile(targetUserId);
    if (refreshed != null) return refreshed;
    throw const PostgrestException(message: 'Could not read updated profile.');
  }

  /// Upserts profile fields for [userId].
  Future<Map<String, dynamic>> upsertProfile({
    required String userId,
    required String displayName,
    required String campusTag,
    String bio = '',
    String? statusNote,
    String? websiteUrl,
    String? username,
    String? avatarUrl,
    String? bannerUrl,
    bool clearBannerUrl = false,
  }) {
    final normalizedHandle = UsernameValidator.normalize(username);
    final payload = <String, dynamic>{
      'id': userId,
      'display_name': displayName.trim(),
      'campus_tag': campusTag.trim(),
      'bio': bio.trim(),
      'username': normalizedHandle.isEmpty ? null : normalizedHandle,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (statusNote != null) {
      payload['status_note'] = statusNote.trim();
    }
    if (websiteUrl != null) {
      payload['website_url'] = websiteUrl.trim();
    }
    if (avatarUrl != null) {
      payload['avatar_url'] = avatarUrl;
    }
    if (clearBannerUrl) {
      payload['banner_url'] = null;
    } else if (bannerUrl != null) {
      payload['banner_url'] = bannerUrl;
    }

    return _withSchemaFallback(
      (ext) => _client
          .from('profiles')
          .upsert(payload)
          .select(ext ? _profileColumns : _legacyProfileColumns)
          .single(),
    );
  }

  /// Updates only the profile header banner URL for [userId].
  Future<Map<String, dynamic>> updateBannerUrl({
    required String userId,
    required String? bannerUrl,
  }) {
    return _withSchemaFallback(
      (ext) => _client
          .from('profiles')
          .update({
            'banner_url': bannerUrl,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', userId)
          .select(ext ? _profileColumns : _legacyProfileColumns)
          .single(),
    );
  }

  /// Updates only the Instagram-style avatar status note bubble for [userId].
  Future<Map<String, dynamic>> updateStatusNote({
    required String userId,
    required String statusNote,
  }) {
    return _withSchemaFallback(
      (ext) => _client
          .from('profiles')
          .update({
            'status_note': statusNote.trim(),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', userId)
          .select(ext ? _profileColumns : _legacyProfileColumns)
          .single(),
    );
  }

  /// Queries paginated posts with embedded author profiles, likes, bookmarks, and comment counts.
  /// Fetches a page of feed posts, using the server-side Redis cache Edge
  /// Function (`cached-read`) for public page 1 when available.
  Future<List<Map<String, dynamic>>> fetchPosts({
    String? mediaKindFilter,
    String? authorIdFilter,
    int offset = 0,
    int limit = 20,
  }) async {
    final isPublicFirstPage = offset == 0 &&
        limit == 20 &&
        (authorIdFilter == null || authorIdFilter.isEmpty);
    if (isPublicFirstPage) {
      final cached = await _invokeCachedRead(<String, dynamic>{
        'resource': 'feed',
        if (mediaKindFilter != null && mediaKindFilter.isNotEmpty)
          'media_kind': mediaKindFilter,
      });
      final rows = cached?['data'];
      if (rows is List) {
        return rows
            .whereType<Map>()
            .map((r) => Map<String, dynamic>.from(r))
            .toList(growable: false);
      }
    }

    final end = offset + limit - 1;
    return _withSchemaFallback((ext) {
      var query = _client
          .from('posts')
          .select(_buildPostSelect(includeExtended: ext));

      if (mediaKindFilter != null && mediaKindFilter.isNotEmpty) {
        query = query.eq('media_kind', mediaKindFilter);
      }
      if (authorIdFilter != null && authorIdFilter.isNotEmpty) {
        query = query.eq('author_id', authorIdFilter);
      }

      if (ext) {
        return query
            .order('is_pinned', ascending: false)
            .order('created_at', ascending: false)
            .range(offset, end);
      }
      return query.order('created_at', ascending: false).range(offset, end);
    });
  }

  /// Fetches a single post by [postId], or `null` when unavailable.
  Future<Map<String, dynamic>?> fetchPostById(String postId) {
    return _withSchemaFallback(
      (ext) => _client
          .from('posts')
          .select(_buildPostSelect(includeExtended: ext))
          .eq('id', postId)
          .maybeSingle(),
    );
  }

  /// Searches directory profiles server-side by username, display name, or campus tag.
  Future<List<Map<String, dynamic>>> searchProfilesServer({
    required String query,
    int offset = 0,
    int limit = 25,
  }) {
    final safe = _sanitizeFilterTerm(query);
    if (safe.isEmpty) {
      return fetchAllProfiles(offset: offset, limit: limit);
    }
    final end = offset + limit - 1;
    return _withSchemaFallback(
      (ext) => _client
          .from('profiles')
          .select(ext ? _profileColumns : _legacyProfileColumns)
          .or(
            'username.ilike.%$safe%,display_name.ilike.%$safe%,campus_tag.ilike.%$safe%',
          )
          .order('updated_at', ascending: false)
          .range(offset, end),
    );
  }

  /// Searches posts server-side by individual keywords across caption, filename,
  /// and matching author profiles (rather than requiring an exact full-caption phrase).
  Future<List<Map<String, dynamic>>> searchPostsServer({
    required String query,
    int offset = 0,
    int limit = 20,
  }) async {
    final safe = _sanitizeFilterTerm(query);
    if (safe.isEmpty) {
      return fetchPosts(offset: offset, limit: limit);
    }
    final keywords = safe
        .split(' ')
        .map((w) => w.trim())
        .where((w) => w.isNotEmpty)
        .toSet()
        .take(6)
        .toList(growable: false);

    final matchingProfiles = await searchProfilesServer(query: safe, limit: 25);
    final authorIds = matchingProfiles
        .map((row) => row['id'])
        .whereType<String>()
        .where(_isValidUuid)
        .toList(growable: false);

    final orParts = <String>[
      for (final word in keywords) ...<String>[
        'caption.ilike.%$word%',
        'file_name.ilike.%$word%',
      ],
      if (authorIds.isNotEmpty) 'author_id.in.(${authorIds.join(',')})',
    ];
    final filterExpr = orParts.join(',');
    final end = offset + limit - 1;

    return _withSchemaFallback((ext) {
      final base = _client
          .from('posts')
          .select(_buildPostSelect(includeExtended: ext))
          .or(filterExpr);
      if (ext) {
        return base
            .order('is_pinned', ascending: false)
            .order('created_at', ascending: false)
            .range(offset, end);
      }
      return base.order('created_at', ascending: false).range(offset, end);
    });
  }

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static bool _isValidUuid(String value) => _uuidRegex.hasMatch(value.trim());

  /// Sanitizes user search text against PostgREST filter injection and
  /// unbounded wildcard (`%`, `*`) patterns before interpolating into `.or()`.
  static String _sanitizeFilterTerm(String raw) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[,()\\"\x27%;:*]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.length > 80 ? cleaned.substring(0, 80) : cleaned;
  }

  /// Queries posts bookmarked by [userId].
  Future<List<Map<String, dynamic>>> fetchBookmarkedPosts(
    String userId, {
    int offset = 0,
    int limit = 20,
  }) {
    final end = offset + limit - 1;
    return _withSchemaFallback((ext) async {
      final postSelect = _buildPostSelect(includeExtended: ext);
      final rows = await _client
          .from('post_bookmarks')
          .select('post_id, posts!post_bookmarks_post_id_fkey($postSelect)')
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .range(offset, end);

      final posts = <Map<String, dynamic>>[];
      for (final row in rows) {
        final postJson = row['posts'];
        if (postJson is Map<String, dynamic>) {
          posts.add(postJson);
        }
      }
      return posts;
    });
  }

  /// Uploads an image to ImageKit using short-lived auth parameters from the
  /// `imagekit-auth` Edge Function and returns `{url, fileId}`.
  Future<({String url, String fileId})> uploadImageToImageKit({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final FunctionResponse authRes;
    try {
      authRes = await _client.functions.invoke('imagekit-auth');
    } on FunctionException catch (error) {
      if (error.status == 401) {
        throw const AuthException('Session expired. Please sign in again.');
      }
      throw StorageException(
        _extractFunctionError(error.details) ??
            'Could not authorize photo upload.',
      );
    }

    if (authRes.status == 401) {
      throw const AuthException('Session expired. Please sign in again.');
    }
    if (authRes.status >= 400 || authRes.data is! Map) {
      throw const StorageException('Could not authorize photo upload.');
    }

    final auth = Map<String, dynamic>.from(authRes.data as Map);
    final req = http.MultipartRequest(
      'POST',
      Uri.parse(MediaUrlHelper.imageKitUploadEndpoint),
    );
    req.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: fileName,
      ),
    );
    final folder = auth['folder']?.toString() ?? '';
    req.fields.addAll(<String, String>{
      'fileName': fileName,
      'publicKey': '${auth['publicKey']}',
      'signature': '${auth['signature']}',
      'token': '${auth['token']}',
      'expire': '${auth['expire']}',
      if (folder.isNotEmpty) 'folder': folder,
      'useUniqueFileName': 'true',
    });

    final streamed = await _httpClient.send(req);
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode != 200) {
      throw StorageException('ImageKit upload failed (${streamed.statusCode}).');
    }

    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const StorageException('Unexpected response from photo upload.');
    }
    final result = Map<String, dynamic>.from(decoded);
    final url = (result['url'] as String?)?.trim() ?? '';
    final fileId = (result['fileId'] as String?)?.trim() ?? '';
    if (url.isEmpty || fileId.isEmpty) {
      throw const StorageException('Photo upload response missing file URL.');
    }
    return (url: url, fileId: fileId);
  }

  /// Uploads an MP4 video directly to Backblaze B2 using a signed PUT URL
  /// from `b2-video-url` and returns the object storage `key`.
  Future<String> uploadVideoToB2({required Uint8List bytes}) async {
    final FunctionResponse res;
    try {
      res = await _client.functions.invoke(
        'b2-video-url',
        body: <String, dynamic>{
          'action': 'upload',
          'contentType': 'video/mp4',
          'size': bytes.lengthInBytes,
        },
      );
    } on FunctionException catch (error) {
      if (error.status == 401) {
        throw const AuthException('Session expired. Please sign in again.');
      }
      throw StorageException(
        _friendlyVideoBackendError(_extractFunctionError(error.details)),
      );
    }

    if (res.status == 401) {
      throw const AuthException('Session expired. Please sign in again.');
    }
    if (res.status >= 400 || res.data is! Map) {
      throw StorageException(
        _friendlyVideoBackendError(_extractFunctionError(res.data)),
      );
    }

    final data = Map<String, dynamic>.from(res.data as Map);
    final uploadUrl = (data['uploadUrl'] as String?)?.trim() ?? '';
    final key = (data['key'] as String?)?.trim() ?? '';
    if (uploadUrl.isEmpty || key.isEmpty) {
      throw const StorageException('Could not initialize video upload.');
    }

    final putResponse = await _httpClient.put(
      Uri.parse(uploadUrl),
      headers: const <String, String>{'Content-Type': 'video/mp4'},
      body: bytes,
    );
    if (putResponse.statusCode < 200 || putResponse.statusCode >= 300) {
      throw StorageException(
        'Video upload failed (${putResponse.statusCode}). Please try again.',
      );
    }
    return key;
  }

  /// Requests a 6-hour Backblaze B2 playback URL for [storagePath], cached
  /// in memory per session unless [forceRefresh] is `true`.
  Future<String> getVideoPlayUrl({
    required String storagePath,
    bool forceRefresh = false,
  }) async {
    final trimmedKey = storagePath.trim();
    if (!forceRefresh) {
      final cached = _b2PlayUrlCache[trimmedKey];
      if (cached != null && cached.isNotEmpty) {
        return cached;
      }
    }

    final FunctionResponse res;
    try {
      res = await _client.functions.invoke(
        'b2-video-url',
        body: <String, dynamic>{
          'action': 'play',
          'key': trimmedKey,
        },
      );
    } on FunctionException catch (error) {
      if (error.status == 401) {
        throw const AuthException('Session expired. Please sign in again.');
      }
      throw StorageException(
        _extractFunctionError(error.details) ??
            'Could not load video playback link.',
      );
    }

    if (res.status == 401) {
      throw const AuthException('Session expired. Please sign in again.');
    }
    if (res.status >= 400 || res.data is! Map) {
      throw const StorageException('Could not load video playback link.');
    }

    final data = Map<String, dynamic>.from(res.data as Map);
    final playUrl = (data['playUrl'] as String?)?.trim() ?? '';
    if (playUrl.isEmpty) {
      throw const StorageException('Video playback link unavailable.');
    }
    _b2PlayUrlCache[trimmedKey] = playUrl;
    return playUrl;
  }

  String? _extractFunctionError(dynamic details) {
    if (details is Map) {
      final msg = details['error'] ?? details['message'];
      if (msg != null && msg.toString().trim().isNotEmpty) {
        return msg.toString().trim();
      }
    } else if (details is String && details.trim().isNotEmpty) {
      return details.trim();
    }
    return null;
  }

  String _friendlyVideoBackendError(String? raw) {
    final lower = (raw ?? '').toLowerCase();
    if (lower.contains('25') || lower.contains('size') || lower.contains('large')) {
      return 'Videos must be 25 MB or smaller.';
    }
    if (lower.contains('mp4') || lower.contains('content') || lower.contains('type')) {
      return MediaUrlHelper.unsupportedVideoMessage;
    }
    return (raw != null && raw.isNotEmpty)
        ? raw
        : 'Could not upload video. Please try again.';
  }

  /// Uploads raw [bytes] to [storagePath] in the universal uploads bucket and returns the public URL.
  Future<String> uploadBytes({
    required String storagePath,
    required Uint8List bytes,
    String? contentType,
  }) async {
    await _client.storage.from(SupabaseConfig.uploadsBucket).uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(
            contentType: contentType ?? 'application/octet-stream',
            upsert: false,
          ),
        );
    return _client.storage
        .from(SupabaseConfig.uploadsBucket)
        .getPublicUrl(storagePath);
  }

  /// Removes an object at [storagePath] from the uploads bucket.
  Future<void> deleteUploadedObject(String storagePath) async {
    await _client.storage
        .from(SupabaseConfig.uploadsBucket)
        .remove(<String>[storagePath]);
  }

  /// Inserts a new row into `public.posts`.
  Future<Map<String, dynamic>> insertPost({
    required String authorId,
    required String caption,
    required String mediaKind,
    String? mediaUrl,
    List<String>? mediaUrls,
    String? storagePath,
    String? fileName,
    int? fileSizeBytes,
    String? mimeType,
  }) {
    final cleanedUrls = mediaUrls
        ?.map((u) => u.trim())
        .where((u) => u.isNotEmpty)
        .toList(growable: false);

    return _withSchemaFallback((ext) {
      final resolvedStoragePath = (!ext &&
              cleanedUrls != null &&
              cleanedUrls.length > 1)
          ? 'oc_carousel:${jsonEncode(cleanedUrls)}'
          : storagePath;
      final payload = <String, dynamic>{
        'author_id': authorId,
        'caption': caption.trim(),
        'media_kind': mediaKind,
        'media_url': mediaUrl,
        if (ext && cleanedUrls != null && cleanedUrls.isNotEmpty)
          'media_urls': cleanedUrls,
        'storage_path': resolvedStoragePath,
        'file_name': fileName,
        'file_size_bytes': fileSizeBytes,
        'mime_type': mimeType,
      };
      return _client
          .from('posts')
          .insert(payload)
          .select(_buildPostSelect(includeExtended: ext))
          .single();
    });
  }

  /// Pins or unpins a post (enforced server-side for `owner` and `admin` roles).
  Future<void> setPostPinned({
    required String postId,
    required bool isPinned,
  }) {
    return _client
        .from('posts')
        .update({'is_pinned': isPinned})
        .eq('id', postId);
  }

  /// Deletes a post row by [postId].
  Future<void> deletePost(String postId) {
    return _client.from('posts').delete().eq('id', postId);
  }

  /// Inserts a like row for [postId] and [userId].
  Future<void> likePost({required String postId, required String userId}) {
    return _client.from('post_likes').insert({
      'post_id': postId,
      'user_id': userId,
    });
  }

  /// Deletes a like row for [postId] and [userId].
  Future<void> unlikePost({required String postId, required String userId}) {
    return _client
        .from('post_likes')
        .delete()
        .eq('post_id', postId)
        .eq('user_id', userId);
  }

  /// Inserts a bookmark row for [postId] and [userId].
  Future<void> bookmarkPost({required String postId, required String userId}) {
    return _client.from('post_bookmarks').insert({
      'post_id': postId,
      'user_id': userId,
    });
  }

  /// Deletes a bookmark row for [postId] and [userId].
  Future<void> unbookmarkPost({
    required String postId,
    required String userId,
  }) {
    return _client
        .from('post_bookmarks')
        .delete()
        .eq('post_id', postId)
        .eq('user_id', userId);
  }

  /// Fetches comments for [postId] ordered oldest-first.
  Future<List<Map<String, dynamic>>> fetchComments(
    String postId, {
    int offset = 0,
    int limit = 30,
  }) {
    final end = offset + limit - 1;
    return _withSchemaFallback((ext) {
      final profileCols = ext ? _profileColumns : _legacyProfileColumns;
      return _client
          .from('comments')
          .select('''
            id,
            post_id,
            author_id,
            body,
            created_at,
            profiles!comments_author_id_fkey($profileCols)
          ''')
          .eq('post_id', postId)
          .order('created_at', ascending: true)
          .range(offset, end);
    });
  }

  /// Inserts a comment row on [postId] authored by [authorId].
  Future<Map<String, dynamic>> insertComment({
    required String postId,
    required String authorId,
    required String body,
  }) {
    return _withSchemaFallback((ext) {
      final profileCols = ext ? _profileColumns : _legacyProfileColumns;
      return _client
          .from('comments')
          .insert({
            'post_id': postId,
            'author_id': authorId,
            'body': body.trim(),
          })
          .select('''
            id,
            post_id,
            author_id,
            body,
            created_at,
            profiles!comments_author_id_fkey($profileCols)
          ''')
          .single();
    });
  }

  /// Deletes a comment by [commentId].
  Future<void> deleteComment(String commentId) {
    return _client.from('comments').delete().eq('id', commentId);
  }

  /// Fetches aggregate follower and following counts for [userId] without exposing member lists.
  Future<({int followers, int following})> fetchFollowCounts(
    String userId,
  ) async {
    final dynamic result = await _client.rpc(
      'get_follow_counts',
      params: <String, dynamic>{'target_user_id': userId},
    );
    if (result is List && result.isNotEmpty && result.first is Map) {
      final row = result.first as Map;
      return (
        followers: (row['follower_count'] as num?)?.toInt() ?? 0,
        following: (row['following_count'] as num?)?.toInt() ?? 0,
      );
    }
    if (result is Map) {
      return (
        followers: (result['follower_count'] as num?)?.toInt() ?? 0,
        following: (result['following_count'] as num?)?.toInt() ?? 0,
      );
    }
    return (followers: 0, following: 0);
  }

  /// Fetches follower IDs for [userId].
  Future<List<String>> fetchFollowerIds(String userId) async {
    final rows = await _client
        .from('follows')
        .select('follower_id')
        .eq('following_id', userId);
    return rows
        .map((row) => row['follower_id'] as String)
        .toList(growable: false);
  }

  /// Fetches user IDs that [userId] currently follows.
  Future<List<String>> fetchFollowingIds(String userId) async {
    final rows = await _client
        .from('follows')
        .select('following_id')
        .eq('follower_id', userId);
    return rows
        .map((row) => row['following_id'] as String)
        .toList(growable: false);
  }

  /// Creates a follow relationship from [followerId] to [followingId].
  Future<void> followUser({
    required String followerId,
    required String followingId,
  }) {
    return _client.from('follows').insert({
      'follower_id': followerId,
      'following_id': followingId,
    });
  }

  /// Removes a follow relationship from [followerId] to [followingId].
  Future<void> unfollowUser({
    required String followerId,
    required String followingId,
  }) {
    return _client
        .from('follows')
        .delete()
        .eq('follower_id', followerId)
        .eq('following_id', followingId);
  }

  /// Fetches recent likes received on [userId]'s posts from other members.
  Future<List<Map<String, dynamic>>> fetchPostLikeNotifications(
    String userId, {
    int limit = 30,
  }) {
    return _withSchemaFallback((ext) {
      final profileCols = ext ? _profileColumns : _legacyProfileColumns;
      return _client
          .from('post_likes')
          .select('''
            post_id,
            user_id,
            created_at,
            profiles!post_likes_user_id_fkey($profileCols),
            posts!post_likes_post_id_fkey!inner(id, author_id, caption, file_name)
          ''')
          .eq('posts.author_id', userId)
          .neq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(limit);
    });
  }

  /// Fetches recent comments left on [userId]'s posts by other members.
  Future<List<Map<String, dynamic>>> fetchCommentNotifications(
    String userId, {
    int limit = 30,
  }) {
    return _withSchemaFallback((ext) {
      final profileCols = ext ? _profileColumns : _legacyProfileColumns;
      return _client
          .from('comments')
          .select('''
            id,
            post_id,
            author_id,
            body,
            created_at,
            profiles!comments_author_id_fkey($profileCols),
            posts!comments_post_id_fkey!inner(id, author_id, caption, file_name)
          ''')
          .eq('posts.author_id', userId)
          .neq('author_id', userId)
          .order('created_at', ascending: false)
          .limit(limit);
    });
  }

  /// Fetches recent followers for [userId] with their profile details.
  Future<List<Map<String, dynamic>>> fetchFollowNotifications(
    String userId, {
    int limit = 30,
  }) {
    return _withSchemaFallback((ext) {
      final profileCols = ext ? _profileColumns : _legacyProfileColumns;
      return _client
          .from('follows')
          .select('''
            follower_id,
            created_at,
            profiles!follows_follower_id_fkey($profileCols)
          ''')
          .eq('following_id', userId)
          .order('created_at', ascending: false)
          .limit(limit);
    });
  }

  /// Subscribes to real-time INSERT/DELETE changes on `public.posts`.
  RealtimeChannel subscribeToPostChanges(void Function() onChanged) {
    return _client
        .channel('public:posts')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'posts',
          callback: (_) => onChanged(),
        )
        .subscribe();
  }

  /// Subscribes to real-time changes on `public.follows`.
  RealtimeChannel subscribeToFollowChanges(void Function() onChanged) {
    return _client
        .channel('public:follows')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'follows',
          callback: (_) => onChanged(),
        )
        .subscribe();
  }

  /// Fetches rows from `public.notifications` for [userId] ordered newest-first.
  Future<List<Map<String, dynamic>>> fetchNotifications(
    String userId, {
    int offset = 0,
    int limit = 10,
  }) async {
    final rows = await _client
        .from('notifications')
        .select('id, user_id, actor_id, type, post_id, comment_id, is_read, created_at')
        .eq('user_id', userId)
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Fetches exact unread notification count (`is_read = false`) for [userId].
  Future<int> fetchUnreadNotificationCount(String userId) async {
    final response = await _client
        .from('notifications')
        .select('id')
        .eq('user_id', userId)
        .eq('is_read', false)
        .count(CountOption.exact);
    return response.count;
  }

  /// Marks a single notification row as read (`is_read = true`).
  Future<void> markNotificationRead(String notificationId) {
    return _client
        .from('notifications')
        .update(<String, dynamic>{'is_read': true})
        .eq('id', notificationId);
  }

  /// Marks all unread notifications for [userId] as read (`is_read = true`).
  Future<void> markAllNotificationsRead(String userId) {
    return _client
        .from('notifications')
        .update(<String, dynamic>{'is_read': true})
        .eq('user_id', userId)
        .eq('is_read', false);
  }

  /// Subscribes to real-time INSERT events on `public.notifications` for [userId].
  RealtimeChannel subscribeToNotifications(
    String userId,
    void Function(Map<String, dynamic> newRecord) onNotification,
  ) {
    return _client
        .channel('notifications-$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: userId,
          ),
          callback: (payload) => onNotification(payload.newRecord),
        )
        .subscribe();
  }

  /// Unsubscribes and removes [channel] cleanly from the Supabase Realtime client.
  Future<String> removeRealtimeChannel(RealtimeChannel channel) {
    return _client.removeChannel(channel);
  }

  /// Sends a foreground heartbeat updating the caller's presence timestamp.
  Future<void> touchPresence() {
    return _client.rpc('touch_presence');
  }

  /// Updates the caller's presence visibility (`show_presence`) on the server.
  Future<void> setPresenceVisibility(bool show) {
    return _client.rpc(
      'set_presence_visibility',
      params: <String, dynamic>{'p_show': show},
    );
  }

  /// Reads the presence row (`last_seen_at`, `show_presence`) for [userId].
  Future<Map<String, dynamic>?> fetchUserPresence(String userId) {
    return _client
        .from('user_presence')
        .select('last_seen_at, show_presence')
        .eq('user_id', userId)
        .maybeSingle();
  }

  /// Fetches presence rows for multiple [userIds] in a single batched query
  /// (avoids N+1 requests when hydrating the Chats inbox).
  Future<List<Map<String, dynamic>>> fetchUserPresencesByIds(
    List<String> userIds,
  ) async {
    if (userIds.isEmpty) return const <Map<String, dynamic>>[];
    final rows = await _client
        .from('user_presence')
        .select('user_id, last_seen_at, show_presence')
        .inFilter('user_id', userIds);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Fetches recent direct messages involving [userId] ordered newest-first.
  Future<List<Map<String, dynamic>>> fetchDirectMessagesForUser(
    String userId, {
    int limit = 200,
  }) async {
    if (!_isValidUuid(userId)) return const <Map<String, dynamic>>[];
    final rows = await _client
        .from('direct_messages')
        .select('id, sender_id, recipient_id, body, created_at, read_at')
        .or('sender_id.eq.$userId,recipient_id.eq.$userId')
        .order('created_at', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Fetches messages exchanged between [userId] and [peerId] ordered oldest-first.
  Future<List<Map<String, dynamic>>> fetchConversationMessages({
    required String userId,
    required String peerId,
    int limit = 100,
  }) async {
    if (!_isValidUuid(userId) || !_isValidUuid(peerId)) {
      return const <Map<String, dynamic>>[];
    }
    final rows = await _client
        .from('direct_messages')
        .select('id, sender_id, recipient_id, body, created_at, read_at')
        .or(
          'and(sender_id.eq.$userId,recipient_id.eq.$peerId),'
          'and(sender_id.eq.$peerId,recipient_id.eq.$userId)',
        )
        .order('created_at', ascending: true)
        .limit(limit);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Inserts a direct message from [senderId] to [recipientId].
  Future<Map<String, dynamic>> sendDirectMessage({
    required String senderId,
    required String recipientId,
    required String body,
  }) {
    return _client
        .from('direct_messages')
        .insert(<String, dynamic>{
          'sender_id': senderId,
          'recipient_id': recipientId,
          'body': body.trim(),
        })
        .select('id, sender_id, recipient_id, body, created_at, read_at')
        .single();
  }

  /// Marks all incoming messages from [peerId] as read via `mark_dm_read` RPC.
  Future<void> markDirectMessagesRead(String peerId) async {
    const candidateParams = <String>[
      'p_peer_id',
      'p_sender_id',
      'peer_id',
      'other_user_id',
      'sender_id',
    ];
    PostgrestException? lastMissingParam;
    for (final paramName in candidateParams) {
      try {
        await _client.rpc(
          'mark_dm_read',
          params: <String, dynamic>{paramName: peerId},
        );
        return;
      } on PostgrestException catch (error) {
        if (error.code == 'PGRST202' || error.code == '42883') {
          lastMissingParam = error;
          continue;
        }
        rethrow;
      }
    }
    if (lastMissingParam != null) {
      throw lastMissingParam;
    }
  }

  /// Deletes a direct message by [messageId] (RLS restricts to sender).
  Future<void> deleteDirectMessage(String messageId) {
    return _client.from('direct_messages').delete().eq('id', messageId);
  }

  /// Subscribes to real-time INSERT events on `public.direct_messages` sent to [userId].
  RealtimeChannel subscribeToDirectMessages(
    String userId,
    void Function(Map<String, dynamic> newRecord) onMessage, {
    String? channelSuffix,
  }) {
    final suffix = channelSuffix ?? DateTime.now().microsecondsSinceEpoch;
    return _client
        .channel('direct_messages-$userId-$suffix')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'direct_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'recipient_id',
            value: userId,
          ),
          callback: (payload) => onMessage(payload.newRecord),
        )
        .subscribe();
  }

  /// Subscribes to real-time UPDATE events (e.g. `read_at`) on messages sent by [userId].
  RealtimeChannel subscribeToDirectMessageUpdates(
    String userId,
    void Function(Map<String, dynamic> updatedRecord) onUpdate, {
    String? channelSuffix,
  }) {
    final suffix = channelSuffix ?? DateTime.now().microsecondsSinceEpoch;
    return _client
        .channel('direct_messages_upd-$userId-$suffix')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'direct_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'sender_id',
            value: userId,
          ),
          callback: (payload) => onUpdate(payload.newRecord),
        )
        .subscribe();
  }

  /// Creates an ephemeral Realtime Broadcast channel for typing indicators between two users.
  RealtimeChannel createTypingChannel({
    required String userA,
    required String userB,
    required void Function(String senderId, bool isTyping) onTyping,
  }) {
    final ids = <String>[userA, userB]..sort();
    final roomName = 'dm-typing-${ids[0]}_${ids[1]}';
    final channel = _client.channel(
      roomName,
      opts: const RealtimeChannelConfig(self: false),
    );
    channel
        .onBroadcast(
          event: 'typing',
          callback: (payload) {
            final sender = payload['user_id']?.toString();
            final typing = payload['is_typing'] == true;
            if (sender != null && sender.isNotEmpty) {
              onTyping(sender, typing);
            }
          },
        )
        .subscribe();
    return channel;
  }

  /// Invokes the `cached-read` Edge Function (Upstash Redis) with a short
  /// timeout, returning `null` so callers transparently fall back to Postgres.
  Future<Map<String, dynamic>?> _invokeCachedRead(
    Map<String, dynamic> body,
  ) async {
    try {
      final res = await _client.functions
          .invoke('cached-read', body: body)
          .timeout(const Duration(seconds: 3));
      if (res.status < 200 || res.status >= 300) return null;
      final data = res.data;
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
    } catch (_) {
      // Edge Function not deployed yet, offline, or test fake: fall back silently.
    }
    return null;
  }

  /// Best-effort invalidation of the server-side Redis public feed cache.
  Future<void> invalidateFeedCache() async {
    try {
      if (_client.auth.currentSession == null) return;
      await _invokeCachedRead(<String, dynamic>{
        'action': 'invalidate',
        'resource': 'feed',
      });
    } catch (_) {
      // Best-effort only (and safe for test fakes without .auth).
    }
  }

  /// Fetches the app update configuration row from Redis cache (via `cached-read`)
  /// with automatic fallback to `public.app_config`.
  Future<Map<String, dynamic>?> fetchAppConfig() async {
    final cached = await _invokeCachedRead(
      const <String, dynamic>{'resource': 'app_config'},
    );
    final cachedRow = cached?['data'];
    if (cachedRow is Map) {
      return Map<String, dynamic>.from(cachedRow);
    }
    try {
      final rows = await _client.from('app_config').select().limit(1);
      if (rows.isNotEmpty) {
        return Map<String, dynamic>.from(rows.first);
      }
    } catch (_) {}
    return null;
  }
}
