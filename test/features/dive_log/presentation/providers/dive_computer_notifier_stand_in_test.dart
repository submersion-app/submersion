import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';

import '../../../../helpers/test_database.dart';

/// Where a computer's page edits nothing in place, the sidemount stand-in
/// card writes through the notifier at once (issue #5484), and the computer
/// reads back with the new setting.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
  });
  tearDown(tearDownTestDatabase);

  test(
    'setSidemountStandIn writes the setting and refreshes the computer',
    () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion(
              id: const Value('c1'),
              name: const Value('G2 HUD'),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        (await container.read(
          diveComputerByIdProvider('c1').future,
        ))!.standInSetting,
        isNull,
      );

      await container
          .read(diveComputerNotifierProvider.notifier)
          .setSidemountStandIn('c1', enabled: true, realSlot: 1, leftSlot: 0);

      expect(
        (await container.read(
          diveComputerByIdProvider('c1').future,
        ))!.standInSetting,
        (realSlot: 1, leftSlot: 0),
      );
    },
  );
}
