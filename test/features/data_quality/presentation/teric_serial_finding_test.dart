import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/data_quality/data/services/teric_serial_repair_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/domain/repairs/quality_repair_action.dart';
import 'package:submersion/features/data_quality/presentation/pages/data_quality_inbox_actions.dart';
import 'package:submersion/features/data_quality/presentation/widgets/quality_finding_message.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// How a Teric serial finding reads and what it offers (issue #5782).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fmt = QualityUnitFormatters(
    depth: (m) => '$m',
    depthRate: (mpm) => '$mpm',
    limitDepth: (m) => '$m',
    pressure: (bar) => '$bar',
    temperature: (c) => '$c',
    temperatureDelta: (c) => '$c',
    sac: (lpm) => '$lpm',
    date: (d) => '$d',
    dateTime: (d) => '$d',
    time: (d) => '$d',
  );

  final finding = QualityFinding(
    id: 'f1',
    diveId: 'd1',
    computerId: 'teric',
    detectorId: 'teric_serial_order',
    detectorVersion: 1,
    category: QualityCategory.tank,
    severity: QualitySeverity.warning,
    status: QualityStatus.open,
    params: const {
      'tanks': {'t1': '180777', 't2': '220183'},
      'serials': {'770718': '180777', '830122': '220183'},
    },
    createdAt: DateTime.utc(2026, 12, 15),
    updatedAt: DateTime.utc(2026, 12, 15),
  );

  test('names each stored serial and the serial it really is', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final message = buildFindingMessage(l10n, finding, fmt);

    expect(message.title, 'Reversed Teric serial');
    expect(
      message.detail,
      'The Teric stored transmitter serials with their digit pairs '
      'reversed: 770718 is 180777, 830122 is 220183',
    );
  });

  test('joins the pairs with the language\'s own separator', () {
    final l10n = lookupAppLocalizations(const Locale('ja'));
    final detail = buildFindingMessage(l10n, finding, fmt).detail;

    expect(detail, contains('770718 は 180777、830122 は 220183'));
  });

  test('offers the correction first, then the dive', () {
    final options = repairOptionsFor(finding);

    expect(options.first, isA<CorrectTericSerialsRepair>());
    expect(options.last, isA<GoToDiveRepair>());
  });

  group('summary', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    test('names each kind of change, and leaves out what did not happen', () {
      expect(
        tericSerialRepairSummary(
          l10n,
          const TericSerialRepairResult(correctedDives: 2, mergedDives: 1),
        ),
        'Serials corrected on 2 dives. Duplicate cylinders merged on 1 dive',
      );
    });

    test('a merge that failed is reported after the merges', () {
      expect(
        tericSerialRepairSummary(
          l10n,
          const TericSerialRepairResult(correctedDives: 3, failedMerges: 1),
        ),
        'Serials corrected on 3 dives. Duplicate cylinders could not be '
        'merged on 1 dive',
      );
    });

    test('entries left for the diver are reported on their own', () {
      expect(
        tericSerialRepairSummary(
          l10n,
          const TericSerialRepairResult(conflicts: 1),
        ),
        'Transmitter entries to review: 1',
      );
    });

    test('a registry-only repair says it was applied', () {
      expect(
        tericSerialRepairSummary(
          l10n,
          const TericSerialRepairResult(rekeyedEntries: 1),
        ),
        'Repair applied',
      );
    });
  });
}
