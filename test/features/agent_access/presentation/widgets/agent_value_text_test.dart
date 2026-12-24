import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/agent_access/presentation/widgets/agent_write_confirm_dialog.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Issue #4294: a paper logbook's times and visibility read in the diver's
/// units in the confirm dialog.
void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  const feet = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));

  test('a measured visibility reads in the diver\'s depth unit', () {
    expect(agentValueText(l, feet, 'visibility_m', 18.288), contains('60'));
    expect(agentValueText(l, feet, 'visibility_m', 18.288), contains('ft'));
    expect(agentValueText(l, feet, 'visibility_min_m', 24.384), contains('80'));
  });

  test('a runtime and a bottom time read as minutes and seconds', () {
    expect(agentValueText(l, feet, 'runtime_s', 3000), '50:00');
    expect(agentValueText(l, feet, 'bottom_time_s', 2430), '40:30');
  });

  test('a dive number reads as the number', () {
    expect(agentValueText(l, feet, 'dive_number', 20), '20');
  });

  // Issue #5778: a cleared list, and an altitude, which has a unit of its own.
  test('an empty list reads as none', () {
    expect(
      agentValueText(l, feet, 'entry_methods', const <String>[]),
      l.settings_agentAccess_confirm_none,
    );
  });

  test('an altitude reads in the altitude unit, not the depth unit', () {
    const depthOnly = UnitFormatter(
      AppSettings(depthUnit: DepthUnit.feet, altitudeUnit: AltitudeUnit.meters),
    );
    const altitudeOnly = UnitFormatter(
      AppSettings(depthUnit: DepthUnit.meters, altitudeUnit: AltitudeUnit.feet),
    );
    expect(
      agentValueText(l, depthOnly, 'altitude_m', 1200.0),
      depthOnly.formatAltitude(1200),
    );
    expect(
      agentValueText(l, altitudeOnly, 'altitude_m', 1200.0),
      altitudeOnly.formatAltitude(1200),
    );
    expect(
      depthOnly.formatAltitude(1200),
      isNot(altitudeOnly.formatAltitude(1200)),
    );
  });

  // A currency rule or a service type with nothing listed is not narrowed.
  test('an empty list that limits nothing reads as any', () {
    for (final key in [
      'agencies',
      'levels',
      'applicable_types',
      'counted_dive_type_ids',
      'counted_dive_modes',
    ]) {
      expect(
        agentValueText(l, feet, key, const <String>[]),
        l.media_library_filter_any,
        reason: key,
      );
    }
  });

  // On a card's own setting, null keeps the list its rule has.
  test('a card following its rule tells that from any dive', () {
    for (final key in ['counted_dive_type_ids', 'counted_dive_modes']) {
      expect(
        agentValueText(l, feet, key, null),
        l.certifications_currency_mappingDialog_reset,
        reason: key,
      );
    }
  });

  // Null follows the site's types; an empty list adds none.
  test('a site\'s dive types tell the default from no types', () {
    expect(
      agentValueText(l, feet, 'dive_type_ids', null),
      l.diveSites_diveTypesUseDefaults,
    );
    expect(
      agentValueText(l, feet, 'dive_type_ids', const <String>[]),
      l.diveSites_diveTypesNoneFromSite,
    );
  });
}
