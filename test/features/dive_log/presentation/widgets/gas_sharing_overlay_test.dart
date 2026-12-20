import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_sharing_overlay.dart';
import 'package:submersion/features/dive_log/presentation/widgets/safety_finding_text.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

/// Issue #5709: the band, edge lines, tooltip row and title of a gas sharing
/// finding.
void main() {
  SafetyFinding finding({
    SafetyRuleId rule = SafetyRuleId.gasSharing,
    int? start = 1200,
    int? end = 1680,
    double? value = 2.1,
  }) => SafetyFinding(
    id: 'f1',
    diveId: 'd1',
    ruleId: rule,
    severity: SafetySeverity.info,
    startTimestamp: start,
    endTimestamp: end,
    value: value,
    engineVersion: 14,
    createdAt: DateTime.utc(2026, 12, 13),
  );
  final l10n = AppLocalizationsEn();
  const units = UnitFormatter(AppSettings());
  final light = ColorScheme.fromSeed(seedColor: Colors.blue);
  final dark = ColorScheme.fromSeed(
    seedColor: Colors.blue,
    brightness: Brightness.dark,
  );

  group('bands', () {
    test('one band per gas sharing finding, clamped to the window', () {
      final bands = gasSharingBands(
        [finding(), finding(rule: SafetyRuleId.rapidAscent)],
        scheme: light,
        visibleMinX: 1500,
        visibleMaxX: 3000,
      );

      expect(bands, hasLength(1));
      expect(bands.single.x1, 1500);
      expect(bands.single.x2, 1680);
    });

    test('a period outside the window has no band', () {
      expect(
        gasSharingBands(
          [finding()],
          scheme: light,
          visibleMinX: 2000,
          visibleMaxX: 3000,
        ),
        isEmpty,
      );
    });

    test('the fill is stronger on a dark surface', () {
      double alpha(ColorScheme scheme) => gasSharingBands(
        [finding()],
        scheme: scheme,
        visibleMinX: 0,
        visibleMaxX: 3000,
      ).single.color!.a;

      expect(alpha(dark), greaterThan(alpha(light)));
    });

    test('no findings, no bands', () {
      expect(
        gasSharingBands(null, scheme: light, visibleMinX: 0, visibleMaxX: 3000),
        isEmpty,
      );
    });
  });

  test('edge lines are drawn only inside the window', () {
    final lines = gasSharingEdgeLines(
      [finding()],
      scheme: light,
      visibleMinX: 1500,
      visibleMaxX: 3000,
    );

    expect(lines.map((l) => l.x), [1680]);
  });

  test('the selected finding is drawn by its highlight alone', () {
    // Its own band and edges under the selection's stacked into a dark,
    // heavily outlined block that read as an inverted range selection.
    final other = SafetyFinding(
      id: 'f2',
      diveId: 'd1',
      ruleId: SafetyRuleId.gasSharing,
      severity: SafetySeverity.info,
      startTimestamp: 2000,
      endTimestamp: 2300,
      value: 0,
      engineVersion: 14,
      createdAt: DateTime.utc(2026, 12, 13),
    );
    final findings = [finding(), other];

    final bands = gasSharingBands(
      findings,
      scheme: light,
      visibleMinX: 0,
      visibleMaxX: 3000,
      selectedFindingId: 'f1',
    );
    final lines = gasSharingEdgeLines(
      findings,
      scheme: light,
      visibleMinX: 0,
      visibleMaxX: 3000,
      selectedFindingId: 'f1',
    );

    expect(bands.map((b) => (b.x1, b.x2)), [(2000.0, 2300.0)]);
    expect(lines.map((l) => l.x), [2000, 2300]);
    expect(
      gasSharingTooltip(findings, 1300, l10n: l10n, scheme: light),
      hasLength(1),
      reason: 'the tooltip still names the selected period',
    );
  });

  group('tooltip', () {
    test('the donor reads the rate ratio', () {
      final rows = gasSharingTooltip(
        [finding()],
        1300,
        l10n: l10n,
        scheme: light,
      );

      expect(rows.single.label, 'Gas sharing');
      expect(rows.single.value, '2.1x usual gas use');
    });

    test('the receiver reads that the own cylinder was not used', () {
      final rows = gasSharingTooltip(
        [finding(value: 0)],
        1300,
        l10n: l10n,
        scheme: light,
      );

      expect(rows.single.value, 'cylinder not used');
    });

    test('outside the period there is no row', () {
      expect(
        gasSharingTooltip([finding()], 600, l10n: l10n, scheme: light),
        isEmpty,
      );
    });
  });

  group('title', () {
    test('the donor gave gas', () {
      expect(
        safetyFindingTitle(finding(), l10n, units),
        'Gave gas to a buddy for 8m',
      );
    });

    test('the receiver breathed the buddy\'s gas', () {
      expect(
        safetyFindingTitle(finding(value: 0.02), l10n, units),
        "Breathed a buddy's gas for 8m",
      );
    });

    test('the rule has a name for settings and chips', () {
      expect(safetyRuleLabel(SafetyRuleId.gasSharing, l10n), 'Gas sharing');
    });
  });
}
