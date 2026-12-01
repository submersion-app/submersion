import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_computer/presentation/providers/reparse_providers.dart';
import 'package:submersion/features/dive_import/data/repositories/health_export_record_store.dart';
import 'package:submersion/features/dive_import/data/services/health_export_runner.dart';
import 'package:submersion/features/dive_import/domain/entities/health_export_record.dart';
import 'package:submersion/features/dive_import/presentation/providers/dive_resync_providers.dart';
import 'package:submersion/features/dive_import/presentation/providers/health_export_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_mirror_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_overflow_menu.dart';
import 'package:submersion/features/pre_dive/presentation/providers/pre_dive_providers.dart';
import 'package:submersion/shared/widgets/record_editing/record_operation_gate.dart';

import '../../../../../helpers/mock_providers.dart';
import '../../../../../helpers/test_app.dart';
import '../../../../dive_import/fakes/fake_health_export_service.dart';

/// "Save to Apple Health" on a dive's menu (issue #2931): where Health is,
/// for a dive Health may hold.
void main() {
  Future<void> pumpMenu(
    WidgetTester tester, {
    Dive? dive,
    bool health = true,
    bool saved = false,
    RecordOperationBlock operations = RecordOperationBlock.none,
  }) async {
    final shown = dive ?? createTestDiveWithBottomTime();
    SharedPreferences.setMockInitialValues({});
    final records = HealthExportRecordStore(
      await SharedPreferences.getInstance(),
    );
    if (saved) {
      await records.save(
        HealthExportRecord(
          diveId: shown.id,
          workoutUuid: 'w',
          syncVersion: 1,
          exportedAt: DateTime.utc(2024),
        ),
      );
    }
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          healthExportRecordStoreProvider.overrideWithValue(records),
          healthExportRunnerProvider.overrideWithValue(
            health
                ? HealthExportRunner(
                    service: FakeHealthExportService(),
                    records: records,
                    loadDive: (_) async => null,
                    loadFacts: (_) async => null,
                  )
                : null,
          ),
          diveHasRawDataProvider(shown.id).overrideWith((ref) async => false),
          diveHasImportedFileProvider(
            shown.id,
          ).overrideWith((ref) async => false),
          preDiveSessionForDiveProvider(
            shown.id,
          ).overrideWith((ref) async => null),
          mirrorCandidatesProvider(shown.id).overrideWith((ref) async => []),
        ],
        child: DiveDetailOverflowMenu(
          dive: shown,
          embedded: false,
          menuKey: GlobalKey(),
          displayOptions: MenuController(),
          onSelected: (_, _) {},
          operations: operations,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
  }

  const label = 'Save to Apple Health';
  const status = 'Saved to Apple Health';

  testWidgets('offered where Apple Health is', (tester) async {
    await pumpMenu(tester);

    expect(find.text(label), findsOneWidget);
    expect(find.text(status), findsNothing);
  });

  bool enabled(WidgetTester tester) => tester
      .widget<PopupMenuItem<String>>(
        find.ancestor(
          of: find.text(label),
          matching: find.byType(PopupMenuItem<String>),
        ),
      )
      .enabled;

  testWidgets('offered on a locked page: it does not change the dive', (
    tester,
  ) async {
    await pumpMenu(tester, operations: RecordOperationBlock.locked);

    expect(enabled(tester), isTrue);
  });

  testWidgets('waits for unsaved changes', (tester) async {
    await pumpMenu(tester, operations: RecordOperationBlock.unsaved);

    expect(enabled(tester), isFalse);
  });

  testWidgets('says when the dive is saved already', (tester) async {
    await pumpMenu(tester, saved: true);

    expect(find.text(status), findsOneWidget);
  });

  testWidgets('not offered without Apple Health', (tester) async {
    await pumpMenu(tester, health: false);

    expect(find.text(label), findsNothing);
  });

  testWidgets('not offered for a dive from Apple Health', (tester) async {
    await pumpMenu(
      tester,
      dive: createTestDiveWithBottomTime().copyWith(importSource: 'appleWatch'),
    );

    expect(find.text(label), findsNothing);
  });

  testWidgets('not offered for a planned dive', (tester) async {
    await pumpMenu(
      tester,
      dive: createTestDiveWithBottomTime().copyWith(isPlanned: true),
    );

    expect(find.text(label), findsNothing);
  });
}
