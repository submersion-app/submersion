import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/settings/presentation/conflicts/catalogue/dive_log_fields.dart';
import 'package:submersion/features/settings/presentation/conflicts/conflict_enum_labels.dart';
import 'package:submersion/features/settings/presentation/conflicts/conflict_field.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

/// Issue #5578: a sync conflict on a dive's weather conditions names them in
/// the diver's language.
void main() {
  final l10n = AppLocalizationsEn();

  test('the stored list reads as the localized names, in order', () {
    expect(weatherConditionsLabeler(l10n, '["storm","fog"]'), 'Fog, Storm');
  });

  test('a list this build cannot name has no label', () {
    expect(weatherConditionsLabeler(l10n, '["mist"]'), isNull);
    expect(weatherConditionsLabeler(l10n, 'not json'), isNull);
  });

  test('the catalogue labels the column with the detail label', () {
    final field = diveLogFields['weatherConditions']!;
    expect(field.kind, FieldKind.enumValue);
    expect(field.label(l10n), 'Weather Conditions');
    expect(field.enumLabel!(l10n, '["haze"]'), 'Haze');
  });
}
