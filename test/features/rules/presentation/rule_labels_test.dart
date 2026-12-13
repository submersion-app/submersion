import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/bulk_edit/bulk_edit_field_set.dart';
import 'package:submersion/features/rules/domain/entities/rule_action.dart';
import 'package:submersion/features/rules/domain/rule_field_value.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/rules/domain/rule_value_kind.dart';
import 'package:submersion/features/rules/presentation/rule_labels.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../rules_fixture.dart';

/// Rule values read like the rest of the app (#3513): in the diver's
/// units and with the locale's digits.
void main() {
  late String? previousLocale;

  setUp(() {
    previousLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'en';
  });

  tearDown(() {
    Intl.defaultLocale = previousLocale;
  });

  const metric = UnitFormatter(AppSettings());
  const imperial = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));

  test('a plain number reads with the locale\'s decimal separator', () {
    Intl.defaultLocale = 'de';
    expect(ruleNumberLabel(metric, RuleUnit.none, 1.3), '1,3');
    expect(ruleNumberLabel(metric, RuleUnit.none, 2), '2');
  });

  test('surface pressure follows the diver\'s units', () {
    expect(ruleNumberLabel(metric, RuleUnit.millibar, 1.013), '1013 mbar');
    expect(
      ruleNumberLabel(imperial, RuleUnit.millibar, 1.013),
      contains('inHg'),
    );
  });

  test('a diluent reads as plain percentages', () {
    Intl.defaultLocale = 'de';
    expect(ruleDiluentLabel(21.0, 35.5), '21/35,5');
    expect(ruleDiluentLabel(null, 0), '-/0');
  });

  test('an enum set value reads as its localized names (#5578)', () {
    final l = AppLocalizationsEn();
    expect(
      ruleValueLabel(
        l,
        const UnitFormatter(AppSettings()),
        kind: RuleValueKind.enumSet,
        unit: RuleUnit.none,
        fieldName: 'weatherConditions',
        value: '["fog","thunderstorm"]',
      ),
      'Fog, Thunderstorm',
    );
  });

  test('weather conditions read in the diver\'s language (#5578)', () {
    final l = AppLocalizationsEn();
    expect(
      ruleDiveFieldLabel(l, BulkField.weatherConditions),
      'weather conditions',
    );
    expect(
      ruleEnumValueLabel(l, 'weatherConditions', 'thunderstorm'),
      'Thunderstorm',
    );
  });

  test('exposure protection reads in the diver\'s language (#5144)', () {
    final l = AppLocalizationsEn();
    expect(
      ruleDiveFieldLabel(l, BulkField.exposureProtection),
      'Exposure protection',
    );
    expect(ruleEnumValueLabel(l, 'exposureProtection', 'semiDry'), 'Semi-dry');
  });

  test('ruleTriggersLabel lists the edit trigger (#4411)', () {
    final l = AppLocalizationsEn();
    const all = {
      RuleTrigger.afterImport,
      RuleTrigger.afterManualCreate,
      RuleTrigger.afterEdit,
    };
    expect(
      ruleTriggersLabel(
        l,
        ruleOf(RuleSubject.dives, kAddDeepType).copyWith(triggers: all),
      ),
      'After import, After logging a dive by hand, After editing a dive',
    );
    expect(
      ruleTriggersLabel(
        l,
        ruleOf(
          RuleSubject.sites,
          const AppendSiteDescriptionAction('x'),
        ).copyWith(triggers: {RuleTrigger.afterEdit}),
      ),
      'After editing a site',
    );
  });
}
