import 'package:drift/drift.dart';
import 'package:submersion/core/database/database.dart';

import 'map_test_seed.dart';

/// The buddy rows of [MapTestSeed].
extension MapTestSeedBuddies on MapTestSeed {
  Future<String> buddy(
    String name, {
    String? suffix,
    bool excluded = false,
    String? diverId,
  }) async {
    final id = nextId('buddy');
    await db
        .into(db.buddies)
        .insert(
          BuddiesCompanion.insert(
            id: id,
            name: name,
            nameSuffix: Value(suffix),
            excludedFromRankings: Value(excluded),
            diverId: Value(diverId),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    return id;
  }

  Future<void> diveBuddy(
    String diveId,
    String buddyId, {
    String role = 'buddy',
  }) => db
      .into(db.diveBuddies)
      .insert(
        DiveBuddiesCompanion.insert(
          id: nextId('link'),
          diveId: diveId,
          buddyId: buddyId,
          role: Value(role),
          createdAt: 0,
        ),
      );
}
