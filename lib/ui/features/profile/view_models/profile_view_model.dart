import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/utils/media_url_helper.dart';
import '../../../../core/utils/username_validator.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/feed_repository.dart';
import '../../../../data/repositories/profile_repository.dart';
import '../../../../data/services/media_processing_service.dart';
import '../../../../domain/models/app_profile.dart';
import '../../../../domain/models/post.dart';
import '../../../../domain/models/user_presence.dart';

/// ViewModel managing a member's Instagram-style profile, follow stats, uploads, and saved bookmarks.
class ProfileViewModel extends ChangeNotifier {
  /// Creates a [ProfileViewModel].
  ProfileViewModel({
    required AuthRepository authRepository,
    required ProfileRepository profileRepository,
    required FeedRepository feedRepository,
  })  : _authRepository = authRepository,
        _profileRepository = profileRepository,
        _feedRepository = feedRepository;

  final AuthRepository _authRepository;
  final ProfileRepository _profileRepository;
  final FeedRepository _feedRepository;
  final ImagePicker _imagePicker = ImagePicker();

  AppProfile? _profile;
  UserPresence? _presence;
  String? _loadedUserId;
  int _loadEpoch = 0;
  List<Post> _myPosts = const <Post>[];
  List<Post> _savedPosts = const <Post>[];
  int _followerCount = 0;
  int _followingCount = 0;
  Uint8List? _pendingAvatarBytes;
  String? _pendingAvatarFileName;
  Uint8List? _pendingBannerBytes;
  String? _pendingBannerFileName;
  bool _clearBanner = false;
  bool _isLoading = true;
  bool _isLoadingMoreMyPosts = false;
  bool _hasMoreMyPosts = true;
  bool _isSaving = false;
  String? _errorMessage;
  String? _successMessage;

  /// Loaded user profile.
  AppProfile? get profile => _profile;

  /// Current owner presence snapshot, if loaded.
  UserPresence? get presence => _presence;

  /// Whether online / last-seen visibility is enabled for this account.
  bool get showOnlineStatus => _presence?.showPresence ?? true;

  /// Posts authored by the signed-in user.
  List<Post> get myPosts => _myPosts;

  /// Posts saved/bookmarked by the signed-in user.
  List<Post> get savedPosts => _savedPosts;

  /// Total accounts following the signed-in user.
  int get followerCount => _followerCount;

  /// Total accounts followed by the signed-in user.
  int get followingCount => _followingCount;

  /// Newly selected avatar bytes awaiting upload.
  Uint8List? get pendingAvatarBytes => _pendingAvatarBytes;

  /// Newly selected banner bytes awaiting upload.
  Uint8List? get pendingBannerBytes => _pendingBannerBytes;

  /// Whether the user requested removing their existing profile banner.
  bool get clearBanner => _clearBanner;

  /// Whether the initial profile fetch is running.
  bool get isLoading => _isLoading;

  /// Whether older posts authored by the signed-in user are currently loading.
  bool get isLoadingMoreMyPosts => _isLoadingMoreMyPosts;

  /// Whether more authored posts may be fetched via [loadMoreMyPosts].
  bool get hasMoreMyPosts => _hasMoreMyPosts;

  /// Whether profile updates are currently saving.
  bool get isSaving => _isSaving;

  /// Latest error message, if any.
  String? get errorMessage => _errorMessage;

  /// Latest confirmation message, if any.
  String? get successMessage => _successMessage;

  /// Whether a user session is active.
  bool get isSignedIn => _authRepository.isSignedIn;

  /// Signed-in user email address, if available.
  String? get email => _authRepository.currentUser?.email;

  /// Loads the current user's profile, follow counts, uploads, and saved posts.
  Future<void> load() async {
    final user = _authRepository.currentUser;
    final nextUserId = user?.id;
    final epoch = ++_loadEpoch;

    if (nextUserId != _loadedUserId) {
      _loadedUserId = nextUserId;
      _profile = null;
      _presence = null;
      _myPosts = const <Post>[];
      _savedPosts = const <Post>[];
      _followerCount = 0;
      _followingCount = 0;
      _isLoadingMoreMyPosts = false;
      _hasMoreMyPosts = true;
      _pendingAvatarBytes = null;
      _pendingAvatarFileName = null;
      _pendingBannerBytes = null;
      _pendingBannerFileName = null;
      _clearBanner = false;
      _errorMessage = null;
      _successMessage = null;
    }

    if (user == null) {
      _isLoading = false;
      notifyListeners();
      return;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final results = await Future.wait<dynamic>(<Future<dynamic>>[
        _profileRepository.getProfile(user.id),
        _feedRepository.getPosts(authorId: user.id),
        _feedRepository.getBookmarkedPosts(),
        _profileRepository.getFollowCounts(user.id),
      ]);
      if (epoch != _loadEpoch || _authRepository.currentUser?.id != user.id) {
        return;
      }

      _profile = (results[0] as AppProfile?) ??
          AppProfile(
            id: user.id,
            displayName: user.email?.split('@').first ?? 'Member',
          );
      final firstMyPosts = results[1] as List<Post>;
      _myPosts = firstMyPosts;
      _hasMoreMyPosts = firstMyPosts.length >= FeedRepository.defaultPageSize;
      _savedPosts = results[2] as List<Post>;
      try {
        final presence = await _profileRepository.getUserPresence(
          user.id,
          allowHiddenForOwner: true,
        );
        if (epoch == _loadEpoch && _authRepository.currentUser?.id == user.id) {
          _presence = presence;
        }
      } catch (_) {}
      if (epoch != _loadEpoch || _authRepository.currentUser?.id != user.id) {
        return;
      }
      final counts = results[3] as ({int followers, int following});
      _followerCount = counts.followers;
      _followingCount = counts.following;
    } catch (_) {
      if (epoch == _loadEpoch) {
        _errorMessage = 'Could not load profile.';
      }
    } finally {
      if (epoch == _loadEpoch) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Optimistically replaces a post across authored and saved lists.
  void updatePostOptimistic(Post updated) {
    _myPosts = _myPosts
        .map((p) => p.id == updated.id ? updated : p)
        .toList(growable: false);
    if (updated.isBookmarkedByMe) {
      final exists = _savedPosts.any((p) => p.id == updated.id);
      _savedPosts = exists
          ? _savedPosts
              .map((p) => p.id == updated.id ? updated : p)
              .toList(growable: false)
          : <Post>[updated, ..._savedPosts];
    } else {
      _savedPosts = _savedPosts
          .where((p) => p.id != updated.id)
          .toList(growable: false);
    }
    notifyListeners();
  }

  /// Optimistically removes a deleted post from authored and saved lists.
  void removePostOptimistic(String postId) {
    _myPosts = _myPosts.where((p) => p.id != postId).toList(growable: false);
    _savedPosts =
        _savedPosts.where((p) => p.id != postId).toList(growable: false);
    notifyListeners();
  }

  /// Loads the next page of posts authored by the signed-in user.
  Future<void> loadMoreMyPosts() async {
    final user = _authRepository.currentUser;
    if (user == null ||
        _isLoading ||
        _isLoadingMoreMyPosts ||
        !_hasMoreMyPosts) {
      return;
    }
    final epoch = _loadEpoch;
    _isLoadingMoreMyPosts = true;
    notifyListeners();
    try {
      final nextPage = await _feedRepository.getPosts(
        authorId: user.id,
        offset: _myPosts.length,
        limit: FeedRepository.defaultPageSize,
      );
      if (epoch != _loadEpoch || _authRepository.currentUser?.id != user.id) {
        return;
      }
      if (nextPage.length < FeedRepository.defaultPageSize) {
        _hasMoreMyPosts = false;
      }
      if (nextPage.isNotEmpty) {
        final existingIds = _myPosts.map((p) => p.id).toSet();
        final unique = nextPage
            .where((p) => !existingIds.contains(p.id))
            .toList(growable: false);
        if (unique.isNotEmpty) {
          _myPosts = <Post>[..._myPosts, ...unique];
        }
      }
    } catch (_) {
      // Keep loaded posts intact on transient failures.
    } finally {
      if (epoch == _loadEpoch) {
        _isLoadingMoreMyPosts = false;
        notifyListeners();
      }
    }
  }

  /// Picks raw avatar image bytes from gallery so callers can present a crop preview.
  Future<({Uint8List bytes, String fileName})?> pickAvatarBytes() async {
    _errorMessage = null;
    final picked = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 92,
    );
    if (picked == null) return null;

    final fileName = p.basename(picked.name);
    if (!MediaUrlHelper.isAllowedImage(
      fileName: fileName,
      mimeType: picked.mimeType,
    )) {
      _errorMessage = MediaUrlHelper.unsupportedImageMessage;
      notifyListeners();
      return null;
    }

    return (bytes: await picked.readAsBytes(), fileName: fileName);
  }

  /// Stores cropped avatar bytes in the edit sheet draft.
  void setPendingAvatar(Uint8List bytes, String fileName) {
    _pendingAvatarBytes = bytes;
    _pendingAvatarFileName = fileName;
    _successMessage = null;
    notifyListeners();
  }

  /// Picks raw banner image bytes from gallery so callers can present a crop preview.
  Future<({Uint8List bytes, String fileName})?> pickBannerBytes() async {
    _errorMessage = null;
    final picked = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 2000,
      maxHeight: 1400,
      imageQuality: 92,
    );
    if (picked == null) return null;

    final fileName = p.basename(picked.name);
    if (!MediaUrlHelper.isAllowedImage(
      fileName: fileName,
      mimeType: picked.mimeType,
    )) {
      _errorMessage = MediaUrlHelper.unsupportedImageMessage;
      notifyListeners();
      return null;
    }

    return (bytes: await picked.readAsBytes(), fileName: fileName);
  }

  /// Stores cropped banner bytes in the edit sheet draft.
  void setPendingBanner(Uint8List bytes, String fileName) {
    _pendingBannerBytes = bytes;
    _pendingBannerFileName = fileName;
    _clearBanner = false;
    _successMessage = null;
    notifyListeners();
  }

  /// Uploads pre-cropped banner [bytes] directly to Supabase.
  Future<bool> saveBannerBytes(Uint8List bytes, String fileName) async {
    final user = _authRepository.currentUser;
    if (user == null) return false;

    _isSaving = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _profile = await _profileRepository.saveBanner(
        userId: user.id,
        bannerBytes: bytes,
        bannerFileName: fileName,
      );
      _pendingBannerBytes = null;
      _pendingBannerFileName = null;
      _clearBanner = false;
      _successMessage = 'Banner updated.';
      return true;
    } on MediaValidationException catch (error) {
      _errorMessage = error.message;
      return false;
    } on PostgrestException catch (error) {
      _errorMessage = error.message;
      return false;
    } on StorageException catch (error) {
      _errorMessage = error.message;
      return false;
    } catch (_) {
      _errorMessage = 'Could not update banner.';
      return false;
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  /// Picks a new avatar image from the gallery (`jpg`/`png`/`webp`/`gif`).
  Future<void> pickAvatar() async {
    _errorMessage = null;
    final picked = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1080,
      maxHeight: 1080,
      imageQuality: 85,
    );
    if (picked == null) return;

    final fileName = p.basename(picked.name);
    if (!MediaUrlHelper.isAllowedImage(
      fileName: fileName,
      mimeType: picked.mimeType,
    )) {
      _errorMessage = MediaUrlHelper.unsupportedImageMessage;
      notifyListeners();
      return;
    }

    _pendingAvatarBytes = await picked.readAsBytes();
    _pendingAvatarFileName = fileName;
    _successMessage = null;
    notifyListeners();
  }

  /// Picks a new banner image from the gallery for the edit sheet draft.
  Future<void> pickBanner() async {
    _errorMessage = null;
    final picked = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 900,
      imageQuality: 88,
    );
    if (picked == null) return;

    final fileName = p.basename(picked.name);
    if (!MediaUrlHelper.isAllowedImage(
      fileName: fileName,
      mimeType: picked.mimeType,
    )) {
      _errorMessage = MediaUrlHelper.unsupportedImageMessage;
      notifyListeners();
      return;
    }

    _pendingBannerBytes = await picked.readAsBytes();
    _pendingBannerFileName = fileName;
    _clearBanner = false;
    _successMessage = null;
    notifyListeners();
  }

  /// Marks the banner to be cleared on save and discards any pending pick.
  void clearSelectedBanner() {
    _pendingBannerBytes = null;
    _pendingBannerFileName = null;
    _clearBanner = true;
    notifyListeners();
  }

  /// Discards unsaved avatar/banner draft selections when closing the edit sheet.
  void discardDraftMedia() {
    _pendingAvatarBytes = null;
    _pendingAvatarFileName = null;
    _pendingBannerBytes = null;
    _pendingBannerFileName = null;
    _clearBanner = false;
  }

  /// Picks a banner image from the gallery and uploads it immediately.
  Future<bool> pickAndSaveBanner() async {
    final user = _authRepository.currentUser;
    if (user == null) return false;
    final picked = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 900,
      imageQuality: 88,
    );
    if (picked == null) return false;

    final fileName = p.basename(picked.name);
    if (!MediaUrlHelper.isAllowedImage(
      fileName: fileName,
      mimeType: picked.mimeType,
    )) {
      _errorMessage = MediaUrlHelper.unsupportedImageMessage;
      notifyListeners();
      return false;
    }

    final bytes = await picked.readAsBytes();

    _isSaving = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _profile = await _profileRepository.saveBanner(
        userId: user.id,
        bannerBytes: bytes,
        bannerFileName: fileName,
      );
      _pendingBannerBytes = null;
      _pendingBannerFileName = null;
      _clearBanner = false;
      _successMessage = 'Banner updated.';
      return true;
    } on MediaValidationException catch (error) {
      _errorMessage = error.message;
      return false;
    } on PostgrestException catch (error) {
      _errorMessage = error.message;
      return false;
    } on StorageException catch (error) {
      _errorMessage = error.message;
      return false;
    } on AuthException catch (error) {
      _errorMessage = error.message;
      return false;
    } catch (_) {
      _errorMessage = 'Could not update banner.';
      return false;
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  /// Removes the saved profile banner image immediately.
  Future<bool> removeSavedBanner() async {
    final user = _authRepository.currentUser;
    if (user == null) return false;

    _isSaving = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _profile = await _profileRepository.saveBanner(userId: user.id);
      _pendingBannerBytes = null;
      _pendingBannerFileName = null;
      _clearBanner = false;
      _successMessage = 'Banner removed.';
      return true;
    } catch (_) {
      _errorMessage = 'Could not remove banner.';
      return false;
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  /// Updates only the Instagram-style floating avatar note bubble.
  Future<bool> saveStatusNote(String statusNote) async {
    final user = _authRepository.currentUser;
    if (user == null) return false;

    _isSaving = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _profile = await _profileRepository.saveStatusNote(
        userId: user.id,
        statusNote: statusNote,
      );
      _successMessage = statusNote.trim().isEmpty ? 'Note cleared.' : 'Note shared.';
      return true;
    } on PostgrestException catch (error) {
      _errorMessage = error.message;
      return false;
    } catch (_) {
      _errorMessage = 'Could not update note.';
      return false;
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  /// Persists updated profile fields to Supabase and returns `true` on success.
  Future<bool> save({
    required String displayName,
    required String campusTag,
    required String username,
    required String bio,
    String statusNote = '',
    String websiteUrl = '',
  }) async {
    final user = _authRepository.currentUser;
    if (user == null) return false;

    final normalizedHandle = UsernameValidator.normalize(username);
    if (normalizedHandle.isNotEmpty) {
      final formatError = UsernameValidator.validate(normalizedHandle);
      if (formatError != null) {
        _errorMessage = formatError;
        notifyListeners();
        return false;
      }
    }

    _isSaving = true;
    _errorMessage = null;
    _successMessage = null;
    notifyListeners();

    try {
      if (normalizedHandle.isNotEmpty) {
        final available = await _profileRepository.isUsernameAvailable(
          username: normalizedHandle,
          userId: user.id,
        );
        if (!available) {
          _errorMessage =
              'Username @$normalizedHandle has already been used and cannot be created again.';
          return false;
        }
      }

      _profile = await _profileRepository.saveProfile(
        userId: user.id,
        displayName: displayName,
        campusTag: campusTag,
        bio: bio,
        statusNote: statusNote,
        websiteUrl: websiteUrl,
        username: normalizedHandle,
        avatarBytes: _pendingAvatarBytes,
        avatarFileName: _pendingAvatarFileName,
        bannerBytes: _pendingBannerBytes,
        bannerFileName: _pendingBannerFileName,
        clearBanner: _clearBanner,
      );
      _pendingAvatarBytes = null;
      _pendingAvatarFileName = null;
      _pendingBannerBytes = null;
      _pendingBannerFileName = null;
      _clearBanner = false;
      _successMessage = 'Profile saved.';
      return true;
    } on MediaValidationException catch (error) {
      _errorMessage = error.message;
      return false;
    } on PostgrestException catch (error) {
      final msg = error.message.toLowerCase();
      if (error.code == '23505' ||
          msg.contains('already been used') ||
          msg.contains('duplicate') ||
          msg.contains('unique')) {
        _errorMessage =
            'That username has already been used and cannot be created again.';
      } else {
        _errorMessage = error.message;
      }
      return false;
    } on StorageException catch (error) {
      _errorMessage = error.message;
      return false;
    } on AuthException catch (error) {
      _errorMessage = error.message;
      return false;
    } catch (_) {
      _errorMessage = 'Failed to save profile.';
      return false;
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  /// Toggles whether other members can see the caller's online/last-seen status.
  Future<bool> togglePresenceVisibility(bool show) async {
    final previous = _presence;
    _presence = UserPresence(
      lastSeenAt: previous?.lastSeenAt ?? DateTime.now(),
      showPresence: show,
    );
    notifyListeners();
    try {
      await _profileRepository.setPresenceVisibility(show);
      return true;
    } catch (_) {
      _presence = previous;
      notifyListeners();
      return false;
    }
  }

  /// Signs out the current user.
  Future<void> signOut() async {
    await _authRepository.signOut();
    await load();
  }

  /// Permanently deletes the signed-in account on the server.
  Future<void> deleteAccount() async {
    await _authRepository.deleteAccount();
    await load();
  }
}
