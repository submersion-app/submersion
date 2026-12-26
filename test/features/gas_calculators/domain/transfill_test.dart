import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/blending/transfill.dart';
import 'package:submersion/features/gas_calculators/domain/blending/equation_of_state.dart';

void main() {
  const air = GasMix(o2: 21);
  const tx1845 = GasMix(o2: 18, he: 45);

  TransfillResult transfill({
    double storageL = 50,
    double storageBar = 200,
    GasMix storage = tx1845,
    double receiverL = 12,
    double receiverBar = 50,
    GasMix receiver = air,
    double? increase,
    BlendGasModel model = BlendGasModel.ideal,
  }) => computeTransfill(
    TransfillInputs(
      storageLiters: storageL,
      storagePressureBar: storageBar,
      storageMix: storage,
      receiverLiters: receiverL,
      receiverPressureBar: receiverBar,
      receiverMix: receiver,
      increaseBar: increase,
      model: model,
    ),
  );

  Matcher throwsTransfill(TransfillError error) =>
      throwsA(isA<TransfillException>().having((e) => e.error, 'error', error));

  test('equalizes to the shared pressure and blends the receiver', () {
    final result = transfill();
    const shared = (50 * 200 + 12 * 50) / 62;
    expect(result.storageEndBar, closeTo(shared, 1e-6));
    expect(result.receiverEndBar, closeTo(shared, 1e-6));
    expect(
      result.receiverMix.o2,
      closeTo((50 * 21 + (shared - 50) * 18) / shared, 1e-6),
    );
    expect(result.receiverMix.he, closeTo((shared - 50) * 45 / shared, 1e-6));
    expect(result.increaseReached, isTrue);
  });

  test('fills by a chosen increase', () {
    final result = transfill(increase: 50);
    expect(result.receiverEndBar, closeTo(100, 1e-6));
    expect(result.storageEndBar, closeTo(200 - 50 * 12 / 50, 1e-6));
    expect(result.receiverMix.he, closeTo(22.5, 1e-6));
    expect(result.increaseReached, isTrue);
  });

  test('reports the highest pressure when the increase is out of reach', () {
    final result = transfill(increase: 140);
    expect(result.increaseReached, isFalse);
    expect(result.receiverEndBar, closeTo((50 * 200 + 12 * 50) / 62, 1e-6));
  });

  test('an empty receiver takes on the storage mix', () {
    final result = transfill(receiverBar: 0, receiver: const GasMix(o2: 0));
    expect(result.receiverMix.o2, closeTo(18, 1e-9));
    expect(result.receiverMix.he, closeTo(45, 1e-9));
  });

  // Gas is moved, never made: whatever the equation of state, each component
  // that left the storage cylinder is in the receiver.
  for (final model in BlendGasModel.values) {
    for (final (storageL, receiverL) in [
      (50.0, 12.0),
      (50.0, 0.5),
      (3.0, 20.0),
    ]) {
      test('conserves the gas (${model.name}, $storageL to $receiverL)', () {
        final r = transfill(
          storageL: storageL,
          receiverL: receiverL,
          storageBar: 300,
          model: model,
        );
        final kelvin = celsiusToKelvin(kReferenceTempC);
        double mol(double litres, double bar, GasMix mix) =>
            litres * molarDensity(model, bar, mix, kelvin);
        final before = mol(storageL, 300, tx1845) + mol(receiverL, 50, air);
        final after =
            mol(storageL, r.storageEndBar, tx1845) +
            mol(receiverL, r.receiverEndBar, r.receiverMix);
        expect(after, closeTo(before, before * 1e-5));
        final helium =
            mol(storageL, r.storageEndBar, tx1845) * 0.45 +
            mol(receiverL, r.receiverEndBar, r.receiverMix) *
                r.receiverMix.he /
                100;
        expect(
          helium,
          closeTo(mol(storageL, 300, tx1845) * 0.45, before * 1e-5),
        );
        expect(r.receiverEndBar, closeTo(r.storageEndBar, 0.01));
      });
    }
  }

  test('refuses input that describes no transfer', () {
    expect(
      () => transfill(receiverBar: 200),
      throwsTransfill(TransfillError.storageNotHigher),
    );
    expect(
      () => transfill(storageL: 0),
      throwsTransfill(TransfillError.volumeRequired),
    );
    expect(
      () => transfill(receiverL: 0),
      throwsTransfill(TransfillError.volumeRequired),
    );
    expect(
      () => transfill(increase: 0),
      throwsTransfill(TransfillError.increaseRequired),
    );
    expect(
      () => transfill(storage: const GasMix(o2: 80, he: 45)),
      throwsTransfill(TransfillError.invalidMix),
    );
    expect(
      () => transfill(storage: const GasMix(o2: 0)),
      throwsTransfill(TransfillError.implausibleMix),
    );
  });

  test('rejects a pressure no gauge can show', () {
    for (final bar in [-1.0, double.nan, double.infinity]) {
      expect(() => transfill(storageBar: bar), throwsArgumentError);
      expect(() => transfill(receiverBar: bar), throwsArgumentError);
    }
  });
}
