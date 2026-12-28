import 'package:path/path.dart' as p;

import '../../domain/models/media_kind.dart';
import '../../domain/models/post.dart';

/// Shared validation rules and CDN URL transformation helpers for ImageKit
/// photos and Backblaze B2 videos.
abstract final class MediaUrlHelper {
  /// Public ImageKit CDN URL endpoint for OpenCampus.
  static const String imageKitEndpoint = 'https://ik.imagekit.io/opencampus';

  /// ImageKit client upload API endpoint.
  static const String imageKitUploadEndpoint =
      'https://upload.imagekit.io/api/v1/files/upload';

  /// Maximum allowed video clip duration in seconds.
  static const int maxVideoDurationSeconds = 60;

  /// Maximum compressed MP4 video size accepted by `b2-video-url`.
  static const int maxVideoUploadBytes = 25 * 1024 * 1024;

  /// Maximum size for general documents/audio stored in Supabase Storage.
  static const int maxGeneralUploadBytes = 50 * 1024 * 1024;

  /// User-facing validation error when a non-supported image format is picked.
  static const String unsupportedImageMessage =
      'Only JPG, PNG, WebP, and GIF images are supported.';

  /// User-facing validation error when a non-MP4 video is picked.
  static const String unsupportedVideoMessage =
      'Only MP4 videos are supported.';

  /// User-facing validation error when a video exceeds 60 seconds.
  static const String videoTooLongMessage =
      'Videos must be 60 seconds or shorter.';

  static const Set<String> _allowedImageExtensions = <String>{
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.gif',
  };

  static const Set<String> _allowedImageMimes = <String>{
    'image/jpeg',
    'image/jpg',
    'image/png',
    'image/webp',
    'image/gif',
  };

  /// Returns whether [fileName] / [mimeType] represents a supported photo
  /// format (`jpg`, `jpeg`, `png`, `webp`, or `gif`).
  static bool isAllowedImage({
    required String fileName,
    String? mimeType,
  }) {
    final ext = p.extension(fileName.trim()).toLowerCase();
    final normalizedMime = (mimeType ?? '').trim().toLowerCase();

    if (ext.isNotEmpty) {
      if (!_allowedImageExtensions.contains(ext)) {
        return false;
      }
      if (normalizedMime.startsWith('image/') &&
          !_allowedImageMimes.contains(normalizedMime)) {
        return false;
      }
      return true;
    }

    return _allowedImageMimes.contains(normalizedMime);
  }

  /// Returns whether [fileName] / [mimeType] represents an `.mp4` video.
  static bool isAllowedVideo({
    required String fileName,
    String? mimeType,
  }) {
    final ext = p.extension(fileName.trim()).toLowerCase();
    final normalizedMime = (mimeType ?? '').trim().toLowerCase();

    if (ext.isNotEmpty) {
      return ext == '.mp4';
    }
    return normalizedMime == 'video/mp4';
  }

  /// Returns whether [url] points to an ImageKit CDN resource.
  static bool isImageKitUrl(String? url) {
    final trimmed = url?.trim() ?? '';
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.toLowerCase() != 'https') return false;
    final host = uri.host.toLowerCase();
    return host == 'ik.imagekit.io' || host.endsWith('.ik.imagekit.io');
  }

  /// Appends ImageKit resize/quality transformations for fast feed/list views
  /// while leaving non-ImageKit URLs (legacy Supabase Storage posts) untouched.
  static String thumbnailUrl(
    String url, {
    int width = 720,
    int quality = 80,
  }) {
    final trimmed = url.trim();
    if (!isImageKitUrl(trimmed)) return url;

    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.queryParameters.containsKey('tr')) {
      return trimmed;
    }

    final separator = uri.hasQuery ? '&' : '?';
    return '$trimmed${separator}tr=w-$width,q-$quality,f-webp';
  }

  /// Returns the full-resolution URL for detail view inspection.
  static String fullUrl(String url) => url.trim();

  /// Returns whether [storagePath] points to a private Backblaze B2 video key.
  static bool isB2VideoStoragePath(String? storagePath) {
    final trimmed = storagePath?.trim() ?? '';
    return trimmed.startsWith('videos/');
  }

  /// Returns a thumbnail image URL for video [post] when backed by B2 + ImageKit,
  /// or `null` for legacy Supabase Storage videos whose `mediaUrl` is `.mp4`.
  static String? videoThumbnailUrl(Post post, {int width = 720}) {
    if (post.mediaKind != MediaKind.video) return null;
    final raw = post.mediaUrl?.trim() ?? '';
    if (raw.isEmpty) return null;
    if (!isB2VideoStoragePath(post.storagePath) && !isImageKitUrl(raw)) {
      return null;
    }
    return thumbnailUrl(raw, width: width);
  }
}
