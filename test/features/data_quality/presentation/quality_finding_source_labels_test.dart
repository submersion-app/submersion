import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/presentation/widgets/quality_finding_message.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Issues #4574 and #5610: which source a Conflicting sources value names.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppLocalizations l10n;

  final fmt = QualityUnitFormatters(
    depth: (m) => 'D${m.toStringAsFixed(1)}',
    depthRate: (mpm) => 'R${mpm.toStringAsFixed(1)}',
    limitDepth: (m) => 'L${m.toStringAsFixed(1)}',
    pressure: (bar) => 'P${bar.toStringAsFixed(1)}',
    temperature: (c) => 'T${c.toStringAsFixed(1)}',
    temperatureDelta: (c) => 'TD${c.toStringAsFixed(1)}',
    sac: (lpm) => 'S${lpm.toStringAsFixed(1)}',
    date: (d) => 'DATE(${d.year}-${d.month}-${d.day})',
    dateTime: (d) => 'WHEN(${d.year}-${d.month}-${d.day})',
    time: (d) => 'TIME(${d.hour}:${d.minute})',
  );

  setUp(() {
    l10n = lookupAppLocalizations(const Locale('en'));
  });

  String detail(Map<String, Object?> params) => buildFindingMessage(
    l10n,
    QualityFinding(
      id: 'f-source',
      diveId: 'd1',
      detectorId: 'source_conflict',
      detectorVersion: 3,
      category: QualityCategory.source,
      severity: QualitySeverity.warning,
      status: QualityStatus.open,
      params: params,
      createdAt: DateTime.utc(2026, 7, 17),
      updatedAt: DateTime.utc(2026, 7, 17),
    ),
    fmt,
    sourceName: 'Perdix',
  ).detail;

  test('a reference that is only the longest source is not called '
      'primary', () {
    expect(
      detail({
        'sourceId': 's',
        'referenceIsPrimary': false,
        'primarySeconds': 2880,
        'sourceSeconds': 480,
      }),
      'Sources disagree on dive duration: 48 min vs. 8 min (Perdix)',
    );
  });

  test('a depth read within a partial recording says so', () {
    expect(
      detail({
        'sourceId': 's',
        'primaryWindowed': true,
        'primaryMaxDepth': 10.0,
        'sourceMaxDepth': 25.0,
      }),
      'Sources disagree on max depth: D10.0 (primary, same stretch) vs '
      'D25.0 (Perdix)',
    );
  });
}
