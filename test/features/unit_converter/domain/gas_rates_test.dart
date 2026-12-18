import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/unit_converter/domain/cylinder_conversion.dart';
import 'package:submersion/features/unit_converter/domain/gas_rates.dart';

void main() {
  test('a buddy 25 psi/min on an AL80 in every unit', () {
    final r = gasRatesFrom(
      GasRateField.sacPsi,
      25,
      litersPerBar: litersPerBar(11.1, 206.843),
    );
    expect(r.sacPsiPerMin, closeTo(25, 1e-9));
    expect(r.sacBarPerMin, closeTo(1.724, 0.001));
    expect(r.rmvLitersPerMin, closeTo(18.26, 0.01));
    expect(r.rmvCuftPerMin, closeTo(0.645, 0.001));
  });

  test('an RMV on a Steel 12 gives its SAC', () {
    final s = gasRatesFrom(GasRateField.rmvLiters, 18, litersPerBar: 12.0);
    expect(s.sacBarPerMin, closeTo(1.5, 1e-9));
  });

  test('every field round-trips', () {
    final r = gasRatesFrom(GasRateField.rmvCuft, 0.6, litersPerBar: 10.6);
    for (final f in GasRateField.values) {
      final again = gasRatesFrom(f, r.valueOf(f), litersPerBar: 10.6);
      for (final g in GasRateField.values) {
        expect(again.valueOf(g), closeTo(r.valueOf(g), 1e-9), reason: '$f $g');
      }
    }
  });

  test('each pair converts on its own without a cylinder', () {
    final sac = gasRatesFrom(GasRateField.sacBar, 2, litersPerBar: double.nan);
    expect(sac.sacPsiPerMin, closeTo(29.01, 0.01));
    expect(sac.rmvLitersPerMin.isNaN, isTrue);

    final rmv = gasRatesFrom(
      GasRateField.rmvCuft,
      0.6,
      litersPerBar: double.nan,
    );
    expect(rmv.rmvLitersPerMin, closeTo(16.99, 0.01));
    expect(rmv.sacBarPerMin.isNaN, isTrue);
  });
}
