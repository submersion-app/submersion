import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/presentation/widgets/safety_finding_text.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

/// A finding stores its worst value but lasts as long as its limit was
/// crossed, so a title must not claim the worst value held for that long
/// (#5294: "exceeded 13m/min for 15s" on a dive that touched 13 m/min once).
void main() {
  SafetyFinding finding(SafetyRuleId rule, double? value) => SafetyFinding(
    id: 'f1',
    diveId: 'd1',
    ruleId: rule,
    severity: SafetySeverity.significant,
    startTimestamp: 685,
    endTimestamp: 700,
    value: value,
    engineVersion: 14,
    createdAt: DateTime.utc(2027, 1, 2),
  );
  final l10n = AppLocalizationsEn();
  const metric = UnitFormatter(AppSettings());
  const imperial = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));

  test('a rapid ascent names its peak and the limit the time is for', () {
    expect(
      safetyFindingTitle(finding(SafetyRuleId.rapidAscent, 13.2), l10n, metric),
      'Ascent peaked at 13m/min and stayed above 9m/min for 15s',
    );
  });

  test('both ascent rates follow the diver\'s depth unit', () {
    expect(
      safetyFindingTitle(
        finding(SafetyRuleId.rapidAscent, 13.2),
        l10n,
        imperial,
      ),
      'Ascent peaked at 43ft/min and stayed above 30ft/min for 15s',
    );
  });

  test('a rapid ascent with no stored peak still names the limit', () {
    expect(
      safetyFindingTitle(finding(SafetyRuleId.rapidAscent, null), l10n, metric),
      'Ascent peaked at -- and stayed above 9m/min for 15s',
    );
  });

  test('a missed deco stop gives its excess as a maximum', () {
    expect(
      safetyFindingTitle(
        finding(SafetyRuleId.missedDecoStop, 2.5),
        l10n,
        metric,
      ),
      'Depth was up to 2.5m above the required stop ceiling for 15s',
    );
  });

  for (final locale in AppLocalizations.supportedLocales) {
    test('$locale keeps every figure of both titles', () {
      final translated = lookupAppLocalizations(locale);
      final ascent = safetyFindingTitle(
        finding(SafetyRuleId.rapidAscent, 13.2),
        translated,
        metric,
      );
      expect(ascent, contains('13m/min'));
      expect(ascent, contains(RegExp(r'(?<!\d)9m/min')));
      expect(ascent, contains('15s'));
      // The peak comes first in every language, so swapped String arguments
      // cannot pass unnoticed.
      expect(
        ascent.indexOf('13m/min'),
        lessThan(ascent.indexOf(RegExp(r'(?<!\d)9m/min'))),
      );

      final stop = safetyFindingTitle(
        finding(SafetyRuleId.missedDecoStop, 2.5),
        translated,
        metric,
      );
      expect(stop, contains('2.5m'));
      expect(stop, contains('15s'));
    });
  }
}
