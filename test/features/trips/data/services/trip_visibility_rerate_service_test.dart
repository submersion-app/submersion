import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/features/trips/data/services/trip_visibility_rerate_service.dart';

import '../../../../helpers/test_database.dart';

/// Reading and writing a trip's re-ratings (issue #5543): the active
/// profile's own dives on the trip and on side trips that inherit its
/// scale, never another diver's.
void main() {
  late AppDatabase db;
  late TripVisibilityReRateService service;
  const diver = VisibilityScales.uniform(VisibilityScale.coldWater);

  setUp(() async {
    db = await setUpTestDatabase();
    service = TripVisibilityReRateService();
  });
  tearDown(tearDownTestDatabase);

  Future<void> trip(String id, {String? parent, String? scale}) =>
      db.customStatement(
        'INSERT INTO trips (id, name, start_date, end_date, parent_trip_id, '
        'visibility_scale, created_at, updated_at) '
        'VALUES (?, ?, 0, 0, ?, ?, 0, 0)',
        [id, id, parent, scale],
      );

  Future<void> diverRow(String id) => db.customStatement(
    'INSERT INTO divers (id, name, created_at, updated_at) '
    'VALUES (?, ?, 0, 0)',
    [id, id],
  );

  Future<void> dive(
    String id,
    String tripId, {
    String? diverId = 'me',
    double? min = 6,
    double? max = 12,
    double? meters,
  }) => db.customStatement(
    'INSERT INTO dives (id, dive_date_time, trip_id, diver_id, '
    'visibility_meters, visibility_min_meters, visibility_max_meters, '
    'created_at, updated_at) VALUES (?, 0, ?, ?, ?, ?, ?, 0, 0)',
    [id, tripId, diverId, meters, min, max],
  );

  Future<List<String>> candidateIds({String? activeDiverId = 'me'}) async {
    final moves = await service.candidates(
      tripId: 'red',
      activeDiverId: activeDiverId,
      diverScales: diver,
      oldTripScale: null,
      newTripScale: VisibilityScale.tropical,
    );
    return moves.map((m) => m.diveId).toList()..sort();
  }

  setUp(() async {
    await diverRow('me');
    await diverRow('buddy');
    await trip('red', scale: 'tropical');
  });

  test('the active profile\'s chip-rated dives on the trip', () async {
    await dive('mine', 'red');
    await dive('typed', 'red', min: 7, max: 11);
    await dive('measured', 'red', min: null, max: null, meters: 10);
    expect(await candidateIds(), ['mine']);
  });

  test('another profile\'s dive on a shared trip is never offered', () async {
    await dive('mine', 'red');
    await dive('theirs', 'red', diverId: 'buddy');
    expect(await candidateIds(), ['mine']);
  });

  test('an unowned dive counts as the active profile\'s', () async {
    await dive('old', 'red', diverId: null);
    expect(await candidateIds(), ['old']);
  });

  test('side trips that inherit are in; one with its own is out', () async {
    await trip('dahab', parent: 'red');
    await trip('lake', parent: 'red', scale: 'coldWater');
    await dive('inherits', 'dahab');
    await dive('own', 'lake');
    expect(await candidateIds(), ['inherits']);
  });

  test('apply writes the new range and marks each dive changed', () async {
    await dive('mine', 'red');
    final moves = await service.candidates(
      tripId: 'red',
      activeDiverId: 'me',
      diverScales: diver,
      oldTripScale: null,
      newTripScale: VisibilityScale.tropical,
    );
    await service.apply(moves);
    final row = await db
        .customSelect(
          'SELECT visibility_min_meters, visibility_max_meters, updated_at '
          "FROM dives WHERE id = 'mine'",
        )
        .getSingle();
    expect(row.read<double>('visibility_min_meters'), 15);
    expect(row.read<double>('visibility_max_meters'), 30);
    expect(row.read<int>('updated_at'), greaterThan(0));
  });

  test('apply is one change log operation, however many ranges', () async {
    // Good and Moderate on cold water: two new ranges, two writes.
    await dive('good', 'red');
    await dive('moderate', 'red', min: 2, max: 6);
    final moves = await service.candidates(
      tripId: 'red',
      activeDiverId: 'me',
      diverScales: diver,
      oldTripScale: null,
      newTripScale: VisibilityScale.tropical,
    );
    expect(moves.map((m) => m.to).toSet(), hasLength(2));
    await service.apply(moves);
    final operations = await db.select(db.changeLogOperations).get();
    expect(operations.map((o) => o.label), [ChangeLogLabels.visibilityReRate]);
  });
}
