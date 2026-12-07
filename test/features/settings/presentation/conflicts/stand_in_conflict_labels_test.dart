import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/conflicts/catalogue/equipment_fields.dart';
import 'package:submersion/features/settings/presentation/conflicts/conflict_field_format.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A sync conflict on a computer's sidemount stand-in setting (issue #5484)
/// names the transmitter and the side, never a bare slot number.
void main() {
  late AppLocalizations l10n;
  const units = UnitFormatter(AppSettings());

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  String fmt(String column, Object value) => formatConflictValue(
    l10n: l10n,
    units: units,
    field: equipmentFields[column]!,
    value: value,
  );

  test('the real gas slot reads as its transmitter', () {
    expect(fmt('standInRealSlot', 0), 'Transmitter 1');
    expect(fmt('standInRealSlot', 1), 'Transmitter 2');
  });

  test('the left slot reads as the side Transmitter 1 is on', () {
    expect(fmt('standInLeftSlot', 0), 'Left');
    expect(fmt('standInLeftSlot', 1), 'Right');
  });
}
