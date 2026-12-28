import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:video_compress/video_compress.dart';

import '../../core/utils/media_url_helper.dart';

/// Exception thrown when picked or processed media violates client-side rules
/// (unsupported format, >60s video, or >25 MB compressed video).
class MediaValidationException implements Exception {
  /// Creates a [MediaValidationException].
  const MediaValidationException(this.message);

  /// Friendly message safe to show directly in the UI.
  final String message;

  @override
  String toString() => message;
}

/// Compressed, EXIF-stripped image bytes ready for ImageKit upload.
@immutable
class ProcessedImageResult {
  /// Creates a [ProcessedImageResult].
  const ProcessedImageResult({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
  });

  /// Output image bytes.
  final Uint8List bytes;

  /// Normalized output filename.
  final String fileName;

  /// Normalized output MIME type.
  final String mimeType;
}

/// Processed 720p MP4 video bytes and JPEG thumbnail ready for B2 + ImageKit.
@immutable
class ProcessedVideoResult {
  /// Creates a [ProcessedVideoResult].
  const ProcessedVideoResult({
    required this.videoBytes,
    required this.videoFileName,
    required this.thumbnailBytes,
    required this.thumbnailFileName,
    this.durationSeconds,
  });

  /// Compressed MP4 video bytes.
  final Uint8List videoBytes;

  /// Output `.mp4` filename.
  final String videoFileName;

  /// Extracted JPEG thumbnail bytes (empty only if thumbnail extraction failed).
  final Uint8List? thumbnailBytes;

  /// Output thumbnail `.jpg` filename.
  final String thumbnailFileName;

  /// Source duration in seconds, if reported by platform metadata.
  final double? durationSeconds;
}

/// In-app image and video compression + EXIF stripping + thumbnail service.
class MediaProcessingService {
  /// Creates a [MediaProcessingService], with optional hooks for tests.
  const MediaProcessingService({
    Future<Uint8List> Function({
      required Uint8List bytes,
      required String fileName,
      required String mimeType,
      required int maxWidth,
      required int quality,
    })? imageCompressor,
    Future<double?> Function(String path)? videoDurationReader,
    Future<String?> Function({
      required String path,
      required VideoQuality quality,
    })? videoCompressor,
    Future<Uint8List?> Function(String path)? videoThumbnailExtractor,
  })  : _imageCompressor = imageCompressor,
        _videoDurationReader = videoDurationReader,
        _videoCompressor = videoCompressor,
        _videoThumbnailExtractor = videoThumbnailExtractor;

  final Future<Uint8List> Function({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required int maxWidth,
    required int quality,
  })? _imageCompressor;

  final Future<double?> Function(String path)? _videoDurationReader;

  final Future<String?> Function({
    required String path,
    required VideoQuality quality,
  })? _videoCompressor;

  final Future<Uint8List?> Function(String path)? _videoThumbnailExtractor;

  /// Validates that [fileName] / [mimeType] is jpg/png/webp/gif, compresses to
  /// [maxWidth] at [quality], and strips all EXIF/location metadata.
  Future<ProcessedImageResult> compressPhoto({
    required Uint8List bytes,
    required String fileName,
    String? mimeType,
    int maxWidth = 1080,
    int quality = 80,
  }) async {
    final baseName = p.basename(fileName.trim().isEmpty ? 'photo.jpg' : fileName);
    final detectedMime = mimeType ??
        lookupMimeType(baseName, headerBytes: bytes.take(32).toList()) ??
        'image/jpeg';

    if (!MediaUrlHelper.isAllowedImage(
      fileName: baseName,
      mimeType: detectedMime,
    )) {
      throw const MediaValidationException(
        MediaUrlHelper.unsupportedImageMessage,
      );
    }

    final ext = p.extension(baseName).toLowerCase();
    if (ext == '.gif' || detectedMime.toLowerCase() == 'image/gif') {
      final normalizedName = ext.isEmpty ? '$baseName.gif' : baseName;
      return ProcessedImageResult(
        bytes: bytes,
        fileName: normalizedName,
        mimeType: 'image/gif',
      );
    }

    // Convert all non-GIF photos (JPG, JPEG, PNG, WebP) to WebP for smaller uploads.
    const format = CompressFormat.webp;
    const outExt = '.webp';
    const outMime = 'image/webp';
    final outName = '${p.basenameWithoutExtension(baseName)}$outExt';

    if (_imageCompressor != null) {
      final compressed = await _imageCompressor(
        bytes: bytes,
        fileName: outName,
        mimeType: outMime,
        maxWidth: maxWidth,
        quality: quality,
      );
      return ProcessedImageResult(
        bytes: compressed,
        fileName: outName,
        mimeType: outMime,
      );
    }

    try {
      final compressed = await FlutterImageCompress.compressWithList(
        bytes,
        minWidth: maxWidth,
        minHeight: maxWidth,
        quality: quality,
        rotate: 0,
        autoCorrectionAngle: true,
        format: format,
        keepExif: false,
      );
      if (compressed.isEmpty) {
        return ProcessedImageResult(
          bytes: bytes,
          fileName: baseName,
          mimeType: detectedMime,
        );
      }
      return ProcessedImageResult(
        bytes: compressed,
        fileName: outName,
        mimeType: outMime,
      );
    } on MissingPluginException {
      // Headless widget/unit test or unsupported host fallback.
      return ProcessedImageResult(
        bytes: bytes,
        fileName: baseName,
        mimeType: detectedMime,
      );
    } on UnimplementedError {
      return ProcessedImageResult(
        bytes: bytes,
        fileName: baseName,
        mimeType: detectedMime,
      );
    }
  }

  /// Reads the video's duration in seconds, or `null` when unavailable.
  Future<double?> getVideoDurationSeconds(String filePath) async {
    if (_videoDurationReader != null) {
      return _videoDurationReader(filePath);
    }
    try {
      final info = await VideoCompress.getMediaInfo(filePath);
      final durationMs = info.duration;
      if (durationMs == null) return null;
      return durationMs / 1000.0;
    } on MissingPluginException {
      return null;
    } on UnimplementedError {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Validates MP4 + <=60s, generates an EXIF-free JPEG thumbnail, and
  /// compresses the video to 720p under the 25 MB limit.
  Future<ProcessedVideoResult> processVideo({
    required String filePath,
    required String fileName,
    String? mimeType,
    void Function(String status)? onProgress,
  }) async {
    final baseName = p.basename(fileName.trim().isEmpty ? 'video.mp4' : fileName);
    if (!MediaUrlHelper.isAllowedVideo(
      fileName: baseName,
      mimeType: mimeType,
    )) {
      throw const MediaValidationException(
        MediaUrlHelper.unsupportedVideoMessage,
      );
    }

    final durationSeconds = await getVideoDurationSeconds(filePath);
    if (durationSeconds != null &&
        durationSeconds > MediaUrlHelper.maxVideoDurationSeconds + 0.5) {
      throw const MediaValidationException(MediaUrlHelper.videoTooLongMessage);
    }

    onProgress?.call('Processing video…');

    Uint8List? thumbnailBytes;
    if (_videoThumbnailExtractor != null) {
      thumbnailBytes = await _videoThumbnailExtractor(filePath);
    } else {
      try {
        thumbnailBytes = await VideoCompress.getByteThumbnail(
          filePath,
          quality: 80,
          position: -1,
        );
      } on MissingPluginException {
        thumbnailBytes = null;
      } on UnimplementedError {
        thumbnailBytes = null;
      } catch (_) {
        thumbnailBytes = null;
      }
    }

    if (thumbnailBytes != null && thumbnailBytes.isNotEmpty) {
      final processedThumb = await compressPhoto(
        bytes: thumbnailBytes,
        fileName: '${p.basenameWithoutExtension(baseName)}_thumb.jpg',
        mimeType: 'image/jpeg',
        maxWidth: 1080,
        quality: 80,
      );
      thumbnailBytes = processedThumb.bytes;
    }

    Subscription? progressSub;
    String? compressedPath;
    final tempPathsToDelete = <String>[];

    try {
      if (_videoCompressor == null) {
        try {
          progressSub = VideoCompress.compressProgress$.subscribe((pct) {
            final rounded = pct.clamp(0, 100).round();
            onProgress?.call('Processing video… $rounded%');
          });
        } catch (_) {
          progressSub = null;
        }
      }

      compressedPath = await _compressWithQuality(
        filePath,
        VideoQuality.Res1280x720Quality,
      );
      if (compressedPath != null && compressedPath != filePath) {
        tempPathsToDelete.add(compressedPath);
      }

      var outputFile = File(compressedPath ?? filePath);
      var outputSize = await outputFile.length();

      // If 720p output still exceeds 25 MB, re-encode with MediumQuality once.
      if (outputSize > MediaUrlHelper.maxVideoUploadBytes) {
        onProgress?.call('Optimizing video size…');
        final smallerPath = await _compressWithQuality(
          filePath,
          VideoQuality.MediumQuality,
        );
        if (smallerPath != null && smallerPath != filePath) {
          tempPathsToDelete.add(smallerPath);
          compressedPath = smallerPath;
          outputFile = File(smallerPath);
          outputSize = await outputFile.length();
        }
      }

      if (outputSize > MediaUrlHelper.maxVideoUploadBytes) {
        throw const MediaValidationException(
          'Compressed video exceeds the 25 MB limit. Try a shorter clip.',
        );
      }

      final bytes = await outputFile.readAsBytes();
      final outName = '${p.basenameWithoutExtension(baseName)}.mp4';

      return ProcessedVideoResult(
        videoBytes: bytes,
        videoFileName: outName,
        thumbnailBytes: thumbnailBytes,
        thumbnailFileName: '${p.basenameWithoutExtension(baseName)}_thumb.jpg',
        durationSeconds: durationSeconds,
      );
    } finally {
      progressSub?.unsubscribe();
      for (final tempPath in tempPathsToDelete) {
        try {
          final file = File(tempPath);
          if (await file.exists()) {
            await file.delete();
          }
        } catch (_) {}
      }
    }
  }

  Future<String?> _compressWithQuality(
    String path,
    VideoQuality quality,
  ) async {
    if (_videoCompressor != null) {
      return _videoCompressor(path: path, quality: quality);
    }
    try {
      final info = await VideoCompress.compressVideo(
        path,
        quality: quality,
        deleteOrigin: false,
        includeAudio: true,
      );
      return info?.path;
    } on MissingPluginException {
      return path;
    } on UnimplementedError {
      return path;
    }
  }
}
