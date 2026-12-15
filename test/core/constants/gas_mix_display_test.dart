import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));

  group('GasMix.localizedName (issue #5744)', () {
    test('air is a word and reads in the app language', () {
      expect(const GasMix().localizedName(de), 'Luft');
      expect(const GasMix(o2: 20.9).localizedName(de), 'Luft');
      expect(const GasMix().localizedName(en), 'Air');
    });

    test('mix designations keep their international notation', () {
      expect(const GasMix(o2: 32).localizedName(de), 'EAN32');
      expect(const GasMix(o2: 18, he: 45).localizedName(de), 'Tx 18/45');
      expect(const GasMix(o2: 100).localizedName(de), 'O2');
      expect(const GasMix(o2: 12).localizedName(de), '12% O2');
    });

    test('every mix but air reads exactly as GasMix.name', () {
      for (final mix in const [
        GasMix(o2: 32),
        GasMix(o2: 50),
        GasMix(o2: 21, he: 35),
        GasMix(o2: 100),
        GasMix(o2: 10, he: 70),
      ]) {
        expect(mix.localizedName(de), mix.name);
      }
    });
  });
}
