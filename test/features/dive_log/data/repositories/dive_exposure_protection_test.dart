import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// Issue #5144: the exposure protection worn rides on the Dive entity, so it
/// round-trips through both row mappers, an update can change or clear it,
/// and an unknown stored value reads as not recorded.
void main() {
  late DiveRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  domain.Dive makeDive({String id = '', ExposureProtection? protection}) =>
      domain.Dive(
        id: id,
        dateTime: DateTime.utc(2026, 11, 27, 10),
        exposureProtection: protection,
      );

  test('every value round-trips through createDive and getDiveById', () async {
    for (final protection in ExposureProtection.values) {
      final created = await repository.createDive(
        makeDive(protection: protection),
      );
      final loaded = await repository.getDiveById(created.id);
      expect(loaded!.exposureProtection, protection, reason: protection.name);
    }
  });

  test('getAllDives carries it', () async {
    await repository.createDive(
      makeDive(protection: ExposureProtection.semiDry),
    );
    expect(
      (await repository.getAllDives()).single.exposureProtection,
      ExposureProtection.semiDry,
    );
  });

  test('updateDive changes it and clears it', () async {
    final created = await repository.createDive(
      makeDive(protection: ExposureProtection.wetsuit),
    );
    await repository.updateDive(
      created.copyWith(exposureProtection: ExposureProtection.drysuit),
    );
    expect(
      (await repository.getDiveById(created.id))!.exposureProtection,
      ExposureProtection.drysuit,
    );

    final changed = (await repository.getDiveById(created.id))!;
    await repository.updateDive(
      changed.copyWith(clearExposureProtection: true),
    );
    expect(
      (await repository.getDiveById(created.id))!.exposureProtection,
      isNull,
    );
  });

  test('copyWith keeps the value unless told otherwise', () {
    final dive = makeDive(protection: ExposureProtection.shorty);
    expect(dive.copyWith().exposureProtection, ExposureProtection.shorty);
    expect(
      dive.copyWith(clearExposureProtection: true).exposureProtection,
      isNull,
    );
    expect(dive, isNot(makeDive(protection: ExposureProtection.none)));
  });
}
