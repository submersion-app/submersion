import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/data_quality/data/services/quality_neighbor_sql.dart';
import 'package:submersion/features/data_quality/domain/quality_thresholds.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_gas_mix_repository.dart';

/// Cheap SQL passes that narrow the full library to per-detector candidate
/// sets before any context is built. A dive absent from a detector's set is
/// one that detector structurally cannot flag (no profile rows, no second
/// source, ...), so retiring its old findings without re-running is correct.
class QualityPrefilters {
  QualityPrefilters();

  AppDatabase get _db => DatabaseService.instance.database;

  Future<Map<String, Set<String>>> candidatesByDetector({DateTime? now}) async {
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;

    Future<Set<String>> ids(
      String sql, [
      List<Variable> vars = const [],
    ]) async {
      final rows = await _db.customSelect(sql, variables: vars).get();
      return {for (final r in rows) r.read<String>('id')};
    }

    // Match QualityContextBuilder, which loads only primary samples: a dive
    // with just non-primary rows yields an empty series, so it structurally
    // cannot flag the profile detectors and must stay out of their candidate
    // sets (or its old findings would never retire).
    final withProfiles = await ids(
      'SELECT d.id AS id FROM dives d WHERE EXISTS '
      '(SELECT 1 FROM dive_profile_series s WHERE s.dive_id = d.id '
      'AND s.is_primary = 1)',
    );
    final withPressures = await ids(
      'SELECT d.id AS id FROM dives d WHERE EXISTS '
      '(SELECT 1 FROM tank_pressure_series t WHERE t.dive_id = d.id)',
    );
    final withTanks = await ids(
      'SELECT d.id AS id FROM dives d WHERE EXISTS '
      '(SELECT 1 FROM dive_tanks t WHERE t.dive_id = d.id)',
    );
    // A tank carrying a real transmitter serial: trimmed, and not blank or
    // all zeros, the values normalizeTransmitterSerial reads as "no
    // transmitter". Without this set the unknown-transmitter check never ran
    // in a library scan, which then retired all of its findings (#2870).
    final withTransmitterSerials = await ids(
      'SELECT d.id AS id FROM dives d WHERE EXISTS '
      '(SELECT 1 FROM dive_tanks t WHERE t.dive_id = d.id '
      "AND LTRIM(TRIM(t.transmitter_serial), '0') <> '')",
    );
    // A serial on a dive with a stored Shearwater Teric download (#5782):
    // only that download's raw bytes can show the serial is reversed, so
    // the scan decompresses no other computer's.
    final withTericSerials = await ids(
      'SELECT d.id AS id FROM dives d WHERE EXISTS '
      '(SELECT 1 FROM dive_tanks t WHERE t.dive_id = d.id '
      "AND LTRIM(TRIM(t.transmitter_serial), '0') <> '') "
      'AND EXISTS (SELECT 1 FROM dive_data_sources s WHERE s.dive_id = d.id '
      'AND s.raw_data IS NOT NULL '
      "AND search_fold(COALESCE(s.computer_model, '') || ' ' || "
      "COALESCE(s.descriptor_product, '')) LIKE '%teric%')",
    );
    // A cylinder whose mix no gas can have, as GasMix.isPossible reads it
    // (#4714), by the launch repair's own query so the two cannot drift.
    final impossibleMixes = await TankGasMixRepository(
      database: _db,
    ).divesWithImpossibleMixes();
    // A cylinder with the new-dive form's starter shape (issue #5798): air,
    // 50 bar at the end, no computer, index or transmitter, beside one a
    // computer may have read. The detector checks the rest against the
    // diver's own defaults.
    final withStarterShape = await ids(
      'SELECT d.id AS id FROM dives d WHERE EXISTS '
      '(SELECT 1 FROM dive_tanks t WHERE t.dive_id = d.id '
      'AND t.computer_id IS NULL '
      'AND t.source_tank_index IS NULL AND t.transmitter_serial IS NULL '
      'AND t.o2_percent = 21 AND t.he_percent = 0 AND t.end_pressure = 50) '
      'AND EXISTS (SELECT 1 FROM dive_tanks c WHERE c.dive_id = d.id '
      'AND (c.computer_id IS NOT NULL OR c.source_tank_index IS NOT NULL '
      'OR c.transmitter_serial IS NOT NULL '
      'OR c.shared_computer_ids IS NOT NULL))',
    );
    final multiSource = await ids(
      'SELECT d.id AS id FROM dives d WHERE '
      '(SELECT COUNT(*) FROM dive_data_sources s WHERE s.dive_id = d.id) >= 2',
    );
    final pairWindow = await ids(qualityPairWindowSql, [
      Variable.withInt(QualityThresholds.neighborWindow.inMilliseconds),
    ]);
    // With fewer than two profiles no dive can share gear with another
    // profile's, so skip the pair join (most libraries have one profile).
    final profileCount =
        (await _db.customSelect('SELECT COUNT(*) AS n FROM divers').getSingle())
            .read<int>('n');
    final sharedGear = profileCount < 2
        ? const <String>{}
        : await ids(qualitySharedGearWindowSql, [
            Variable.withInt(QualityThresholds.neighborWindow.inMilliseconds),
          ]);
    final timeOutliers = await ids(
      'SELECT d.id AS id FROM dives d WHERE '
      'COALESCE(d.entry_time, d.dive_date_time) > ?1 OR '
      'COALESCE(d.entry_time, d.dive_date_time) < ?2',
      [
        Variable.withInt(
          nowMs +
              const Duration(
                days: QualityThresholds.futureGraceDays,
              ).inMilliseconds,
        ),
        Variable.withInt(
          DateTime.utc(
            QualityThresholds.minPlausibleYear,
          ).millisecondsSinceEpoch,
        ),
      ],
    );
    final scalarTempOutliers = await ids(
      'SELECT d.id AS id FROM dives d WHERE d.water_temp IS NOT NULL AND '
      '(d.water_temp < ?1 OR d.water_temp > ?2)',
      [
        const Variable(QualityThresholds.waterTempMinC),
        const Variable(QualityThresholds.waterTempMaxC),
      ],
    );

    return {
      'clock_offset': {...timeOutliers, ...multiSource, ...pairWindow},
      'duplicate': pairWindow,
      'split_pair': pairWindow,
      'sample_gap': withProfiles,
      'depth_spike': withProfiles,
      'impossible_rate': withProfiles,
      'temp_anomaly': {...withProfiles, ...scalarTempOutliers},
      'pressure_anomaly': {...withPressures, ...withTanks},
      'gas_mod': withTanks.intersection(withProfiles),
      'impossible_gas_mix': impossibleMixes,
      'tank_assignment': withPressures,
      'missing_gas_switch': withPressures.intersection(withProfiles),
      'unknown_transmitter': withTransmitterSerials,
      'source_conflict': multiSource,
      'shared_gear_overlap': sharedGear,
      'transmitter_role': withPressures,
      'transmitter_gear_serial_mismatch': withTransmitterSerials,
      'teric_serial_order': withTericSerials,
      'starter_cylinder': withStarterShape,
    };
  }
}
