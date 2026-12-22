import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';

import '../../../helpers/temp_dir.dart';

void main() {
  late Directory support;
  late IdentificationCropStore store;

  setUp(() async {
    support = await Directory.systemTemp.createTemp('crop_store_test');
    store = IdentificationCropStore(supportPath: () async => support.path);
  });
  tearDown(() => deleteTempDir(support));

  final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);

  test(
    'crops live under species_id/crops/<media>/<identification>.jpg',
    () async {
      final file = await store.fileFor('m1', 'i1');
      expect(
        file.path,
        p.join(support.path, 'species_id', 'crops', 'm1', 'i1.jpg'),
      );
      expect(
        (await store.root()).path,
        p.join(support.path, 'species_id', 'crops'),
      );
    },
  );

  test('a written crop is present and reads back', () async {
    await store.write('m1', 'i1', jpeg);
    expect(await (await store.fileFor('m1', 'i1')).readAsBytes(), jpeg);
    expect(await store.allPresent('m1', ['i1']), isTrue);
  });

  test('one missing crop means not all present', () async {
    await store.write('m1', 'i1', jpeg);
    expect(await store.allPresent('m1', ['i1', 'i2']), isFalse);
  });

  test('a photo analysed here is remembered until its folder goes', () async {
    expect(await store.wasAnalysedHere('m1'), isFalse);
    await store.markAnalysed('m1');
    expect(await store.wasAnalysedHere('m1'), isTrue);
    expect(await store.wasAnalysedHere('m2'), isFalse);
    await store.deleteMedia(['m1']);
    expect(await store.wasAnalysedHere('m1'), isFalse);
  });

  test('writes and deletes are announced by media id', () async {
    final seen = <String>[];
    final sub = store.watchChanges().listen(seen.add);
    await store.write('m1', 'i1', jpeg);
    await store.delete('m1', ['i1']);
    await store.deleteMedia(['m2']);
    await pumpEventQueue();
    await sub.cancel();
    expect(seen, ['m1', 'm1', 'm2']);
  });

  test('no identifications means nothing is missing', () async {
    expect(await store.allPresent('m1', const []), isTrue);
  });

  test('deleting media removes its folder and nothing else', () async {
    await store.write('m1', 'i1', jpeg);
    await store.write('m2', 'i2', jpeg);
    await store.deleteMedia(['m1']);
    expect(
      await Directory(
        p.join(support.path, 'species_id', 'crops', 'm1'),
      ).exists(),
      isFalse,
    );
    expect(await store.allPresent('m2', ['i2']), isTrue);
  });

  test('deleting some crops leaves the rest', () async {
    await store.write('m1', 'i1', jpeg);
    await store.write('m1', 'i2', jpeg);
    await store.delete('m1', ['i1']);
    expect(await store.allPresent('m1', ['i2']), isTrue);
    expect(await store.allPresent('m1', ['i1']), isFalse);
  });

  test('deleting a photo\'s crops counts zero bytes', () async {
    await store.write('m1', 'i1', jpeg);
    expect(await store.sizeBytes(), jpeg.length);
    await store.deleteMedia(['m1']);
    expect(await store.sizeBytes(), 0);
  });

  test('crop files are listed by media, without the analysed mark or a '
      'half-written crop (issue #4890)', () async {
    await store.write('m1', 'i1', jpeg);
    await store.write('m1', 'i2', jpeg);
    await store.write('m2', 'i3', jpeg);
    await store.markAnalysed('m1');
    await store.markAnalysed('m3');
    await File(
      p.join((await store.root()).path, 'm2', 'i4.jpg.tmp'),
    ).writeAsBytes(jpeg);

    final listed = await store.fileIds();

    expect(listed.keys, unorderedEquals(['m1', 'm2']));
    expect(listed['m1'], unorderedEquals(['i1', 'i2']));
    expect(listed['m2'], ['i3']);
  });

  test('a crop another cleanup removes mid-way does not stop the rest '
      '(issue #4890)', () async {
    final racing = _RacingStore(supportPath: () async => support.path);
    addTearDown(racing.dispose);
    await racing.write('m1', 'i2', jpeg);

    await expectLater(racing.deleteFiles('m1', ['gone', 'i2']), completes);

    expect(await racing.allPresent('m1', ['i2']), isFalse);
  });

  test('a folder that cannot be read lists no crops', () async {
    expect(
      await IdentificationCropStore.cropIdsIn(
        Directory(p.join(support.path, 'never-made')),
      ),
      isEmpty,
    );
  });

  test('deleting crop files removes only those, announced once', () async {
    await store.write('m1', 'i1', jpeg);
    await store.write('m1', 'i2', jpeg);
    final seen = <String>[];
    final sub = store.watchChanges().listen(seen.add);
    addTearDown(sub.cancel);

    await store.deleteFiles('m1', ['i1', 'absent']);
    await store.deleteFiles('m1', ['absent']);
    await pumpEventQueue();

    expect(await store.allPresent('m1', ['i1']), isFalse);
    expect(await store.allPresent('m1', ['i2']), isTrue);
    expect(seen, ['m1']);
  });

  test('an id that could leave the folder is refused', () async {
    expect(() => store.fileFor('..', 'i1'), throwsArgumentError);
    expect(() => store.fileFor('m1', p.join('a', 'b')), throwsArgumentError);
  });

  test('non-portable ids are encoded on disk and decoded on reads', () async {
    const mediaId = 'scratch:abc';
    const identificationId = 'species:1';

    final file = await store.fileFor(mediaId, identificationId);
    expect(file.path, isNot(contains('scratch:abc')));
    expect(file.path, isNot(contains('species:1.jpg')));

    await store.write(mediaId, identificationId, jpeg);

    expect(await store.presentAmong(mediaId, [identificationId]), {
      identificationId,
    });
    expect(await store.fileIds(), {
      mediaId: [identificationId],
    });
    expect(await store.mediaWithFiles(), [mediaId]);
  });

  test('encoded names stay apart on a file system that ignores case', () async {
    // Windows and macOS: names that differ only in case are one file.
    final upper = await store.fileFor('scratch:Ab', 'i1');
    final lower = await store.fileFor('scratch:aB', 'i1');

    expect(upper.path.toLowerCase(), isNot(lower.path.toLowerCase()));
  });

  test('an id shaped like an encoded name never shares its file', () async {
    // ':' is stored as `~3a`; the id `~3a` itself must land elsewhere.
    final colon = await store.fileFor(':', 'i1');
    final lookalike = await store.fileFor('~3a', 'i1');
    expect(colon.path, isNot(lookalike.path));

    await store.write('~3a', 'i1', jpeg);

    expect(await store.presentAmong('~3a', ['i1']), {'i1'});
    expect(await store.presentAmong(':', ['i1']), isEmpty);
    expect(await store.mediaWithFiles(), ['~3a']);
  });

  test('a Windows device name is never a file or folder name', () async {
    for (final id in ['NUL', 'con', 'COM1', 'lpt9', 'AUX.x']) {
      final file = await store.fileFor(id, id);
      final parts = p.split(file.path).reversed.take(2).toList();
      expect(parts.first, startsWith('~'), reason: id);
      expect(parts.last, startsWith('~'), reason: id);
    }

    await store.write('NUL', 'COM1', jpeg);

    expect(await store.fileIds(), {
      'NUL': ['COM1'],
    });
  });

  test('a hex name the store would not write keeps its own name', () async {
    // `a` is stored as `a`, so a folder `~61` is not media `a`.
    final stray = Directory(p.join((await store.root()).path, '~61'));
    await stray.create(recursive: true);
    await File(p.join(stray.path, 'i1.jpg')).writeAsBytes(jpeg);

    expect(await store.mediaWithFiles(), ['~61']);
    // The listed id leads back to the same folder, so its crops are found
    // and cleaned up rather than skipped.
    expect(await store.fileIds(), {
      '~61': ['i1'],
    });
    expect(await store.presentAmong('~61', ['i1']), {'i1'});
    await store.deleteFiles('~61', ['i1']);
    expect(File(p.join(stray.path, 'i1.jpg')).existsSync(), isFalse);
    await store.deleteMedia(['~61'], publish: false);
    expect(stray.existsSync(), isFalse);
  });

  test('a kept name never meets an encoding in another case', () async {
    // ':' is stored as `~3a`, so `~3A` cannot keep its own name on a file
    // system that ignores case.
    final colon = await store.fileFor(':', 'i1');
    final upper = await store.fileFor('~3A', 'i1');
    expect(upper.path.toLowerCase(), isNot(colon.path.toLowerCase()));
  });

  test('a malformed encoded file name is passed through unchanged', () async {
    final mediaDir = Directory(p.join((await store.root()).path, 'm1'));
    await mediaDir.create(recursive: true);
    await File(p.join(mediaDir.path, '~not-hex.jpg')).writeAsBytes(jpeg);

    expect(await IdentificationCropStore.cropIdsIn(mediaDir), ['~not-hex']);
    expect(await store.presentAmong('m1', ['~not-hex']), {'~not-hex'});
    expect(
      (await store.fileFor('m1', '~not-hex')).path,
      p.join(mediaDir.path, '~not-hex.jpg'),
    );
  });
}

/// A store whose crop `gone` is removed by another cleanup between the
/// check that it exists and its delete.
class _RacingStore extends IdentificationCropStore {
  _RacingStore({required super.supportPath});

  @override
  Future<File> fileFor(String mediaId, String identificationId) async =>
      identificationId == 'gone'
      ? _VanishedFile()
      : super.fileFor(mediaId, identificationId);
}

class _VanishedFile extends Fake implements File {
  @override
  String get path => 'gone.jpg';

  @override
  Future<bool> exists() async => true;

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      Future.error(PathNotFoundException(path, const OSError('gone', 2)));
}
