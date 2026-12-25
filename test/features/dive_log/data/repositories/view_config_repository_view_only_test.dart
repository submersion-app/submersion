import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/database/view_only_write_guard.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/data/repositories/view_config_repository.dart';
import 'package:submersion/features/dive_log/domain/entities/view_field_config.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_database.dart';
import '../../../../helpers/view_only_database.dart';

/// In a view-only browser (issue #4165) a table's columns can still be
/// resized, sorted and pinned while it is read. That changes what is on
/// screen and never the library, and is not worth a refusal.
void main() {
  late ViewConfigRepository repository;
  final refused = <String>[];

  setUp(() async {
    final db = await setUpViewOnlyTestDatabase();
    addTearDown(tearDownTestDatabase);
    final now = DateTime.utc(2026, 1, 1);
    await DiverRepository().createDiver(
      Diver(id: 'diver', name: 'A', createdAt: now, updatedAt: now),
    );
    repository = ViewConfigRepository(db);

    refused.clear();
    final sub = ViewOnlyRefusals.instance.stream.listen(refused.add);
    addTearDown(sub.cancel);
  });

  test('a view changed while reading is left out of the library', () async {
    await repository.saveRawConfig('diver', 'table_sites', '{"kept":true}');
    ViewOnlyMode.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);

    await repository.saveRawConfig('diver', 'table_sites', '{}');
    await repository.saveTableConfig(
      'diver',
      TableViewConfig(
        columns: [TableColumnConfig(field: DiveField.diveNumber, width: 99)],
      ),
    );
    await repository.saveCardConfig('diver', CardViewConfig.defaultCompact());
    await pumpEventQueue();

    expect(
      await repository.getRawConfig('diver', 'table_sites'),
      '{"kept":true}',
    );
    for (final mode in [ListViewMode.table, ListViewMode.compact]) {
      expect(await repository.getRawConfig('diver', mode.name), isNull);
    }
    expect(refused, isEmpty);
  });
}
