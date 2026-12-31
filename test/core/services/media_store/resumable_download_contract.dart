import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/resumable_download.dart';

/// One adapter under the resume contract, built for a chunk size.
class ResumeHarness {
  ResumeHarness({
    required this.store,
    required this.captured,
    required this.setIgnoresRange,
  });

  final MediaObjectStore store;

  /// Every request the fake server saw.
  final List<http.Request> captured;

  final void Function(bool ignores) setIgnoresRange;

  ResumableDownloadStore get resumable => store as ResumableDownloadStore;

  /// The start offset of each ranged GET, in order.
  List<int> get rangeStarts => [
    for (final request in captured)
      if ((request.headers['Range'] ?? request.headers['range']) case final r?)
        int.parse(RegExp(r'bytes=(\d+)-').firstMatch(r)!.group(1)!),
  ];
}

const _chunk = 16 * 1024;
const _key = 'smv1/objects/ab/abcdef.mp4';

Uint8List _object(int length) =>
    Uint8List.fromList([for (var i = 0; i < length; i++) (i * 31 + 7) % 251]);

/// Resumable, cancellable downloads (issue #5443): every adapter appends to
/// a partial from its length, stops between chunks when asked, and copes
/// with a server that ignores `Range`.
void runResumableDownloadContract(
  String name,
  Future<ResumeHarness> Function(int chunkBytes) build,
) {
  group('$name resumable download', () {
    late Directory tmp;
    late ResumeHarness harness;
    final object = _object(3 * _chunk);

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('resume_contract');
      harness = await build(_chunk);
      final src = File(p.join(tmp.path, 'src'))..writeAsBytesSync(object);
      await harness.store.putFile(_key, src, contentType: 'video/mp4');
      harness.captured.clear();
    });

    tearDown(() => tmp.delete(recursive: true));

    File partial([List<int>? bytes]) {
      final file = File(p.join(tmp.path, 'partial'));
      if (bytes != null) file.writeAsBytesSync(bytes);
      return file;
    }

    test('resumes from the partial length', () async {
      const half = _chunk + _chunk ~/ 2;
      final file = partial(object.sublist(0, half));
      final progress = <int>[];

      await harness.resumable.getFileFrom(
        _key,
        file,
        onProgress: (done, total) {
          expect(total, object.length);
          progress.add(done);
        },
      );

      expect(harness.rangeStarts.first, half);
      expect(file.readAsBytesSync(), object);
      expect(progress.first, greaterThan(half));
      expect(progress.last, object.length);
    });

    test('starts from zero with no partial', () async {
      final file = partial();

      await harness.resumable.getFileFrom(_key, file);

      expect(harness.rangeStarts.first, 0);
      expect(file.readAsBytesSync(), object);
    });

    test('a cancel between chunks stops and keeps what arrived', () async {
      final file = partial(const []);
      var asked = 0;

      await expectLater(
        harness.resumable.getFileFrom(
          _key,
          file,
          isCancelled: () => ++asked > 1,
        ),
        throwsA(isA<DownloadCancelled>()),
      );

      expect(file.lengthSync(), greaterThan(0));
      expect(file.lengthSync(), lessThan(object.length));
    });

    test('a server that ignores Range still yields the whole file', () async {
      harness.setIgnoresRange(true);
      final file = partial(object.sublist(0, _chunk + 10));

      await harness.resumable.getFileFrom(_key, file);

      expect(file.readAsBytesSync(), object);
      // One ranged request, not one per chunk: each answer is the whole
      // object, so asking chunk by chunk would fetch it again and again.
      expect(harness.rangeStarts, hasLength(1));
    });

    test('a partial longer than the object starts again', () async {
      final file = partial([...object, 1, 2, 3]);

      await harness.resumable.getFileFrom(_key, file);

      expect(file.readAsBytesSync(), object);
    });

    test('a missing object is notFound', () async {
      await expectLater(
        harness.resumable.getFileFrom('smv1/objects/zz/none.mp4', partial()),
        throwsA(
          isA<MediaStoreException>().having(
            (e) => e.kind,
            'kind',
            MediaStoreErrorKind.notFound,
          ),
        ),
      );
    });
  });
}
