import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'package:submersion/core/platform/browser_downloads.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/media_streaming.dart';
import 'package:submersion/features/media/data/browser_share/share_version.dart';
import 'package:submersion/features/media/data/browser_share/staged_copy.dart';

typedef _Read = FutureOr<Uint8List> Function(int start, int end);

class _Store implements RangeReadStore {
  _Store(this.onRead);

  final _Read onRead;
  int reads = 0;

  @override
  Future<Uint8List> readRange(
    String key, {
    required int start,
    required int endInclusive,
  }) async {
    reads++;
    return onRead(start, endInclusive);
  }
}

/// A server that answers every range with the whole file, in chunks.
class _WholeStore extends _Store implements WholeReadStore {
  _WholeStore(this.chunks, {this.honoured = 0, this.stall})
    : super((_, _) => throw StateError('read as a range'));

  final List<List<int>> chunks;

  /// How many ranges it answers before it starts to ignore them.
  final int honoured;

  /// Holds the file back after its first chunk.
  final Completer<void>? stall;
  int wholeReads = 0;

  @override
  Future<Uint8List> readHonouredRange(
    String key, {
    required int start,
    required int endInclusive,
  }) async {
    if (reads++ < honoured) return _range(start, endInclusive);
    throw const RangeIgnored();
  }

  @override
  Stream<List<int>> readWhole(String key) async* {
    wholeReads++;
    for (final chunk in chunks) {
      yield chunk;
      await stall?.future;
    }
  }
}

class _Stage implements StagedDownload {
  _Stage({this.full = false});

  final bool full;
  final List<Uint8List> pieces = [];
  int discards = 0;

  @override
  Future<void> add(Uint8List bytes) async {
    if (full) {
      throw const BrowserDownloadException(BrowserDownloadProblem.noRoom);
    }
    pieces.add(bytes);
  }

  @override
  Future<void> save({
    required String fileName,
    required String mimeType,
  }) async {}

  @override
  Future<void> discard() async => discards++;
}

final _file = Uint8List.fromList(List.generate(20, (i) => i));
Uint8List _range(int start, int end) =>
    Uint8List.sublistView(_file, start, end + 1);

/// Copying a stored video to the browser's disk (issue #4169).
void main() {
  late _Stage stage;
  late ColorEncodeCancel cancel;
  setUp(() {
    stage = _Stage();
    cancel = ColorEncodeCancel();
  });

  Future<bool> copy(
    _Store store, {
    int? size = 20,
    void Function(double)? onProgress,
  }) => copyToStage(
    store,
    ShareVersion(
      key: 'k',
      fileName: 'a.mp4',
      mimeType: 'video/mp4',
      sizeBytes: size,
    ),
    stage,
    cancel: cancel,
    onProgress: onProgress,
    pieceBytes: 8,
    retryDelay: Duration.zero,
  );

  const lost = MediaStoreException('x', kind: MediaStoreErrorKind.transient);

  test('copies in pieces and reports how far it is', () async {
    final fractions = <double>[];
    expect(await copy(_Store(_range), onProgress: fractions.add), isTrue);
    expect(stage.pieces.map((p) => p.length), [8, 8, 4]);
    expect(stage.pieces.expand((p) => p), _file);
    expect(fractions, [0.4, 0.8, 1.0]);
    expect(stage.discards, 0);
  });

  test('a short read carries on from where it ended', () async {
    final store = _Store((start, end) => _range(start, min(end, start + 4)));
    expect(await copy(store), isTrue);
    expect(stage.pieces.expand((p) => p), _file);
  });

  test('an empty read is an error, not an endless loop', () async {
    await expectLater(
      copy(_Store((_, _) => Uint8List(0))),
      throwsA(isA<MediaStoreException>()),
    );
    expect(stage.discards, 1);
  });

  test('a lost connection is retried twice, from the same place', () async {
    var failures = 2;
    final store = _Store((start, end) {
      if (start == 8 && failures-- > 0) throw lost;
      return _range(start, end);
    });
    expect(await copy(store), isTrue);
    expect(stage.pieces.expand((p) => p), _file);
    expect(store.reads, 5);
  });

  test('a third loss gives up and drops the file', () async {
    final store = _Store((_, _) => throw lost);
    await expectLater(copy(store), throwsA(same(lost)));
    expect(store.reads, 3);
    expect(stage.discards, 1);
  });

  test('a missing file is not asked for again', () async {
    const gone = MediaStoreException('x', kind: MediaStoreErrorKind.notFound);
    final store = _Store((_, _) => throw gone);
    await expectLater(copy(store), throwsA(same(gone)));
    expect(store.reads, 1);
    expect(stage.discards, 1);
  });

  test('a server fault is retried too', () async {
    // Dropbox reports a passing 503 as fatal.
    const fault = MediaStoreException('x', kind: MediaStoreErrorKind.fatal);
    var failures = 1;
    final store = _Store((start, end) {
      if (start == 8 && failures-- > 0) throw fault;
      return _range(start, end);
    });
    expect(await copy(store), isTrue);
    expect(stage.pieces.expand((p) => p), _file);
  });

  test('a refused sign-in is not asked again', () async {
    const refused = MediaStoreException('x', kind: MediaStoreErrorKind.auth);
    final store = _Store((_, _) => throw refused);
    await expectLater(copy(store), throwsA(same(refused)));
    expect(store.reads, 1);
  });

  group('a server that ignores ranges', () {
    final chunks = [for (var i = 0; i < 20; i += 5) _file.sublist(i, i + 5)];

    test('is read once, whole, and staged in pieces', () async {
      final fractions = <double>[];
      final store = _WholeStore(chunks);
      expect(await copy(store, onProgress: fractions.add), isTrue);
      expect(store.wholeReads, 1);
      expect(stage.pieces.map((p) => p.length), [8, 8, 4]);
      expect(stage.pieces.expand((p) => p), _file);
      expect(fractions.last, 1.0);
      expect(stage.discards, 0);
    });

    test('part-way keeps what is there already', () async {
      expect(await copy(_WholeStore(chunks, honoured: 1)), isTrue);
      expect(stage.pieces.expand((p) => p), _file);
    });

    test('and stops early is an error', () async {
      await expectLater(
        copy(_WholeStore(chunks.sublist(0, 3))),
        throwsA(isA<MediaStoreException>()),
      );
      expect(stage.discards, 1);
    });

    test('ends at once on Cancel', () async {
      final result = copy(_WholeStore(chunks, stall: Completer<void>()));
      await Future<void>.delayed(Duration.zero);
      cancel.cancel();
      expect(await result, isFalse);
      expect(stage.discards, 1);
    });
  });

  test('a full disk stops the copy and drops the file', () async {
    stage = _Stage(full: true);
    await expectLater(
      copy(_Store(_range)),
      throwsA(isA<BrowserDownloadException>()),
    );
    expect(stage.discards, 1);
  });

  test('a file of unknown size is not started', () async {
    final store = _Store(_range);
    await expectLater(
      copy(store, size: null),
      throwsA(isA<MediaStoreException>()),
    );
    expect(store.reads, 0);
    expect(stage.discards, 1);
  });

  test('Cancel ends a read that is still running', () async {
    final reading = Completer<Uint8List>();
    final result = copy(_Store((_, _) => reading.future));
    await Future<void>.delayed(Duration.zero);
    cancel.cancel();
    expect(await result, isFalse);
    expect(stage.discards, 1);
    // The abandoned read's own failure is nobody's error.
    reading.completeError(lost);
    await Future<void>.delayed(Duration.zero);
  });
}
