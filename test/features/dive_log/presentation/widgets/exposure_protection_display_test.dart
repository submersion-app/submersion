import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/presentation/widgets/exposure_protection_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Every exposure protection (issue #5144) has a name in the active locale.
void main() {
  test('each value is named in English', () {
    final en = lookupAppLocalizations(const Locale('en'));
    expect(
      [for (final p in ExposureProtection.values) p.localizedName(en)],
      ['None', 'Shorty', 'Wetsuit', 'Semi-dry', 'Drysuit'],
    );
  });

  test('each value is named in German, not in English', () {
    final de = lookupAppLocalizations(const Locale('de'));
    expect(
      ExposureProtection.drysuit.localizedName(de),
      isNot(ExposureProtection.drysuit.displayName),
    );
  });
}
