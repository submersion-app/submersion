import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';
import 'package:submersion/features/import_wizard/domain/adapters/import_source_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_wizard_providers.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// Writes a dive with samples and no data source, as an old file import did.
class _Adapter implements ImportSourceAdapter {
  _Adapter(this.db);

  final AppDatabase db;
  bool? owedDuring;

  @override
  String get displayName => 'x.uddf';
  @override
  String get defaultTagName => 'Import';
  @override
  ImportSourceType get sourceType => ImportSourceType.uddf;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #performImport) return _import();
    if (invocation.memberName == #duplicateActionsFor ||
        invocation.memberName == #supportedDuplicateActions) {
      return super.noSuchMethod(invocation);
    }
    return null;
  }

  Future<UnifiedImportResult> _import() async {
    owedDuring = (await OpenCheckStore.read(db)).repairsOwed;
    await insertDive(db, 'd1', diverId: 'me');
    await db.customStatement(
      'INSERT INTO dive_profile_series (id, dive_id, is_primary, '
      'sample_count, start_timestamp, end_timestamp, max_depth, first_depth, '
      'last_depth, codec_version, samples, created_at, updated_at) VALUES '
      "('p1', 'd1', 1, 0, 0, 0, 0, 0, 0, 1, x'00', 1, 1)",
    );
    return const UnifiedImportResult(
      importedCounts: {ImportEntityType.dives: 1},
      consolidatedCount: 0,
      skippedCount: 0,
      importedDiveIds: ['d1'],
    );
  }
}

void main() {
  tearDown(tearDownTestDatabase);

  test('what an import wrote is repaired when it ends', () async {
    final db = await setUpTestDatabase();
    await insertDiver(db, 'me');
    final adapter = _Adapter(db);
    final wizard = ImportWizardNotifier(adapter)
      ..setBundle(
        const ImportBundle(
          source: ImportSourceInfo(
            type: ImportSourceType.uddf,
            displayName: 'x.uddf',
          ),
          groups: {},
        ),
      );
    addTearDown(wizard.dispose);

    await wizard.performImport();

    expect(adapter.owedDuring, isTrue);
    final sources = await db
        .customSelect('SELECT dive_id FROM dive_data_sources')
        .get();
    expect([for (final row in sources) row.read<String>('dive_id')], ['d1']);
    expect((await OpenCheckStore.read(db)).repairsOwed, isFalse);
  });
}
