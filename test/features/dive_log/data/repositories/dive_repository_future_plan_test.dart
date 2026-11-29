import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_text_suggestion_field.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_weight.dart';

import '../../../../helpers/test_database.dart';

/// A plan can be dated as far ahead as the dive it is for (issue #5166), so
/// the reads that want the diver's newest dive must not take next month's
/// plan for it.
void main() {
  const diverId = 'diver-1';
  late DiveRepository repository;

  final logged = DateTime.utc(2026, 5, 1, 9);
  final nextMonth = DateTime.utc(2026, 7, 1, 9);

  setUp(() async {
    await setUpTestDatabase();
    repository = DiveRepository();
    await DatabaseService.instance.database.customStatement(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('$diverId', 'Diver', 1000, 1000)",
    );
  });

  tearDown(tearDownTestDatabase);

  Future<Dive> logDive({
    DateTime? at,
    int? number,
    String? boat,
    List<DiveWeight> weights = const [],
  }) => repository.createDive(
    Dive(
      id: '',
      diverId: diverId,
      dateTime: at ?? logged,
      entryTime: at ?? logged,
      diveNumber: number,
      boatName: boat,
      weights: weights,
    ),
  );

  Future<Dive> planDive({String? boat, List<DiveWeight> weights = const []}) =>
      repository.createPlannedDive(
        Dive(
          id: '',
          diverId: diverId,
          dateTime: nextMonth,
          entryTime: nextMonth,
          boatName: boat,
          weights: weights,
        ),
      );

  DiveWeight weight(WeightType type) =>
      DiveWeight(id: '', diveId: '', weightType: type, amountKg: 4);

  test('summaries of logged dives leave a plan out', () async {
    final dive = await logDive();
    await planDive();

    final all = await repository.getDiveSummaries(diverId: diverId);
    final loggedOnly = await repository.getDiveSummaries(
      diverId: diverId,
      loggedOnly: true,
    );

    expect(all, hasLength(2));
    expect(loggedOnly.map((s) => s.id), [dive.id]);
  });

  test('the newest dive date is not a plan\'s', () async {
    await logDive();
    await planDive();

    expect(
      await repository.getNewestDiveDateTime(diverId: diverId),
      DateTime.utc(2026, 5, 1, 9),
    );
  });

  test('the newest dive starts are dives that happened', () async {
    final dive = await logDive();
    await planDive();

    final starts = await repository.getNewestDiveStarts(
      diverId: diverId,
      limit: 5,
    );

    expect(starts.map((s) => s.id), [dive.id]);
  });

  test('the latest weight type is a logged dive\'s, not a plan\'s', () async {
    await logDive(weights: [weight(WeightType.integrated)]);
    await planDive(weights: [weight(WeightType.belt)]);

    expect(await repository.latestWeightType(diverId), WeightType.integrated);
  });

  test('the latest weight type falls back to a plan\'s', () async {
    await planDive(weights: [weight(WeightType.belt)]);

    expect(await repository.latestWeightType(diverId), WeightType.belt);
  });

  test('suggestions rank a logged dive\'s value above a plan\'s', () async {
    await logDive(boat: 'Logged boat');
    await planDive(boat: 'Planned boat');

    expect(
      await repository.getRecentTextValues(
        DiveTextSuggestionField.boatName,
        diverId: diverId,
      ),
      ['Logged boat', 'Planned boat'],
    );
  });

  test('numbering info leaves a plan out and sees the gap past it', () async {
    await logDive(at: DateTime.utc(2026, 5, 1, 9), number: 1);
    final plan = await repository.createPlannedDive(
      Dive(
        id: '',
        diverId: diverId,
        dateTime: DateTime.utc(2026, 5, 2, 9),
        entryTime: DateTime.utc(2026, 5, 2, 9),
      ),
    );
    await logDive(at: DateTime.utc(2026, 5, 3, 9), number: 3);

    final info = await repository.getDiveNumberingInfo(diverId: diverId);

    expect(info.dives.map((d) => d.diveId), isNot(contains(plan.id)));
    expect(info.hasUnnumbered, isFalse);
    expect(info.gaps, hasLength(1));
    expect(info.gaps.single.missingStart, 2);
  });

  test('numbering info leaves a draft out, as renumbering does', () async {
    await logDive(at: DateTime.utc(2026, 5, 1, 9), number: 1);
    final draft = await repository.createDive(
      Dive(
        id: '',
        diverId: diverId,
        dateTime: DateTime.utc(2026, 5, 2, 9),
        entryTime: DateTime.utc(2026, 5, 2, 9),
        isDraft: true,
      ),
    );

    final info = await repository.getDiveNumberingInfo(diverId: diverId);

    expect(info.dives.map((d) => d.diveId), isNot(contains(draft.id)));
    expect(info.hasUnnumbered, isFalse);
  });
}
