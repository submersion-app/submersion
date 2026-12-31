import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// SQL: whether registry key [key] is the one that names the transmitter on
/// tank [tank] of dive [dive] (aliases of `transmitters`, `dive_tanks` and
/// `dives`): what the gear a tank's serial adds to a dive, and to an item's
/// exposure, are counted by.
///
/// Its item is the one `TransmitterGearLinker` puts on the dive. Several keys
/// can hold one canonical serial (issue #3367), and only the one
/// `Transmitter.forSerial` picks counts, or the dive would be on two items
/// for one transmitter; `dive_gear_usage_sql_test.dart` holds the two orders
/// together. Only the dive's own diver's keys, and those that name none,
/// which come last. A blank or all-zero serial names no transmitter.
String transmitterKeyOfTankSql({
  required String key,
  required String tank,
  required String dive,
}) =>
    '''
$key.id = (
      SELECT pick.id FROM ($_rankedKeysSql) pick
      WHERE pick.serial
          = ${canonicalTransmitterSerialSql('$tank.transmitter_serial')}
        AND pick.serial <> ''
        AND (pick.diver_id IS NULL OR $dive.diver_id IS NULL
          OR pick.diver_id = $dive.diver_id)
      ORDER BY pick.diver_id IS NULL AND $dive.diver_id IS NOT NULL,
        pick.place, pick.updated_at DESC, pick.id DESC
      LIMIT 1)''';

/// Every key with an item, its canonical serial, and its `place` in the order
/// of `Transmitter.byPreference`, first to last. LIMIT keeps SQLite from
/// folding it into the query around it, so the few keys are read once and
/// not once for every tank in the log.
final String _rankedKeysSql =
    '''
SELECT k.id, k.diver_id, k.updated_at,
          ${canonicalTransmitterSerialSql('k.transmitter_serial')} AS serial,
          CASE
            WHEN EXISTS (
              SELECT 1 FROM cylinder_config_items ki
              JOIN cylinder_configs kc ON kc.id = ki.config_id
              WHERE ki.transmitter_equipment_id = k.transmitter_equipment_id
                AND kc.diver_id IS k.diver_id
            ) THEN 0
            WHEN NOT k.is_configured THEN 3
            WHEN k.on_rental_cylinders OR k.equipment_id IS NOT NULL
              OR COALESCE(k.volume_l, 0) > 0 THEN 1
            ELSE 2
          END AS place
        FROM transmitters k
        WHERE k.transmitter_equipment_id IS NOT NULL
        LIMIT -1''';
