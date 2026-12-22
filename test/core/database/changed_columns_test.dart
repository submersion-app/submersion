import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/changed_columns.dart';
import 'package:submersion/core/database/database.dart';

void main() {
  final at = DateTime.utc(2026, 1, 15, 10);
  DiveDataSourcesData stored({Uint8List? raw, DateTime? entry}) =>
      DiveDataSourcesData(
        id: 'src-1',
        diveId: 'd1',
        isPrimary: true,
        maxDepth: 25,
        entryTime: entry,
        rawData: raw,
        importedAt: at,
        createdAt: at,
      );

  test('a write of the stored values changes nothing', () {
    expect(
      changedColumns(
        const DiveDataSourcesCompanion(maxDepth: Value(25)),
        stored(),
      ),
      isEmpty,
    );
  });

  test('names each column whose value differs', () {
    expect(
      changedColumns(
        const DiveDataSourcesCompanion(
          maxDepth: Value(26),
          avgDepth: Value(null),
          duration: Value(3000),
        ),
        stored(),
      ),
      {'max_depth', 'duration'},
    );
  });

  test('an absent or ignored column never counts', () {
    expect(
      changedColumns(
        DiveDataSourcesCompanion(
          maxDepth: const Value.absent(),
          lastParsedAt: Value(at),
        ),
        stored(),
        ignore: const {'last_parsed_at'},
      ),
      isEmpty,
    );
  });

  test('the same instant read back local is no change', () {
    expect(
      changedColumns(
        DiveDataSourcesCompanion(entryTime: Value(at)),
        stored(entry: at.toLocal()),
      ),
      isEmpty,
    );
    expect(
      changedColumns(
        DiveDataSourcesCompanion(
          entryTime: Value(at.add(const Duration(seconds: 1))),
        ),
        stored(entry: at.toLocal()),
      ),
      {'entry_time'},
    );
  });

  test('milliseconds the column cannot store are no change', () {
    // Drift keeps whole seconds, so a file's 10:00:00.500 reads back as
    // 10:00:00 and must not count as a change on every resync.
    expect(
      changedColumns(
        DiveDataSourcesCompanion(
          entryTime: Value(at.add(const Duration(milliseconds: 500))),
        ),
        stored(entry: at),
      ),
      isEmpty,
    );
  });

  test('blobs compare by content', () {
    expect(
      changedColumns(
        DiveDataSourcesCompanion(rawData: Value(Uint8List.fromList([1, 2]))),
        stored(raw: Uint8List.fromList([1, 2])),
      ),
      isEmpty,
    );
    expect(
      changedColumns(
        DiveDataSourcesCompanion(rawData: Value(Uint8List.fromList([1, 3]))),
        stored(raw: Uint8List.fromList([1, 2])),
      ),
      {'raw_data'},
    );
  });
}
