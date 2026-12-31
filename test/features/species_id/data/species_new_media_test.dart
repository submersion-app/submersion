import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/species_id/data/services/species_new_media.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';

/// Home's hint for new photos and videos not yet checked for species
/// (issue #5127): never a run of its own, only an offer.
void main() {
  late SharedPreferences prefs;
  late SpeciesNewMediaMark mark;
  late List<int> askedAfter;
  late List<int> plannedAfter;
  late Map<String, int> toLookAt;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    mark = SpeciesNewMediaMark(prefs);
    askedAfter = [];
    plannedAfter = [];
    toLookAt = {'d1': 2, 'd2': 0, 'd3': 3};
  });

  Future<SpeciesNewMedia?> find({List<String> dives = const ['d1', 'd2']}) =>
      findNewMedia(
        mark: mark,
        now: () => 5000,
        diveIdsAddedAfter: (after) async {
          askedAfter.add(after);
          return dives;
        },
        plan: (ids, after) async* {
          plannedAfter.add(after);
          // Counted in chunks, the last one whole.
          yield SpeciesBatchPlan(
            dives: [PlannedDive(diveId: ids.first, items: 1, toLookAt: 1)],
          );
          yield SpeciesBatchPlan(
            dives: [
              for (final id in ids)
                if (toLookAt[id]! > 0)
                  PlannedDive(
                    diveId: id,
                    items: toLookAt[id]!,
                    toLookAt: toLookAt[id]!,
                  ),
            ],
          );
        },
      );

  test('the first time, only notes the moment: what was there is not '
      'new', () async {
    expect(await find(), isNull);
    expect(mark.read(), 5000);
    expect(askedAfter, isEmpty);
  });

  test('media added since, with something to look at, is offered', () async {
    await mark.write(1000);

    final hint = await find(dives: ['d1', 'd2', 'd3']);

    expect(askedAfter, [1000]);
    // Counted from the same moment: only what was added since is new.
    expect(plannedAfter, [1000]);
    expect(hint!.diveIds, ['d1', 'd3']);
    expect(hint.items, 5);
  });

  test('nothing added since, no hint', () async {
    await mark.write(1000);

    expect(await find(dives: const []), isNull);
  });

  test('media added but already looked at, no hint', () async {
    await mark.write(1000);
    toLookAt = {'d2': 0};

    expect(await find(dives: ['d2']), isNull);
  });

  test('dismissing moves the moment on', () async {
    await mark.write(1000);

    await mark.dismiss(now: () => 7000);

    expect(mark.read(), 7000);
  });

  test('a moment that is not a number reads as none', () async {
    await prefs.setString(SpeciesNewMediaMark.key, 'soon');

    expect(mark.read(), isNull);
  });
}
