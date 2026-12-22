import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/data/thumbnail_generator.dart';

import 'support/fake_local_file_resolver.dart';

const _onePixelPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpe'
    'qz8AAAAASUVORK5CYII=';

void main() {
  late LocalCacheDatabase db;
  late Directory root;
  late MediaCacheStore cache;
  late FakeLocalFileResolver resolver;
  late ThumbnailGenerator generator;

  setUp(() async {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    root = await Directory.systemTemp.createTemp('thumb_gen_test');
    cache = MediaCacheStore(database: db, root: root);
    resolver = FakeLocalFileResolver();
    generator = ThumbnailGenerator(
      registry: MediaSourceResolverRegistry({
        MediaSourceType.localFile: resolver,
        MediaSourceType.platformGallery: resolver,
      }),
      cache: cache,
    );
  });

  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  MediaItem item({
    MediaSourceType sourceType = MediaSourceType.localFile,
    String originalFilename = 'reef.png',
  }) => MediaItem(
    id: 'm1',
    mediaType: MediaType.photo,
    sourceType: sourceType,
    originalFilename: originalFilename,
    takenAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  // Issue #5587: a thumbnail made off a slow share can outlast a tile's
  // budget. The upload is not a tile, so it asks again rather than going up
  // without a thumbnail.
  group('a resolver that is still fetching', () {
    test('is asked again until the thumbnail arrives', () async {
      final large = img.Image(width: 700, height: 500);
      img.fill(large, color: img.ColorRgb8(30, 90, 150));
      final src = File('${root.path}/slow.png');
      await src.writeAsBytes(img.encodePng(large), flush: true);
      final slow = _SlowResolver(stillFetching: 2, then: FileData(file: src));
      generator = ThumbnailGenerator(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: slow,
        }),
        cache: cache,
      );

      final file = await generator.generateFor(
        item(originalFilename: 'slow.png'),
      );

      expect(slow.asked, 3);
      expect(file, isNotNull);
    });

    test('is given up on after a bounded number of tries', () async {
      final slow = _SlowResolver(
        stillFetching: 1000,
        then: const UnavailableData(kind: UnavailableKind.notFound),
      );
      generator = ThumbnailGenerator(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: slow,
        }),
        cache: cache,
        stillFetchingAttempts: 3,
      );

      expect(await generator.generateFor(item()), isNull);
      expect(slow.asked, 3);
    });
  });

  test(
    'an extension-less filename falls back to the generic decoder',
    () async {
      final large = img.Image(width: 700, height: 500);
      img.fill(large, color: img.ColorRgb8(30, 90, 150));
      final src = File('${root.path}/noext');
      await src.writeAsBytes(img.encodePng(large), flush: true);
      resolver.data = FileData(file: src);

      final file = await generator.generateFor(item(originalFilename: 'noext'));
      expect(file, isNotNull);
      final decoded = img.decodeImage(await file!.readAsBytes())!;
      expect(decoded.width, 512);
    },
  );

  test('gallery BytesData passes through untouched (photo_manager thumbnails '
      'are already compressed)', () async {
    final bytes = base64Decode(_onePixelPngBase64);
    resolver.data = BytesData(bytes: bytes);
    final file = await generator.generateFor(
      item(sourceType: MediaSourceType.platformGallery),
    );
    expect(file, isNotNull);
    expect(await file!.readAsBytes(), bytes);
  });

  test('non-gallery BytesData is resized and re-encoded (bookmark reads '
      'return full originals with EXIF)', () async {
    final large = img.Image(width: 800, height: 600);
    img.fill(large, color: img.ColorRgb8(200, 60, 10));
    final original = img.encodePng(large);
    resolver.data = BytesData(bytes: original);

    final file = await generator.generateFor(item());
    expect(file, isNotNull);
    final produced = await file!.readAsBytes();
    expect(produced, isNot(equals(original)));
    expect(produced.take(2).toList(), [0xFF, 0xD8], reason: 'JPEG re-encode');
    final decoded = img.decodeImage(produced)!;
    expect(decoded.width, 512);
  });

  test('FileData full-size photos are resized to <=512 and re-encoded as '
      'JPEG', () async {
    final large = img.Image(width: 800, height: 600);
    img.fill(large, color: img.ColorRgb8(10, 60, 200));
    final src = File('${root.path}/large.png');
    await src.writeAsBytes(img.encodePng(large), flush: true);
    resolver.data = FileData(file: src);

    final file = await generator.generateFor(item());
    expect(file, isNotNull);
    final decoded = img.decodeImage(await file!.readAsBytes());
    expect(decoded, isNotNull);
    expect(decoded!.width, 512);
    expect(decoded.height, lessThanOrEqualTo(512));
    final head = await file.openRead(0, 2).first;
    expect(head, [0xFF, 0xD8]);
  });

  test('small images are not upscaled', () async {
    final small = img.Image(width: 64, height: 48);
    img.fill(small, color: img.ColorRgb8(0, 0, 0));
    final src = File('${root.path}/small.png');
    await src.writeAsBytes(img.encodePng(small), flush: true);
    resolver.data = FileData(file: src);

    final file = await generator.generateFor(item());
    final decoded = img.decodeImage(await file!.readAsBytes())!;
    expect(decoded.width, 64);
  });

  // The local-file resolver answers a video's thumbnail request with a
  // poster frame the OS produced -- a JPEG carried under a row whose
  // originalFilename ends in .mp4. This is the seam that decides whether a
  // synced device has anything to render for a video at all, so it is
  // asserted rather than assumed: `decodeNamedImage` finds no decoder for
  // .mp4 and falls back to sniffing the bytes, which is what saves it.
  test('a video poster is resized and uploaded despite its .mp4 '
      'filename', () async {
    final poster = img.Image(width: 1920, height: 1080);
    img.fill(poster, color: img.ColorRgb8(12, 80, 140));
    resolver.data = BytesData(bytes: img.encodeJpg(poster, quality: 80));

    final file = await generator.generateFor(
      MediaItem(
        id: 'v1',
        mediaType: MediaType.video,
        sourceType: MediaSourceType.localFile,
        originalFilename: 'DIVE_001.mp4',
        takenAt: DateTime(2026),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );

    expect(file, isNotNull);
    final decoded = img.decodeImage(await file!.readAsBytes());
    expect(decoded, isNotNull);
    expect(decoded!.width, 512);
  });

  // Issue #5587: a video with no poster resolves to the video itself, which
  // is never an image. Trying to decode it read the whole video off its
  // share for nothing.
  test(
    'a video with no poster yields null without reading the video',
    () async {
      // Image bytes under a video's name: decoding would succeed, so only a
      // generator that never opens the file answers null.
      final frame = img.Image(width: 700, height: 500);
      final src = File('${root.path}/DIVE_001.mp4');
      await src.writeAsBytes(img.encodePng(frame), flush: true);
      resolver.data = FileData(file: src);

      final file = await generator.generateFor(
        MediaItem(
          id: 'v1',
          mediaType: MediaType.video,
          sourceType: MediaSourceType.localFile,
          originalFilename: 'DIVE_001.mp4',
          takenAt: DateTime(2026),
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );

      expect(file, isNull);
    },
  );

  test('unavailable source and undecodable bytes yield null', () async {
    resolver.data = const UnavailableData(kind: UnavailableKind.notFound);
    expect(await generator.generateFor(item()), isNull);

    final junk = File('${root.path}/junk.png')..writeAsBytesSync([1, 2, 3, 4]);
    resolver.data = FileData(file: junk);
    expect(await generator.generateFor(item()), isNull);
  });

  group('documents', () {
    MediaItem doc(String filename) => MediaItem(
      id: 'doc1',
      mediaType: MediaType.document,
      sourceType: MediaSourceType.localFile,
      originalFilename: filename,
      takenAt: DateTime(2026),
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    test('a PDF stages the injected renderer output as its thumb', () async {
      // Hermetic: the real renderer needs a pdfium binary the test harness
      // cannot load (see pdf_page_renderer_test), so the seam is injected.
      final thumb = img.Image(width: 512, height: 300);
      img.fill(thumb, color: img.ColorRgb8(90, 90, 90));
      final jpeg = img.encodeJpg(thumb, quality: 80);
      generator = ThumbnailGenerator(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: resolver,
        }),
        cache: cache,
        pdfRenderer: ({file, bytes, maxDimension = 512, quality = 80}) async =>
            jpeg,
      );
      final src = File('${root.path}/map.pdf');
      await src.writeAsBytes([0x25, 0x50, 0x44, 0x46], flush: true);
      resolver.data = FileData(file: src);

      final staged = await generator.generateFor(doc('map.pdf'));
      expect(staged, isNotNull);
      expect(await staged!.readAsBytes(), jpeg);
    });

    test('a PDF whose render fails yields null', () async {
      generator = ThumbnailGenerator(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: resolver,
        }),
        cache: cache,
        pdfRenderer: ({file, bytes, maxDimension = 512, quality = 80}) async =>
            null,
      );
      final src = File('${root.path}/bad.pdf');
      await src.writeAsBytes([1, 2, 3], flush: true);
      resolver.data = FileData(file: src);

      expect(await generator.generateFor(doc('bad.pdf')), isNull);
    });

    test('a PDF resolved as bytes is rendered the same way', () async {
      // Bookmark-backed reads (iOS/macOS) hand back bytes rather than a
      // file, so both arms of the PDF switch have to reach the renderer.
      final thumb = img.Image(width: 400, height: 260);
      img.fill(thumb, color: img.ColorRgb8(20, 110, 90));
      final jpeg = img.encodeJpg(thumb, quality: 80);
      Uint8List? sawBytes;
      generator = ThumbnailGenerator(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: resolver,
        }),
        cache: cache,
        pdfRenderer: ({file, bytes, maxDimension = 512, quality = 80}) async {
          sawBytes = bytes;
          return jpeg;
        },
      );
      resolver.data = BytesData(bytes: Uint8List.fromList([0x25, 0x50]));

      final staged = await generator.generateFor(doc('map.pdf'));

      expect(staged, isNotNull);
      expect(await staged!.readAsBytes(), jpeg);
      expect(sawBytes, isNotNull, reason: 'bytes arm must reach the renderer');
    });

    test('a PDF whose source is unavailable has no thumbnail', () async {
      generator = ThumbnailGenerator(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: resolver,
        }),
        cache: cache,
        pdfRenderer: ({file, bytes, maxDimension = 512, quality = 80}) async =>
            fail('the renderer must not run without bytes'),
      );
      resolver.data = const UnavailableData(kind: UnavailableKind.notFound);

      expect(await generator.generateFor(doc('map.pdf')), isNull);
    });

    test('non-PDF documents have no thumbnail', () async {
      final src = File('${root.path}/notes.txt');
      await src.writeAsBytes('hello'.codeUnits, flush: true);
      resolver.data = FileData(file: src);

      expect(await generator.generateFor(doc('notes.txt')), isNull);
    });
  });
}

/// Answers [UnavailableKind.stillFetching] for its first [stillFetching]
/// thumbnail requests, then [then].
class _SlowResolver extends FakeLocalFileResolver {
  _SlowResolver({required int stillFetching, required MediaSourceData then})
    : _left = stillFetching,
      _then = then;

  int _left;
  final MediaSourceData _then;
  int asked = 0;

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) async {
    asked++;
    if (_left > 0) {
      _left--;
      return const UnavailableData(kind: UnavailableKind.stillFetching);
    }
    return _then;
  }
}
