import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:open_campus/core/utils/media_url_helper.dart';
import 'package:open_campus/data/repositories/feed_repository.dart';
import 'package:open_campus/data/repositories/profile_repository.dart';
import 'package:open_campus/data/services/media_processing_service.dart';
import 'package:open_campus/data/services/supabase_service.dart';
import 'package:open_campus/domain/models/app_profile.dart';
import 'package:open_campus/domain/models/media_kind.dart';
import 'package:open_campus/domain/models/post.dart';
import 'package:open_campus/ui/core/theme/app_theme.dart';
import 'package:open_campus/ui/core/widgets/video_player_dialog.dart';
import 'package:open_campus/ui/features/composer/view_models/composer_view_model.dart';
import 'package:open_campus/ui/features/feed/views/post_card.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_compress/video_compress.dart';
import 'package:video_player/video_player.dart';

class _FakeUser extends Fake implements User {
  @override
  String get id => 'user-1';
}

class _FakeFunctionsClient extends Fake implements FunctionsClient {
  int imagekitAuthCalls = 0;
  int b2UploadCalls = 0;
  int b2PlayCalls = 0;
  bool return401 = false;

  @override
  Future<FunctionResponse> invoke(
    String functionName, {
    Map<String, String>? headers,
    Object? body,
    Iterable<MultipartFile>? files,
    Map<String, dynamic>? queryParameters,
    HttpMethod method = HttpMethod.post,
    String? region,
    Future<void>? abortSignal,
  }) async {
    if (return401) {
      throw const FunctionException(status: 401, details: 'Unauthorized');
    }
    if (functionName == 'imagekit-auth') {
      imagekitAuthCalls += 1;
      return FunctionResponse(
        status: 200,
        data: <String, dynamic>{
          'token': 'tok_123',
          'expire': 1799999999,
          'signature': 'sig_abc',
          'publicKey': 'public_test_key',
          'folder': '/posts',
        },
      );
    }
    if (functionName == 'b2-video-url') {
      final map = body is Map ? body : const <String, dynamic>{};
      if (map['action'] == 'upload') {
        b2UploadCalls += 1;
        return FunctionResponse(
          status: 200,
          data: <String, dynamic>{
            'uploadUrl': 'https://b2.example.com/upload-slot',
            'key': 'videos/user-1/uuid.mp4',
          },
        );
      }
      if (map['action'] == 'play') {
        b2PlayCalls += 1;
        return FunctionResponse(
          status: 200,
          data: <String, dynamic>{
            'playUrl': 'https://b2.example.com/play-slot?v=$b2PlayCalls',
          },
        );
      }
    }
    return FunctionResponse(status: 404, data: null);
  }
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {
  _FakeSupabaseClient([_FakeFunctionsClient? functionsClient])
      : _functions = functionsClient ?? _FakeFunctionsClient();

  final _FakeFunctionsClient _functions;

  @override
  FunctionsClient get functions => _functions;
}

class _FakeMediaProcessingService extends MediaProcessingService {
  _FakeMediaProcessingService({
    this.durationSeconds = 12,
    this.compressedSizeBytes = 1024,
  });

  final double? durationSeconds;
  final int compressedSizeBytes;

  @override
  Future<ProcessedImageResult> compressPhoto({
    required Uint8List bytes,
    required String fileName,
    String? mimeType,
    int maxWidth = 1080,
    int quality = 80,
  }) async {
    if (!MediaUrlHelper.isAllowedImage(
      fileName: fileName,
      mimeType: mimeType,
    )) {
      throw const MediaValidationException(
        MediaUrlHelper.unsupportedImageMessage,
      );
    }
    return ProcessedImageResult(
      bytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
      fileName: fileName.endsWith('.png') ? fileName : 'compressed.jpg',
      mimeType: fileName.endsWith('.png') ? 'image/png' : 'image/jpeg',
    );
  }

  @override
  Future<double?> getVideoDurationSeconds(String filePath) async =>
      durationSeconds;

  @override
  Future<ProcessedVideoResult> processVideo({
    required String filePath,
    required String fileName,
    String? mimeType,
    void Function(String status)? onProgress,
  }) async {
    if (!MediaUrlHelper.isAllowedVideo(
      fileName: fileName,
      mimeType: mimeType,
    )) {
      throw const MediaValidationException(
        MediaUrlHelper.unsupportedVideoMessage,
      );
    }
    if (durationSeconds != null &&
        durationSeconds! > MediaUrlHelper.maxVideoDurationSeconds + 0.5) {
      throw const MediaValidationException(MediaUrlHelper.videoTooLongMessage);
    }
    onProgress?.call('Processing video… 100%');
    return ProcessedVideoResult(
      videoBytes: Uint8List(compressedSizeBytes),
      videoFileName: 'clip.mp4',
      thumbnailBytes: Uint8List.fromList(<int>[9, 8, 7]),
      thumbnailFileName: 'clip_thumb.jpg',
      durationSeconds: durationSeconds,
    );
  }
}

class _RecordingSupabaseService extends SupabaseService {
  _RecordingSupabaseService() : super(client: _FakeSupabaseClient());

  final List<String> actions = <String>[];
  final List<String> deletedSupabasePaths = <String>[];
  final Map<String, String> sessionPlayCache = <String, String>{};
  int b2PlayInvokeCount = 0;

  @override
  User? get currentUser => _FakeUser();

  @override
  Future<({String url, String fileId})> uploadImageToImageKit({
    required Uint8List bytes,
    required String fileName,
  }) async {
    actions.add('imagekit:$fileName');
    return (
      url: 'https://ik.imagekit.io/opencampus/$fileName',
      fileId: 'ik_file_123',
    );
  }

  @override
  Future<String> uploadVideoToB2({required Uint8List bytes}) async {
    actions.add('b2-upload:${bytes.lengthInBytes}');
    return 'videos/user-1/clip.mp4';
  }

  @override
  Future<String> getVideoPlayUrl({
    required String storagePath,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && sessionPlayCache.containsKey(storagePath)) {
      return sessionPlayCache[storagePath]!;
    }
    b2PlayInvokeCount += 1;
    final url =
        'https://f005.backblazeb2.com/file/opencampus-videos/$storagePath?v=$b2PlayInvokeCount';
    sessionPlayCache[storagePath] = url;
    return url;
  }

  @override
  Future<String> uploadBytes({
    required String storagePath,
    required Uint8List bytes,
    String? contentType,
  }) async {
    actions.add('supabase-storage:$storagePath');
    return 'https://iauztdmldrdayrkpodqw.supabase.co/storage/v1/object/public/uploads/$storagePath';
  }

  @override
  Future<void> deleteUploadedObject(String storagePath) async {
    deletedSupabasePaths.add(storagePath);
  }

  @override
  Future<void> deletePost(String postId) async {
    actions.add('delete-post:$postId');
  }

  @override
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
  }) async {
    return <String, dynamic>{
      'id': 'post-new',
      'author_id': authorId,
      'caption': caption,
      'media_kind': mediaKind,
      'media_url': mediaUrl,
      'media_urls': mediaUrls,
      'storage_path': storagePath,
      'file_name': fileName,
      'file_size_bytes': fileSizeBytes,
      'mime_type': mimeType,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'profiles': <String, dynamic>{
        'id': authorId,
        'display_name': 'Aditya Kumar',
        'username': 'a8ityakumar',
      },
      'post_likes': const <dynamic>[],
      'post_bookmarks': const <dynamic>[],
      'comments': const <dynamic>[],
    };
  }

  @override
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
  }) async {
    return <String, dynamic>{
      'id': userId,
      'display_name': displayName,
      'campus_tag': campusTag,
      'bio': bio,
      'avatar_url': avatarUrl,
      'banner_url': bannerUrl,
    };
  }
}

class _FakeVideoPlayerController extends Fake implements VideoPlayerController {
  _FakeVideoPlayerController({required this.shouldThrow403});

  final bool shouldThrow403;
  final ValueNotifier<VideoPlayerValue> _notifier =
      ValueNotifier<VideoPlayerValue>(const VideoPlayerValue.uninitialized());

  @override
  VideoPlayerValue get value => _notifier.value;

  @override
  void addListener(VoidCallback listener) => _notifier.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _notifier.removeListener(listener);

  @override
  Future<void> initialize() async {
    if (shouldThrow403) {
      throw Exception('PlatformException(VideoError, Http 403 Forbidden, null)');
    }
    _notifier.value = const VideoPlayerValue(
      duration: Duration(seconds: 30),
      size: Size(1280, 720),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async {
    _notifier.value = _notifier.value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    _notifier.value = _notifier.value.copyWith(isPlaying: false);
  }

  @override
  Future<void> dispose() async {
    _notifier.dispose();
  }
}

void main() {
  setUp(SupabaseService.clearPlayUrlCache);

  group('MediaUrlHelper', () {
    test('validates allowed image and video extensions', () {
      expect(MediaUrlHelper.isAllowedImage(fileName: 'pic.jpg'), isTrue);
      expect(MediaUrlHelper.isAllowedImage(fileName: 'pic.JPEG'), isTrue);
      expect(MediaUrlHelper.isAllowedImage(fileName: 'pic.png'), isTrue);
      expect(MediaUrlHelper.isAllowedImage(fileName: 'pic.webp'), isTrue);
      expect(MediaUrlHelper.isAllowedImage(fileName: 'anim.gif'), isTrue);
      expect(MediaUrlHelper.isAllowedImage(fileName: 'photo.heic'), isFalse);
      expect(MediaUrlHelper.isAllowedImage(fileName: 'vector.svg'), isFalse);

      expect(MediaUrlHelper.isAllowedVideo(fileName: 'lecture.mp4'), isTrue);
      expect(MediaUrlHelper.isAllowedVideo(fileName: 'clip.MP4'), isTrue);
      expect(MediaUrlHelper.isAllowedVideo(fileName: 'iphone.mov'), isFalse);
      expect(MediaUrlHelper.isAllowedVideo(fileName: 'screen.webm'), isFalse);
    });

    test('applies ImageKit thumbnail transform only to ImageKit URLs', () {
      const ikUrl = 'https://ik.imagekit.io/opencampus/posts/pic.jpg';
      expect(
        MediaUrlHelper.thumbnailUrl(ikUrl),
        'https://ik.imagekit.io/opencampus/posts/pic.jpg?tr=w-720,q-80,f-webp',
      );
      expect(MediaUrlHelper.fullUrl(ikUrl), ikUrl);

      const legacySupabaseUrl =
          'https://iauztdmldrdayrkpodqw.supabase.co/storage/v1/object/public/uploads/u1/old.jpg';
      expect(
        MediaUrlHelper.thumbnailUrl(legacySupabaseUrl),
        legacySupabaseUrl,
      );
    });

    test('resolves video thumbnails only for B2/ImageKit video posts', () {
      final b2Post = Post(
        id: 'v1',
        authorId: 'u1',
        author: const AppProfile(id: 'u1', displayName: 'Alex'),
        caption: 'Campus reel',
        mediaKind: MediaKind.video,
        mediaUrl: 'https://ik.imagekit.io/opencampus/thumb.jpg',
        storagePath: 'videos/u1/abc.mp4',
        createdAt: DateTime(2026, 12, 14),
      );
      expect(
        MediaUrlHelper.videoThumbnailUrl(b2Post),
        'https://ik.imagekit.io/opencampus/thumb.jpg?tr=w-720,q-80,f-webp',
      );

      final legacyVideoPost = Post(
        id: 'v2',
        authorId: 'u1',
        author: const AppProfile(id: 'u1', displayName: 'Alex'),
        caption: 'Old Supabase video',
        mediaKind: MediaKind.video,
        mediaUrl:
            'https://iauztdmldrdayrkpodqw.supabase.co/storage/v1/object/public/uploads/u1/old.mp4',
        storagePath: 'u1/old.mp4',
        createdAt: DateTime(2026, 12, 14),
      );
      expect(MediaUrlHelper.videoThumbnailUrl(legacyVideoPost), isNull);
    });
  });

  group('MediaProcessingService', () {
    test('compresses photo with maxWidth=1080, quality=80 and rejects HEIC',
        () async {
      int? capturedWidth;
      int? capturedQuality;
      final service = MediaProcessingService(
        imageCompressor: ({
          required bytes,
          required fileName,
          required mimeType,
          required maxWidth,
          required quality,
        }) async {
          capturedWidth = maxWidth;
          capturedQuality = quality;
          return Uint8List.fromList(<int>[10, 20, 30]);
        },
      );

      final result = await service.compressPhoto(
        bytes: Uint8List.fromList(<int>[1, 2, 3, 4, 5]),
        fileName: 'campus.jpg',
      );
      expect(capturedWidth, 1080);
      expect(capturedQuality, 80);
      expect(result.mimeType, 'image/webp');
      expect(result.bytes.length, 3);

      await expectLater(
        service.compressPhoto(
          bytes: Uint8List.fromList(<int>[1, 2]),
          fileName: 'iphone.heic',
          mimeType: 'image/heic',
        ),
        throwsA(isA<MediaValidationException>()),
      );
    });

    test('preserves GIF bytes without JPEG re-encoding', () async {
      final service = MediaProcessingService(
        imageCompressor: ({
          required bytes,
          required fileName,
          required mimeType,
          required maxWidth,
          required quality,
        }) async {
          fail('Should not invoke lossy imageCompressor on GIF');
        },
      );

      final gifBytes = Uint8List.fromList(<int>[71, 73, 70, 56, 57, 97]);
      final result = await service.compressPhoto(
        bytes: gifBytes,
        fileName: 'meme.gif',
      );
      expect(result.mimeType, 'image/gif');
      expect(result.bytes, gifBytes);
    });

    test('rejects non-mp4 and >60s videos cleanly', () async {
      final longService = MediaProcessingService(
        videoDurationReader: (_) async => 72.0,
        videoCompressor: ({required path, required quality}) async => path,
        videoThumbnailExtractor: (_) async => Uint8List.fromList(<int>[1, 2]),
      );

      await expectLater(
        longService.processVideo(
          filePath: '/tmp/sample.mov',
          fileName: 'sample.mov',
          mimeType: 'video/quicktime',
        ),
        throwsA(
          isA<MediaValidationException>().having(
            (e) => e.message,
            'message',
            MediaUrlHelper.unsupportedVideoMessage,
          ),
        ),
      );

      await expectLater(
        longService.processVideo(
          filePath: '/tmp/long.mp4',
          fileName: 'long.mp4',
          mimeType: 'video/mp4',
        ),
        throwsA(
          isA<MediaValidationException>().having(
            (e) => e.message,
            'message',
            MediaUrlHelper.videoTooLongMessage,
          ),
        ),
      );
    });

    test('processes valid MP4 at 720p and generates thumbnail', () async {
      final tempFile = File(
        '${Directory.systemTemp.path}/oc_test_${DateTime.now().millisecondsSinceEpoch}.mp4',
      );
      await tempFile.writeAsBytes(Uint8List.fromList(<int>[0, 1, 2, 3]));
      addTearDown(() async {
        if (await tempFile.exists()) await tempFile.delete();
      });

      VideoQuality? capturedQuality;
      final service = MediaProcessingService(
        imageCompressor: ({
          required bytes,
          required fileName,
          required mimeType,
          required maxWidth,
          required quality,
        }) async =>
            bytes,
        videoDurationReader: (_) async => 45.0,
        videoCompressor: ({required path, required quality}) async {
          capturedQuality = quality;
          return path;
        },
        videoThumbnailExtractor: (_) async => Uint8List.fromList(<int>[7, 8, 9]),
      );

      final result = await service.processVideo(
        filePath: tempFile.path,
        fileName: 'demo.mp4',
        mimeType: 'video/mp4',
      );
      expect(capturedQuality, VideoQuality.Res1280x720Quality);
      expect(result.videoFileName, 'demo.mp4');
      expect(result.thumbnailBytes, Uint8List.fromList(<int>[7, 8, 9]));
    });
  });

  group('SupabaseService ImageKit & B2 HTTP flow', () {
    test('uploadImageToImageKit invokes imagekit-auth and posts multipart file',
        () async {
      final functions = _FakeFunctionsClient();
      final client = _FakeSupabaseClient(functions);
      final httpClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(
          request.url.toString(),
          MediaUrlHelper.imageKitUploadEndpoint,
        );
        return http.Response(
          jsonEncode(<String, dynamic>{
            'url': 'https://ik.imagekit.io/opencampus/posts/pic_abc.jpg',
            'fileId': 'ik_id_456',
          }),
          200,
        );
      });

      final service = SupabaseService(client: client, httpClient: httpClient);
      final uploaded = await service.uploadImageToImageKit(
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
        fileName: 'pic.jpg',
      );

      expect(functions.imagekitAuthCalls, 1);
      expect(
        uploaded.url,
        'https://ik.imagekit.io/opencampus/posts/pic_abc.jpg',
      );
      expect(uploaded.fileId, 'ik_id_456');
    });

    test('uploadVideoToB2 + getVideoPlayUrl cache per session cleanly', () async {
      final functions = _FakeFunctionsClient();
      final client = _FakeSupabaseClient(functions);
      final httpClient = MockClient((request) async {
        expect(request.method, 'PUT');
        expect(request.headers['Content-Type'], 'video/mp4');
        expect(
          request.url.toString(),
          'https://b2.example.com/upload-slot',
        );
        return http.Response('', 200);
      });

      final service = SupabaseService(client: client, httpClient: httpClient);
      final key = await service.uploadVideoToB2(
        bytes: Uint8List.fromList(<int>[4, 5, 6]),
      );
      expect(functions.b2UploadCalls, 1);
      expect(key, 'videos/user-1/uuid.mp4');

      final first = await service.getVideoPlayUrl(storagePath: key);
      final second = await service.getVideoPlayUrl(storagePath: key);
      expect(first, second);
      expect(functions.b2PlayCalls, 1);

      final refreshed = await service.getVideoPlayUrl(
        storagePath: key,
        forceRefresh: true,
      );
      expect(refreshed, isNot(first));
      expect(functions.b2PlayCalls, 2);
    });

    test('Edge Function 401 maps to AuthException', () async {
      final functions = _FakeFunctionsClient()..return401 = true;
      final service = SupabaseService(
        client: _FakeSupabaseClient(functions),
        httpClient: MockClient((_) async => http.Response('', 200)),
      );

      await expectLater(
        service.uploadImageToImageKit(
          bytes: Uint8List.fromList(<int>[1]),
          fileName: 'a.jpg',
        ),
        throwsA(isA<AuthException>()),
      );
    });
  });

  group('Repositories & Upload Routing', () {
    test(
        'FeedRepository routes photos to ImageKit, videos to B2, PDFs to Supabase Storage',
        () async {
      final service = _RecordingSupabaseService();
      final repo = FeedRepository(
        supabaseService: service,
        mediaProcessingService: _FakeMediaProcessingService(),
      );

      final photoPost = await repo.createPost(
        caption: 'Campus Sunset',
        fileBytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
        fileName: 'sunset.jpg',
        explicitMimeType: 'image/jpeg',
      );
      expect(photoPost.mediaKind, MediaKind.image);
      expect(photoPost.storagePath, 'ik_file_123');
      expect(photoPost.mediaUrl, contains('ik.imagekit.io/opencampus'));

      final progressLog = <String>[];
      final videoPost = await repo.createPost(
        caption: 'Lab demo',
        fileBytes: Uint8List.fromList(<int>[10, 20, 30, 40]),
        fileName: 'demo.mp4',
        explicitMimeType: 'video/mp4',
        onProgress: progressLog.add,
      );
      expect(videoPost.mediaKind, MediaKind.video);
      expect(videoPost.storagePath, 'videos/user-1/clip.mp4');
      expect(videoPost.mediaUrl, contains('ik.imagekit.io/opencampus'));
      expect(progressLog.any((s) => s.contains('Processing video')), isTrue);
      expect(progressLog, contains('Uploading video…'));

      final pdfPost = await repo.createPost(
        caption: 'Syllabus PDF',
        fileBytes: Uint8List.fromList(<int>[37, 80, 68, 70]),
        fileName: 'syllabus.pdf',
        explicitMimeType: 'application/pdf',
      );
      expect(pdfPost.mediaKind, MediaKind.document);
      expect(pdfPost.mediaUrl, contains('/storage/v1/object/public/uploads/'));

      await repo.deletePost(photoPost);
      await repo.deletePost(videoPost);
      expect(service.deletedSupabasePaths, isEmpty);

      await repo.deletePost(pdfPost);
      expect(service.deletedSupabasePaths, hasLength(1));

      final rejectingRepo = FeedRepository(
        supabaseService: service,
        mediaProcessingService: _FakeMediaProcessingService(
          durationSeconds: 75,
          compressedSizeBytes: 2048,
        ),
      );
      await expectLater(
        rejectingRepo.createPost(
          caption: 'Too long',
          fileBytes: Uint8List.fromList(<int>[1, 2, 3]),
          fileName: 'long.mp4',
          explicitMimeType: 'video/mp4',
        ),
        throwsA(isA<MediaValidationException>()),
      );
    });

    test('ProfileRepository uploads avatar and banner via ImageKit', () async {
      final service = _RecordingSupabaseService();
      final repo = ProfileRepository(
        supabaseService: service,
        mediaProcessingService: _FakeMediaProcessingService(),
      );

      final updated = await repo.saveProfile(
        userId: 'user-1',
        displayName: 'Aditya Kumar',
        campusTag: 'ABESIT',
        avatarBytes: Uint8List.fromList(<int>[1, 2, 3]),
        avatarFileName: 'avatar.jpg',
        bannerBytes: Uint8List.fromList(<int>[4, 5, 6]),
        bannerFileName: 'banner.png',
      );

      expect(updated.avatarUrl, contains('ik.imagekit.io/opencampus'));
      expect(updated.bannerUrl, contains('ik.imagekit.io/opencampus'));
      expect(
        service.actions.where((a) => a.startsWith('imagekit:')).length,
        2,
      );
    });

    test('ComposerViewModel defaults are idle', () {
      final service = _RecordingSupabaseService();
      final repo = FeedRepository(supabaseService: service);
      final vm = ComposerViewModel(feedRepository: repo);
      expect(vm.isUploading, isFalse);
      expect(vm.statusMessage, isNull);
    });
  });

  group('UI Rendering & Playback Retry', () {
    testWidgets('PostCard renders B2 video thumbnail + Play icon and passes a11y',
        (WidgetTester tester) async {
      final handle = tester.ensureSemantics();
      try {
        var tapped = false;
        final b2VideoPost = Post(
          id: 'vid-1',
          authorId: 'u1',
          author: const AppProfile(
            id: 'u1',
            displayName: 'Aditya Kumar',
            username: 'a8ityakumar',
          ),
          caption: 'Watch this 720p campus tour!',
          mediaKind: MediaKind.video,
          mediaUrl: 'https://ik.imagekit.io/opencampus/tour_thumb.jpg',
          storagePath: 'videos/u1/tour.mp4',
          fileName: 'tour.mp4',
          fileSizeBytes: 8 * 1024 * 1024,
          createdAt: DateTime(2026, 12, 14),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: PostCard(
                post: b2VideoPost,
                isOwner: true,
                onToggleLike: () {},
                onOpenComments: () {},
                onOpenAttachment: () => tapped = true,
              ),
            ),
          ),
        );

        expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
        expect(find.text('MP4 • 8.0 MB'), findsOneWidget);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        await tester.tap(find.byIcon(Icons.play_arrow_rounded));
        await tester.pump();
        expect(tapped, isTrue);
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
        'VideoPlayerDialog retries once with forceRefresh when B2 play URL returns 403',
        (WidgetTester tester) async {
      final resolveCalls = <bool>[];
      final b2Post = Post(
        id: 'vid-b2',
        authorId: 'u1',
        author: const AppProfile(id: 'u1', displayName: 'Alex'),
        caption: 'Demo',
        mediaKind: MediaKind.video,
        mediaUrl: 'https://ik.imagekit.io/opencampus/thumb.jpg',
        storagePath: 'videos/u1/demo.mp4',
        fileName: 'demo.mp4',
        createdAt: DateTime(2026, 12, 14),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: VideoPlayerDialog(
              post: b2Post,
              resolveB2PlayUrl: ({
                required String storagePath,
                bool forceRefresh = false,
              }) async {
                resolveCalls.add(forceRefresh);
                return forceRefresh
                    ? 'https://b2.example/fresh.mp4'
                    : 'https://b2.example/stale.mp4';
              },
              controllerBuilder: (uri) => _FakeVideoPlayerController(
                shouldThrow403: uri.toString().contains('stale'),
              ),
              videoViewBuilder: (_) => const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(resolveCalls, <bool>[false, true]);
      expect(find.text('0:00 / 0:30'), findsOneWidget);
    });
  });
}
