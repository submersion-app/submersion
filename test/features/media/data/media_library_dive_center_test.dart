import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_library_repository.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/media_library_grouping.dart';
import 'package:submersion/features/media/presentation/widgets/media_library_groupers.dart';

import '../../../helpers/test_database.dart';

/// A dive center's own photos in the media library (issue #1744): grouped
/// under the center by name, found by the Dive center facet, and never
/// counted as unlinked.
void main() {
  late AppDatabase db;
  final repo = MediaLibraryRepository();

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO dive_centers (id, name, notes, created_at, updated_at) "
      "VALUES ('c1', 'Reef Divers', '', 1, 1)",
    );
    await db.customStatement(
      'INSERT INTO media (id, file_path, file_type, taken_at, created_at, '
      'updated_at, dive_center_id) VALUES '
      "('shop', 'a', 'photo', 2, 1, 1, 'c1'), "
      "('loose', 'b', 'photo', 1, 1, 1, NULL)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<List<String>> ids(MediaLibraryFilter filter) async => [
    for (final e in (await repo.getPage(diverId: null, filter: filter)).entries)
      e.item.id,
  ];

  test(
    'the Dive center facet finds a center photo; Unlinked does not',
    () async {
      expect(
        await ids(
          const MediaLibraryFilter(
            attachedTo: {MediaAttachmentKind.diveCenter},
          ),
        ),
        ['shop'],
      );
      expect(
        await ids(
          const MediaLibraryFilter(attachedTo: {MediaAttachmentKind.unlinked}),
        ),
        ['loose'],
      );
    },
  );

  test('grouped by dive, a center photo is under its center, by name, before '
      'Unlinked', () async {
    final page = await repo.getPage(
      diverId: null,
      filter: const MediaLibraryFilter(),
      grouping: MediaLibraryGrouping.dive,
    );
    expect(page.entries.map((e) => e.item.id), ['shop', 'loose']);
    expect(page.entries.first.attachedDiveCenterName, 'Reef Divers');

    final groups = groupByDive(page.entries);
    expect(groups, hasLength(2));
    final header = groups.first.header as DiveCenterGroupHeader;
    expect(header.diveCenterId, 'c1');
    expect(header.name, 'Reef Divers');
    expect(groups.last.header, isA<DiveGroupHeader>());
  });
}
