// pre-push: scans lib/l10n/arb/
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/l10n/arb/app_localizations.dart';

/// In German "Seekarte" is a nautical chart, and it is what this app calls
/// its nautical map style. While the lake map was the "3D-Seekarte" the two
/// could be told apart; without "3D" (issue #6219) the lake map needs a
/// word of its own, "Seenkarte".
void main() {
  late AppLocalizations de;

  setUpAll(() {
    de = lookupAppLocalizations(const Locale('de'));
  });

  test('the nautical map style is the Seekarte', () {
    expect(de.settings_appearance_mapStyle_nautical, 'Seekarte');
  });

  test('no German lake map string says Seekarte', () {
    final arb =
        json.decode(
              File(
                p.join('lib', 'l10n', 'arb', 'app_de.arb'),
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;

    final offenders = <String>[];
    arb.forEach((key, value) {
      if (!key.startsWith('lakeMap_')) return;
      if (value is String && value.contains('Seekarte')) {
        offenders.add('$key = $value');
      }
    });

    expect(
      offenders,
      isEmpty,
      reason:
          'The lake map is the Seenkarte in German: Seekarte is the '
          'nautical chart. Offending keys:\n${offenders.join('\n')}',
    );
  });

  test('the lake map is the Seenkarte, wherever it is named', () {
    expect(de.lakeMap_title, 'Seenkarte');
    expect(de.lakeMap_offline_section, 'Seenkarten');
    expect(de.lakeMap_error_unsupported, contains('Seenkarte'));
    expect(de.lakeMap_overlay_open('Rotsee'), contains('Seenkarte'));
    expect(de.lakeMap_offline_cache_clearFailed, contains('Seenkarte'));
    expect(de.lakeMap_offline_removeFailed('Rotsee'), contains('Seenkarte'));
  });
}
