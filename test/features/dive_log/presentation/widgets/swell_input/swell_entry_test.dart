import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/swell_input/swell_entry.dart';

/// A dive's swell as the editor holds it (issue #5197).
void main() {
  final bare = Dive(id: 'd', dateTime: DateTime.utc(2026, 1, 1));
  final medium = SwellBand.medium.range;

  test('of reads a height, a range, or nothing', () {
    expect(
      StoredSwell.of(bare.copyWith(swellHeight: 0.8)),
      const StoredSwell(meters: 0.8),
    );
    expect(
      StoredSwell.of(
        bare.copyWith(swellMinMeters: medium.minM, swellMaxMeters: medium.maxM),
      ),
      StoredSwell(range: medium),
    );
    expect(StoredSwell.of(bare), StoredSwell.none);
    expect(StoredSwell.none.isEmpty, isTrue);
  });

  test('a height beside a range reads as the height', () {
    expect(
      StoredSwell.of(bare.copyWith(swellHeight: 0.8, swellMinMeters: 0.5)),
      const StoredSwell(meters: 0.8),
    );
  });

  test('the mode a dive opens in, and the one to remember', () {
    expect(const StoredSwell(meters: 0.8).naturalMode, SwellInputMode.precise);
    expect(StoredSwell(range: medium).naturalMode, SwellInputMode.range);
    expect(StoredSwell.none.naturalMode, isNull);
    expect(
      const StoredSwell(meters: 0.8).modeToRemember,
      SwellInputMode.precise,
    );
    expect(StoredSwell(range: medium).modeToRemember, SwellInputMode.range);
    expect(StoredSwell.none.modeToRemember, isNull);
  });

  test('write puts one shape on the dive', () {
    final ranged = StoredSwell(
      range: medium,
    ).writeTo(bare.copyWith(swellHeight: 0.8));
    expect(ranged.swellHeight, isNull);
    expect(ranged.swellRange, medium);

    final measured = const StoredSwell(meters: 0.3).writeTo(ranged);
    expect(measured.swellHeight, 0.3);
    expect(measured.swellRange, isNull);

    final cleared = StoredSwell.none.writeTo(measured);
    expect(cleared.swellHeight, isNull);
    expect(cleared.swellRange, isNull);
  });
}
