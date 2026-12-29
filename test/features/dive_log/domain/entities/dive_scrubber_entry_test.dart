import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_scrubber_entry.dart';

void main() {
  group('gas class', () {
    // The dive's gas class from its bottom gas (issue #5510), as the
    // repository reads it with diveGasClassSql.
    test('follows the dive gas class', () {
      expect(DiveScrubberGas.ofClass(null), isNull);
      expect(DiveScrubberGas.ofClass(DiveGasClass.air), DiveScrubberGas.air);
      expect(
        DiveScrubberGas.ofClass(DiveGasClass.nitrox),
        DiveScrubberGas.nitrox,
      );
      expect(
        DiveScrubberGas.ofClass(DiveGasClass.trimix),
        DiveScrubberGas.trimix,
      );
    });

    test('classes rank air, nitrox, trimix', () {
      expect(DiveScrubberGas.values, [
        DiveScrubberGas.air,
        DiveScrubberGas.nitrox,
        DiveScrubberGas.trimix,
      ]);
    });
  });

  test('an entry defaults to no gas and its gas takes part in equality', () {
    const plain = DiveScrubberEntry(id: 'a', sortTimestamp: 0);
    expect(plain.gas, isNull);
    expect(
      plain,
      isNot(
        const DiveScrubberEntry(
          id: 'a',
          sortTimestamp: 0,
          gas: DiveScrubberGas.nitrox,
        ),
      ),
    );
  });

  group('copyWith', () {
    const full = DiveScrubberEntry(
      id: 'a',
      sortTimestamp: 1,
      tripId: 't',
      tripName: 'Trip',
      diveNumber: 7,
      siteName: 'Reef',
      maxDepth: 18.5,
      bottomTime: Duration(minutes: 40),
      rating: 3,
      isFavorite: true,
      gas: DiveScrubberGas.nitrox,
    );

    test('with no arguments is an equal copy', () {
      expect(full.copyWith(), full);
    });

    test('replaces every field', () {
      const other = DiveScrubberEntry(
        id: 'b',
        sortTimestamp: 2,
        tripId: 'u',
        tripName: 'Other',
        diveNumber: 8,
        siteName: 'Wall',
        maxDepth: 30,
        bottomTime: Duration(minutes: 50),
        rating: 5,
        gas: DiveScrubberGas.trimix,
      );
      expect(
        full.copyWith(
          id: 'b',
          sortTimestamp: 2,
          tripId: 'u',
          tripName: 'Other',
          diveNumber: 8,
          siteName: 'Wall',
          maxDepth: 30,
          bottomTime: const Duration(minutes: 50),
          rating: 5,
          isFavorite: false,
          gas: DiveScrubberGas.trimix,
        ),
        other,
      );
    });
  });
}
