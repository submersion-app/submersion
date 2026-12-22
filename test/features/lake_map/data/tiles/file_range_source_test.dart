import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/lake_map/data/tiles/range_source.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('file_range_');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('reads asked for before close finish, later ones are refused', () async {
    // A later read must not open the file again: nothing would close that
    // handle, and a removed offline lake would stay on disk.
    final file = File(p.join(temp.path, 'lake.pmtiles'))
      ..writeAsBytesSync(List.generate(100, (i) => i));
    final source = FileRangeSource(file);
    final early = source.read(10, 5);
    final closing = source.close();
    expect(await early, [10, 11, 12, 13, 14]);
    await closing;
    await expectLater(source.read(0, 1), throwsA(isA<RangeReadException>()));
  });
}
