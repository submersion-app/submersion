import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/network_url_resolver.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/species_id/data/services/network_identification_image.dart';

MediaItem _item({
  String? url = 'https://nas.example/photo.jpg',
  MediaSourceType source = MediaSourceType.manifestEntry,
}) => MediaItem(
  id: 'm1',
  mediaType: MediaType.photo,
  sourceType: source,
  url: url,
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

/// Photos from a URL, a manifest or a Synology share are fetched for
/// species ID, which reads no network source otherwise (issue #5147).
void main() {
  late List<Uri> asked;
  late NetworkBytesResult answer;
  Completer<void>? hold;

  Future<NetworkBytesResult> fetch(Uri uri) async {
    asked.add(uri);
    await hold?.future;
    return answer;
  }

  setUp(() {
    asked = [];
    hold = null;
    answer = NetworkBytesOk(
      bytes: Uint8List.fromList([1, 2, 3]),
      contentType: 'image/jpeg',
      finalUrl: 'https://nas.example/photo.jpg',
    );
  });

  test('fetches the URL the photo shows from', () async {
    final bytes = await fetchIdentificationBytes(_item(), fetch: fetch);

    expect(bytes, [1, 2, 3]);
    expect(asked, [Uri.parse('https://nas.example/photo.jpg')]);
  });

  test('a URL import is fetched as a manifest entry is', () async {
    final bytes = await fetchIdentificationBytes(
      _item(source: MediaSourceType.networkUrl),
      fetch: fetch,
    );

    expect(bytes, isNotNull);
  });

  test('other sources are not fetched: they have their own way', () async {
    final bytes = await fetchIdentificationBytes(
      _item(source: MediaSourceType.localFile),
      fetch: fetch,
    );

    expect(bytes, isNull);
    expect(asked, isEmpty);
  });

  test('no URL, or one that is not http, fetches nothing', () async {
    expect(
      await fetchIdentificationBytes(_item(url: null), fetch: fetch),
      isNull,
    );
    expect(
      await fetchIdentificationBytes(_item(url: 'file:///a.jpg'), fetch: fetch),
      isNull,
    );
    expect(asked, isEmpty);
  });

  test('a refused or failed fetch gives nothing to read', () async {
    answer = const NetworkBytesUnauthenticated();
    expect(await fetchIdentificationBytes(_item(), fetch: fetch), isNull);

    answer = const NetworkBytesError('HTTP 503', statusCode: 503);
    expect(await fetchIdentificationBytes(_item(), fetch: fetch), isNull);
  });

  test('a fetch that throws gives nothing to read, never an error', () async {
    final bytes = await fetchIdentificationBytes(
      _item(),
      fetch: (_) async => throw StateError('socket'),
    );

    expect(bytes, isNull);
  });

  test('a server that never answers is given up on', () async {
    hold = Completer<void>();

    final bytes = await fetchIdentificationBytes(
      _item(),
      fetch: fetch,
      timeout: const Duration(milliseconds: 10),
    );

    expect(bytes, isNull);
    hold!.complete();
  });

  test('more than the limit is not read', () async {
    answer = NetworkBytesOk(
      bytes: Uint8List(11),
      contentType: 'image/jpeg',
      finalUrl: 'https://nas.example/photo.jpg',
    );

    final bytes = await fetchIdentificationBytes(
      _item(),
      fetch: fetch,
      maxBytes: 10,
    );

    expect(bytes, isNull);
  });

  test('an answer that is not an image is not read', () async {
    answer = NetworkBytesOk(
      bytes: Uint8List.fromList([1]),
      contentType: 'application/json; charset="UTF-8"',
      finalUrl: 'https://nas.example/photo.jpg',
    );

    expect(await fetchIdentificationBytes(_item(), fetch: fetch), isNull);
  });

  test(
    'an octet-stream answer is read only when it begins as an image',
    () async {
      NetworkBytesOk octets(List<int> bytes) => NetworkBytesOk(
        bytes: Uint8List.fromList(bytes),
        contentType: 'application/octet-stream',
        finalUrl: 'https://nas.example/photo.jpg',
      );

      answer = octets([0xFF, 0xD8, 0xFF, 0xE0, 0]);
      expect(await fetchIdentificationBytes(_item(), fetch: fetch), isNotNull);

      // An iPhone photo: an ISO media file whose brand box says heic.
      answer = octets([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65]);
      expect(await fetchIdentificationBytes(_item(), fetch: fetch), isNotNull);

      answer = octets('{"error": 1}'.codeUnits);
      expect(await fetchIdentificationBytes(_item(), fetch: fetch), isNull);
    },
  );

  NetworkBytesOk typed(String contentType, List<int> bytes) => NetworkBytesOk(
    bytes: Uint8List.fromList(bytes),
    contentType: contentType,
    finalUrl: 'https://nas.example/photo.jpg',
  );

  test(
    'a Synology share download (force-download) is read (issue #5302)',
    () async {
      answer = typed('application/force-download', [0xFF, 0xD8, 0xFF, 0xE1, 0]);

      expect(await fetchIdentificationBytes(_item(), fetch: fetch), isNotNull);
    },
  );

  test(
    'any other binary type is read only when it begins as an image',
    () async {
      for (final type in const [
        'application/x-download',
        'binary/octet-stream',
        'application/download',
      ]) {
        answer = typed(type, [0x89, 0x50, 0x4E, 0x47, 0]);
        expect(
          await fetchIdentificationBytes(_item(), fetch: fetch),
          isNotNull,
          reason: type,
        );

        answer = typed(type, [1, 2, 3, 4]);
        expect(
          await fetchIdentificationBytes(_item(), fetch: fetch),
          isNull,
          reason: type,
        );
      }
    },
  );

  test(
    'a text answer is never read, even one that begins like an image',
    () async {
      // "BM" is how a bitmap begins; a text body may begin the same way.
      for (final type in const [
        'text/plain',
        'text/html; charset=utf-8',
        'application/json',
        'application/problem+json',
        'application/xml',
        'application/xhtml+xml',
      ]) {
        answer = typed(type, 'BM error'.codeUnits);
        expect(
          await fetchIdentificationBytes(_item(), fetch: fetch),
          isNull,
          reason: type,
        );
      }
    },
  );

  test(
    'a video or a sound is not read, though it begins as ISO media does',
    () async {
      // A QuickTime or MP4 file carries "ftyp" at offset 4, as a HEIC photo does.
      const isoMedia = [0, 0, 0, 20, 0x66, 0x74, 0x79, 0x70, 0x71, 0x74];
      for (final type in const ['video/quicktime', 'video/mp4', 'audio/mp4']) {
        answer = typed(type, isoMedia);
        expect(
          await fetchIdentificationBytes(_item(), fetch: fetch),
          isNull,
          reason: type,
        );
      }
    },
  );

  test('only the media type decides, not parameters such as a name', () async {
    answer = typed('application/octet-stream; name="html_reef.jpg"', [
      0xFF,
      0xD8,
      0xFF,
      0xE0,
      0,
    ]);

    expect(await fetchIdentificationBytes(_item(), fetch: fetch), isNotNull);
  });

  test('an answer with no content type is read', () async {
    answer = NetworkBytesOk(
      bytes: Uint8List.fromList([4]),
      contentType: null,
      finalUrl: 'https://nas.example/photo.jpg',
    );

    expect(await fetchIdentificationBytes(_item(), fetch: fetch), [4]);
  });
}
