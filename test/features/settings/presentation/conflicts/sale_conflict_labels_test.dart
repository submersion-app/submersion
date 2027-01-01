import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/settings/presentation/conflicts/catalogue/equipment_fields.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A sync conflict on what gear sold for (issue #6254) is named, not shown
/// under its column.
void main() {
  test('the sale price and its currency have labels', () async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    expect(equipmentFields['salePrice']!.label(l10n), 'Sale Price');
    expect(
      equipmentFields['saleCurrency']!.label(l10n),
      l10n.settings_conflict_field_saleCurrency,
    );
  });
}
