import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/trip_site_wish_identity.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/trip_site_wish_deletions.dart';

/// Which wishes a peer's tombstones remove, by the wish rather than the id.
void main() {
  String at(int time) => Hlc(time, 0, 'device').toString();
  final shared = tripSiteWishId('trip', 'reef');

  TripSiteWishRow held(String id, {int? clock}) => TripSiteWishRow(
    id: id,
    tripId: 'trip',
    siteId: 'reef',
    createdAt: 0,
    updatedAt: 0,
    hlc: clock == null ? null : at(clock),
  );

  SyncDeletion deleted(String id, {int? clock}) =>
      SyncDeletion(id: id, deletedAt: 1, hlc: clock == null ? null : at(clock));

  Map<String, String?> judge(
    List<SyncDeletion> deletions, {
    List<TripSiteWishRow> rows = const [],
    Set<String> pending = const {},
    Set<String> contradicted = const {},
    Map<String, String> replaced = const {},
  }) => {
    for (final d in wishDeletionsByPair(
      deletions,
      held: rows,
      pending: pending,
      contradicted: contradicted,
      replaced: replaced,
    ))
      d.id: d.hlc,
  };

  test('the shared id is frozen', () {
    // Changing it would fork every wish in a synced fleet.
    expect(shared, tripSiteWishId('trip', 'reef'));
    expect(shared, isNot(tripSiteWishId('trip', 'wall')));
    expect(shared, '69544422-8094-5648-b800-446e9f550876');
  });

  test('a removal of the shared id takes a copy under another id', () {
    expect(judge([deleted(shared, clock: 5)], rows: [held('w', clock: 4)]), {
      'w': at(5),
      shared: at(5),
    });
  });

  group('a removal of an id another copy replaced here', () {
    final replaced = {'gone': shared};

    test('takes the wish that replaced it', () {
      expect(
        judge(
          [deleted('gone', clock: 5)],
          rows: [held('w', clock: 4)],
          replaced: replaced,
        ),
        {'gone': at(5), 'w': at(5), shared: at(5)},
      );
    });

    test('leaves a wish changed after it, and is still passed on', () {
      expect(
        judge(
          [deleted('gone', clock: 5)],
          rows: [held('w', clock: 6)],
          replaced: replaced,
        ),
        {'gone': at(5)},
      );
    });

    test('takes nothing without two clocks to compare', () {
      expect(
        judge(
          [deleted('gone')],
          rows: [held('w', clock: 4)],
          replaced: replaced,
        ),
        {'gone': null},
      );
      expect(
        judge(
          [deleted('gone', clock: 5)],
          rows: [held('w')],
          replaced: replaced,
        ),
        {'gone': at(5)},
      );
    });

    test('is passed on alone once the wish is gone', () {
      expect(judge([deleted('gone', clock: 5)], replaced: replaced), {
        'gone': at(5),
      });
    });
  });

  test("an older version's removal is logged under the shared id too", () {
    expect(judge([deleted('w', clock: 5)], rows: [held('w', clock: 4)]), {
      'w': at(5),
      shared: at(5),
    });
  });

  test('a wish changed after the removal stays, under either id', () {
    expect(
      judge(
        [deleted('w', clock: 5), deleted(shared, clock: 6)],
        rows: [held('w', clock: 7)],
      ),
      isEmpty,
    );
  });

  test('the later of two removals counts, whichever comes first', () {
    for (final order in [
      [deleted('w', clock: 5), deleted(shared, clock: 6)],
      [deleted(shared, clock: 6), deleted('w', clock: 5)],
    ]) {
      expect(judge(order, rows: [held('w', clock: 4)]), {
        'w': at(6),
        shared: at(6),
      });
    }
  });

  test('a pending wish is judged by its clock', () {
    expect(
      judge(
        [deleted(shared, clock: 5)],
        rows: [held('w', clock: 4)],
        pending: {'w'},
      ),
      {'w': at(5), shared: at(5)},
    );
  });

  test('without two clocks a pending wish stays, another is as it came', () {
    final rows = [held('w')];
    expect(
      judge([deleted('w', clock: 5)], rows: rows, pending: {'w'}),
      isEmpty,
    );
    expect(judge([deleted('w', clock: 5)], rows: rows), {'w': at(5)});
    expect(judge([deleted('w')], rows: [held('w', clock: 4)]), {'w': null});
  });

  test('a wish not held, or sent live beside it, is answered as it came', () {
    expect(judge([deleted('x', clock: 5)], rows: [held('w', clock: 4)]), {
      'x': at(5),
    });
    expect(
      judge(
        [deleted('w', clock: 5)],
        rows: [held('w', clock: 4)],
        contradicted: {'w'},
      ),
      {'w': at(5)},
    );
  });

  test('a record names the shared id only when it has another', () {
    Map<String, dynamic> record(String id) => {
      'id': id,
      'tripId': 'trip',
      'siteId': 'reef',
    };
    expect(sharedIdOfOtherWish(record('w')), shared);
    expect(sharedIdOfOtherWish(record(shared)), isNull);
    expect(sharedIdOfOtherWish({'id': 'w'}), isNull);
  });
}
