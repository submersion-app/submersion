import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';
import 'package:submersion/features/media/data/services/local_file_handle_factory.dart';
import 'package:submersion/features/media/data/services/local_file_link_service.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_metadata.dart';
import 'package:submersion/features/media/domain/value_objects/taken_at_source.dart';

import 'local_file_link_service_test.mocks.dart';

MediaItem _saved(MediaItem item) => item.copyWith(
  id: 'media-${item.originalFilename}',
  createdAt: DateTime(2024),
  updatedAt: DateTime(2024),
);

@GenerateMocks([MediaRepository, LocalBookmarkStorage, LocalMediaPlatform])
void main() {
  late MockMediaRepository repo;
  late List<String> created;
  late Directory tmp;

  /// A real file, because the service refuses to link a path that does not
  /// exist. Returns the path.
  String photo(String name) {
    final f = File(p.join(tmp.path, name));
    f.writeAsBytesSync([1, 2, 3]);
    return f.path;
  }

  LocalFileLinkService service({
    MediaSourceMetadata? metadata,
    bool metadataThrows = false,
  }) {
    return LocalFileLinkService(
      mediaRepository: repo,
      handles: LocalFileHandleFactory(
        platform: MockLocalMediaPlatform(),
        bookmarkStorage: MockLocalBookmarkStorage(),
        usesSecurityScopedBookmarks: false,
        keepsPathBesideBookmark: false,
      ),
      readMetadata: (File file) async {
        if (metadataThrows) throw StateError('unreadable');
        return metadata;
      },
      onMediaCreated: created.add,
    );
  }

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('local_file_link_');
    repo = MockMediaRepository();
    created = [];
    when(repo.createMedia(any)).thenAnswer(
      (inv) async => _saved(inv.positionalArguments.first as MediaItem),
    );
  });

  tearDown(() => tmp.delete(recursive: true));

  test(
    'a path with no file behind it throws instead of writing a row',
    () async {
      final linked = <String>{};
      await expectLater(
        service().linkFileForDive(
          path: p.join(tmp.path, 'gone.jpg'),
          diveId: 'dive-1',
          linkedPaths: linked,
        ),
        throwsA(isA<FileSystemException>()),
      );
      verifyNever(repo.createMedia(any));
      expect(linked, isEmpty);
    },
  );

  test('links the file in place as a localFile row, copying nothing', () async {
    final linked = <String>{};
    final item = await service().linkFileForDive(
      path: photo('shark.jpg'),
      diveId: 'dive-1',
      linkedPaths: linked,
      caption: 'Shark!',
      fallbackTakenAt: DateTime.utc(2025, 1, 15, 10),
    );

    expect(item, isNotNull);
    final saved =
        verify(repo.createMedia(captureAny)).captured.single as MediaItem;
    expect(saved.sourceType, MediaSourceType.localFile);
    expect(saved.localPath, p.join(tmp.path, 'shark.jpg'));
    // No app-owned copy: filePath is the copy slot and stays empty.
    expect(saved.filePath, isNull);
    expect(saved.diveId, 'dive-1');
    expect(saved.originalFilename, 'shark.jpg');
    expect(saved.caption, 'Shark!');
    expect(saved.mediaType, MediaType.photo);
    expect(saved.takenAt, DateTime.utc(2025, 1, 15, 10));
    expect(linked, contains(p.join(tmp.path, 'shark.jpg')));
    expect(created, ['media-shark.jpg']);
  });

  test('an already-linked path is skipped and nothing is written', () async {
    final path = photo('shark.jpg');
    final linked = <String>{path};
    final item = await service().linkFileForDive(
      path: path,
      diveId: 'dive-1',
      linkedPaths: linked,
    );

    expect(item, isNull);
    verifyNever(repo.createMedia(any));
    expect(created, isEmpty);
  });

  test('a source-asserted time beats EXIF, which beats the fallback', () async {
    final exif = MediaSourceMetadata(
      mimeType: 'image/jpeg',
      takenAt: DateTime.utc(2025, 1, 15, 10, 30),
      takenAtSource: TakenAtSource.nativeExif,
      latitude: 1.5,
      longitude: 2.5,
      width: 4000,
      height: 3000,
    );

    await service(metadata: exif).linkFileForDive(
      path: photo('a.jpg'),
      diveId: 'dive-1',
      linkedPaths: {},
      takenAt: DateTime.utc(2025, 1, 15, 10, 3, 20),
      fallbackTakenAt: DateTime.utc(2025, 1, 15, 10),
    );
    await service(metadata: exif).linkFileForDive(
      path: photo('b.jpg'),
      diveId: 'dive-1',
      linkedPaths: {},
      fallbackTakenAt: DateTime.utc(2025, 1, 15, 10),
    );

    final saved = verify(
      repo.createMedia(captureAny),
    ).captured.cast<MediaItem>();
    expect(saved[0].takenAt, DateTime.utc(2025, 1, 15, 10, 3, 20));
    expect(saved[1].takenAt, DateTime.utc(2025, 1, 15, 10, 30));
    // EXIF fills in what the caller did not assert.
    expect(saved[1].latitude, 1.5);
    expect(saved[1].longitude, 2.5);
    expect(saved[1].width, 4000);
    expect(saved[1].height, 3000);
  });

  test('a filesystem-derived time loses to the dive start', () async {
    // ExifExtractor never returns a null takenAt: with no capture record
    // it hands back the file's mtime, which for a photo just copied out of
    // an archive is the moment of the copy.
    await service(
      metadata: MediaSourceMetadata(
        mimeType: 'image/jpeg',
        takenAt: DateTime.utc(2026, 9, 3, 4),
        takenAtSource: TakenAtSource.fileModifiedTime,
      ),
    ).linkFileForDive(
      path: photo('a.jpg'),
      diveId: 'dive-1',
      linkedPaths: {},
      fallbackTakenAt: DateTime.utc(2025, 1, 15, 10),
    );

    final saved =
        verify(repo.createMedia(captureAny)).captured.single as MediaItem;
    expect(saved.takenAt, DateTime.utc(2025, 1, 15, 10));
  });

  test('container metadata is trusted like EXIF', () async {
    await service(
      metadata: MediaSourceMetadata(
        mimeType: 'video/mp4',
        takenAt: DateTime.utc(2025, 1, 15, 10, 30),
        takenAtSource: TakenAtSource.containerMetadata,
      ),
    ).linkFileForDive(
      path: photo('a.mp4'),
      diveId: 'dive-1',
      linkedPaths: {},
      fallbackTakenAt: DateTime.utc(2025, 1, 15, 10),
    );

    final saved =
        verify(repo.createMedia(captureAny)).captured.single as MediaItem;
    expect(saved.takenAt, DateTime.utc(2025, 1, 15, 10, 30));
  });

  test(
    'a filesystem time still beats nothing when no dive start is given',
    () async {
      await service(
        metadata: MediaSourceMetadata(
          mimeType: 'image/jpeg',
          takenAt: DateTime.utc(2026, 9, 3, 4),
          takenAtSource: TakenAtSource.fileModifiedTime,
        ),
      ).linkFileForDive(
        path: photo('a.jpg'),
        diveId: 'dive-1',
        linkedPaths: {},
      );

      final saved =
          verify(repo.createMedia(captureAny)).captured.single as MediaItem;
      expect(saved.takenAt, DateTime.utc(2026, 9, 3, 4));
    },
  );

  test('a video mime type makes a video row', () async {
    await service(
      metadata: const MediaSourceMetadata(mimeType: 'video/mp4'),
    ).linkFileForDive(
      path: photo('clip.mp4'),
      diveId: 'dive-1',
      linkedPaths: {},
    );
    final saved =
        verify(repo.createMedia(captureAny)).captured.single as MediaItem;
    expect(saved.mediaType, MediaType.video);
  });

  test('an unreadable video is still typed as a video', () async {
    // Metadata extraction is where the mime type comes from; when it
    // fails there is nothing left but the extension, and calling a video
    // a photo gives it a row that never plays and never gets a thumbnail.
    await service(metadataThrows: true).linkFileForDive(
      path: photo('clip.MOV'),
      diveId: 'dive-1',
      linkedPaths: {},
    );

    final saved =
        verify(repo.createMedia(captureAny)).captured.single as MediaItem;
    expect(saved.mediaType, MediaType.video);
  });

  test('an unreadable photo stays a photo', () async {
    await service(
      metadataThrows: true,
    ).linkFileForDive(path: photo('a.jpg'), diveId: 'dive-1', linkedPaths: {});

    final saved =
        verify(repo.createMedia(captureAny)).captured.single as MediaItem;
    expect(saved.mediaType, MediaType.photo);
  });

  test('unreadable metadata does not block the link', () async {
    final item = await service(metadataThrows: true).linkFileForDive(
      path: photo('a.jpg'),
      diveId: 'dive-1',
      linkedPaths: {},
      fallbackTakenAt: DateTime.utc(2025),
    );
    expect(item, isNotNull);
    final saved =
        verify(repo.createMedia(captureAny)).captured.single as MediaItem;
    expect(saved.takenAt, DateTime.utc(2025));
  });

  test(
    'a repository failure propagates and leaves the path unlinked',
    () async {
      when(repo.createMedia(any)).thenThrow(StateError('db closed'));
      final linked = <String>{};
      await expectLater(
        service().linkFileForDive(
          path: photo('a.jpg'),
          diveId: 'dive-1',
          linkedPaths: linked,
        ),
        throwsStateError,
      );
      expect(linked, isEmpty);
      expect(created, isEmpty);
    },
  );

  test('linkedPathsForDive reads the repository', () async {
    when(
      repo.getLinkedLocalPathsForDive('dive-1'),
    ).thenAnswer((_) async => {'/photos/x.jpg'});
    expect(await service().linkedPathsForDive('dive-1'), {'/photos/x.jpg'});
  });

  group('linkFileForOwner (#5944)', () {
    test('links a photo in place to a site', () async {
      final path = photo('site.jpg');
      final linked = <String>{};
      final item = await service().linkFileForOwner(
        path: path,
        siteId: 'site-1',
        linkedPaths: linked,
        caption: 'entry point',
      );
      expect(item, isNotNull);
      final saved =
          verify(repo.createMedia(captureAny)).captured.single as MediaItem;
      expect(saved.siteId, 'site-1');
      expect(saved.equipmentId, isNull);
      expect(saved.diveId, isNull);
      expect(saved.mediaType, MediaType.photo);
      expect(saved.sourceType, MediaSourceType.localFile);
      expect(saved.caption, 'entry point');
      expect(linked, {path});
      expect(created, hasLength(1));
    });

    test('links a PDF to gear as a document', () async {
      await service().linkFileForOwner(
        path: photo('manual.pdf'),
        equipmentId: 'gear-1',
        linkedPaths: <String>{},
      );
      final saved =
          verify(repo.createMedia(captureAny)).captured.single as MediaItem;
      expect(saved.equipmentId, 'gear-1');
      expect(saved.mediaType, MediaType.document);
    });

    Future<MediaType> ownerTypeOf(
      String name, {
      MediaSourceMetadata? metadata,
    }) async {
      await service(metadata: metadata).linkFileForOwner(
        path: photo(name),
        siteId: 'site-1',
        linkedPaths: <String>{},
      );
      final saved =
          verify(repo.createMedia(captureAny)).captured.single as MediaItem;
      return saved.mediaType;
    }

    test('links a GPX track, a document the app attaches, as a '
        'document', () async {
      expect(await ownerTypeOf('route.gpx'), MediaType.document);
    });

    test('links a file that is neither an image nor a video as a '
        'document', () async {
      // A receipt kept as a spreadsheet would otherwise be a photo that
      // never renders.
      expect(await ownerTypeOf('receipt.xlsx'), MediaType.document);
      expect(await ownerTypeOf('notes.rtf'), MediaType.document);
    });

    test('links what the metadata calls an image as a photo', () async {
      expect(
        await ownerTypeOf(
          'scan',
          metadata: const MediaSourceMetadata(mimeType: 'image/jpeg'),
        ),
        MediaType.photo,
      );
    });

    test('links a known photo or video extension by it', () async {
      expect(await ownerTypeOf('reef.heic'), MediaType.photo);
      expect(await ownerTypeOf('wreck.mov'), MediaType.video);
    });

    test('skips a path already linked to the owner', () async {
      final path = photo('site.jpg');
      final item = await service().linkFileForOwner(
        path: path,
        siteId: 'site-1',
        linkedPaths: {path},
      );
      expect(item, isNull);
      verifyNever(repo.createMedia(any));
    });

    test('refuses no owner and two owners', () async {
      final path = photo('site.jpg');
      await expectLater(
        service().linkFileForOwner(path: path, linkedPaths: <String>{}),
        throwsArgumentError,
      );
      await expectLater(
        service().linkFileForOwner(
          path: path,
          siteId: 's',
          equipmentId: 'e',
          linkedPaths: <String>{},
        ),
        throwsArgumentError,
      );
    });

    test('throws for a file that is gone', () async {
      await expectLater(
        service().linkFileForOwner(
          path: p.join(tmp.path, 'missing.jpg'),
          siteId: 'site-1',
          linkedPaths: <String>{},
        ),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('the dedupe sets read the repository', () async {
      when(
        repo.getLinkedLocalPathsForSite('site-1'),
      ).thenAnswer((_) async => {'/a.jpg'});
      when(
        repo.getLinkedLocalPathsForEquipment('gear-1'),
      ).thenAnswer((_) async => {'/b.pdf'});
      expect(await service().linkedPathsForSite('site-1'), {'/a.jpg'});
      expect(await service().linkedPathsForEquipment('gear-1'), {'/b.pdf'});
    });
  });

  // A species cover from a folder (issue #5694).
  group('linkFileUnplaced', () {
    test('links the file with no owner, kept in the library', () async {
      final item = await service(
        metadata: MediaSourceMetadata(
          takenAt: DateTime.utc(2019, 3, 2),
          takenAtSource: TakenAtSource.nativeExif,
          width: 4000,
          height: 3000,
          mimeType: 'image/jpeg',
        ),
      ).linkFileUnplaced(photo('octopus vulgaris.jpg'));

      final saved =
          verify(repo.createMedia(captureAny)).captured.single as MediaItem;
      expect(item.id, 'media-octopus vulgaris.jpg');
      expect(saved.sourceType, MediaSourceType.localFile);
      expect(saved.mediaType, MediaType.photo);
      expect(saved.retainInLibrary, isTrue);
      expect(saved.diveId, isNull);
      expect(saved.siteId, isNull);
      expect(saved.equipmentId, isNull);
      expect(saved.localPath, p.join(tmp.path, 'octopus vulgaris.jpg'));
      expect(saved.filePath, isNull);
      expect(saved.takenAt, DateTime.utc(2019, 3, 2));
      expect(saved.width, 4000);
    });

    test('keeps the bookmark that reopens the file on macOS', () async {
      final platform = MockLocalMediaPlatform();
      final storage = MockLocalBookmarkStorage();
      when(
        platform.createBookmark(any),
      ).thenAnswer((_) async => Uint8List.fromList([7]));
      when(storage.write(any, any)).thenAnswer((_) async {});
      final path = photo('manta.jpg');

      await LocalFileLinkService(
        mediaRepository: repo,
        handles: LocalFileHandleFactory(
          platform: platform,
          bookmarkStorage: storage,
          usesSecurityScopedBookmarks: true,
          keepsPathBesideBookmark: true,
        ),
        readMetadata: (_) async => null,
      ).linkFileUnplaced(path);

      final saved =
          verify(repo.createMedia(captureAny)).captured.single as MediaItem;
      expect(saved.localPath, path);
      expect(saved.bookmarkRef, isNotNull);
      verify(storage.write(saved.bookmarkRef, any)).called(1);
    });

    test('queues no upload: it is no cover yet', () async {
      await service().linkFileUnplaced(photo('manta.jpg'));
      expect(created, isEmpty);
    });

    test('an unreadable capture record still links', () async {
      final item = await service(
        metadataThrows: true,
      ).linkFileUnplaced(photo('manta.jpg'));
      expect(item.originalFilename, 'manta.jpg');
    });

    test('throws for a file that is gone', () async {
      await expectLater(
        service().linkFileUnplaced(p.join(tmp.path, 'gone.jpg')),
        throwsA(isA<FileSystemException>()),
      );
      verifyNever(repo.createMedia(any));
    });

    test('demo mode refuses', () async {
      DemoModeGate.instance.markActive(true);
      addTearDown(() => DemoModeGate.instance.markActive(false));
      await expectLater(
        service().linkFileUnplaced(photo('manta.jpg')),
        throwsA(isA<DemoModeSealedException>()),
      );
      verifyNever(repo.createMedia(any));
    });
  });
}
