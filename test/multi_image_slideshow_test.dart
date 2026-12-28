import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_campus/data/models/post_api_model.dart';
import 'package:open_campus/data/repositories/feed_repository.dart';
import 'package:open_campus/data/services/media_processing_service.dart';
import 'package:open_campus/data/services/supabase_service.dart';
import 'package:open_campus/domain/models/media_kind.dart';
import 'package:open_campus/ui/core/theme/app_theme.dart';
import 'package:open_campus/ui/core/widgets/image_carousel_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeUser extends Fake implements User {
  @override
  String get id => 'u1';
}

class _FakeMediaProcessor extends MediaProcessingService {
  const _FakeMediaProcessor();

  @override
  Future<ProcessedImageResult> compressPhoto({
    required Uint8List bytes,
    required String fileName,
    String? mimeType,
    int maxWidth = 1080,
    int quality = 80,
  }) async {
    return ProcessedImageResult(
      bytes: bytes,
      fileName: fileName,
      mimeType: mimeType ?? 'image/jpeg',
    );
  }
}

class _FakeCarouselSupabaseService extends Fake implements SupabaseService {
  final List<String> uploadedNames = <String>[];
  Map<String, dynamic>? insertedPayload;

  @override
  User? get currentUser => _FakeUser();

  @override
  Future<void> invalidateFeedCache() async {}

  @override
  Future<({String fileId, String url})> uploadImageToImageKit({
    required Uint8List bytes,
    required String fileName,
  }) async {
    uploadedNames.add(fileName);
    return (
      url: 'https://ik.imagekit.io/opencampus/$fileName',
      fileId: 'ik_${uploadedNames.length}',
    );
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
    insertedPayload = <String, dynamic>{
      'id': 'post-carousel',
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
    return insertedPayload!;
  }
}

void main() {
  test('PostApiModel parses media_urls array and oc_carousel fallback cleanly',
      () {
    final withArray = PostApiModel.fromJson(<String, dynamic>{
      'id': 'p1',
      'author_id': 'u1',
      'caption': 'Gallery',
      'media_kind': 'image',
      'media_url': 'https://ik.imagekit.io/opencampus/1.jpg',
      'media_urls': <String>[
        'https://ik.imagekit.io/opencampus/1.jpg',
        'https://ik.imagekit.io/opencampus/2.jpg',
        'https://ik.imagekit.io/opencampus/3.jpg',
      ],
      'created_at': '2026-12-14T12:00:00Z',
    }).toDomain();

    expect(withArray.imageUrls, <String>[
      'https://ik.imagekit.io/opencampus/1.jpg',
      'https://ik.imagekit.io/opencampus/2.jpg',
      'https://ik.imagekit.io/opencampus/3.jpg',
    ]);
    expect(withArray.hasAttachment, isTrue);

    final fallbackDecoded = PostApiModel.fromJson(<String, dynamic>{
      'id': 'p2',
      'author_id': 'u1',
      'caption': 'Fallback gallery',
      'media_kind': 'image',
      'media_url': 'https://ik.imagekit.io/opencampus/a.jpg',
      'storage_path':
          'oc_carousel:${jsonEncode(<String>['https://ik.imagekit.io/opencampus/a.jpg', 'https://ik.imagekit.io/opencampus/b.jpg'])}',
      'created_at': '2026-12-14T12:00:00Z',
    }).toDomain();

    expect(fallbackDecoded.imageUrls, <String>[
      'https://ik.imagekit.io/opencampus/a.jpg',
      'https://ik.imagekit.io/opencampus/b.jpg',
    ]);
  });

  test('FeedRepository.createPost uploads multiple images in order for carousel',
      () async {
    final service = _FakeCarouselSupabaseService();
    final repo = FeedRepository(
      supabaseService: service,
      mediaProcessingService: const _FakeMediaProcessor(),
    );
    final progress = <String>[];

    final post = await repo.createPost(
      caption: 'Campus fest dump',
      imageFiles: <CarouselImageInput>[
        CarouselImageInput(
          bytes: Uint8List.fromList(<int>[1, 2, 3]),
          fileName: 'slide1.jpg',
          mimeType: 'image/jpeg',
        ),
        CarouselImageInput(
          bytes: Uint8List.fromList(<int>[4, 5, 6, 7]),
          fileName: 'slide2.jpg',
          mimeType: 'image/jpeg',
        ),
      ],
      onProgress: progress.add,
    );

    expect(service.uploadedNames, <String>['slide1.jpg', 'slide2.jpg']);
    expect(post.mediaKind, MediaKind.image);
    expect(post.imageUrls, <String>[
      'https://ik.imagekit.io/opencampus/slide1.jpg',
      'https://ik.imagekit.io/opencampus/slide2.jpg',
    ]);
    expect(post.mediaUrl, 'https://ik.imagekit.io/opencampus/slide1.jpg');
    expect(post.fileSizeBytes, 7);
    expect(progress, contains('Uploading photo 1/2…'));
    expect(progress, contains('Uploading photo 2/2…'));
  });

  testWidgets(
      'ImageSlideshowView swipes across slides and updates 1/3 -> 2/3 counter badge',
      (WidgetTester tester) async {
    final colors = <Color>[Colors.indigo, Colors.teal, Colors.amber];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Center(
            child: ImageSlideshowView(
              height: 240,
              itemCount: colors.length,
              itemBuilder: (context, index) => Container(
                key: ValueKey<int>(index),
                color: colors[index],
                alignment: Alignment.center,
                child: Text('Slide ${index + 1}'),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('1/3'), findsOneWidget);
    expect(find.text('Slide 1'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-400, 0));
    await tester.pumpAndSettle();

    expect(find.text('2/3'), findsOneWidget);
    expect(find.text('Slide 2'), findsOneWidget);
  });
}
