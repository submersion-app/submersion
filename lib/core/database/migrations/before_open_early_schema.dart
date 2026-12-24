part of 'app_database_migrations.dart';

/// The full pass's backstops for the oldest schema-version collisions,
/// split out of before_open.dart to keep it under the migration file size
/// limit (issue #6133).
extension BeforeOpenEarlySchema on AppDatabase {
  Future<void> _assertEarlySchemaBackstops() async {
    // Built-in dive types are reference data: identical on every device and
    // undeletable through DiveTypeRepository. Nothing else restores them --
    // the seed runs only in onCreate and the one-shot v93 step -- yet a
    // replace-adopt clears dive_types and refills from a payload that omits
    // built-ins, and a library copied from an already-empty device carries
    // the hole with it. Re-assert on a full pass, mirroring the built-in
    // species seed. INSERT OR IGNORE is idempotent, and the stable slug ids
    // are exactly what dive_dive_types references, so orphaned junction
    // rows resolve again.
    final diveTypesTable = await customSelect(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='dive_types'",
    ).get();
    if (diveTypesTable.isNotEmpty) {
      await customStatement(kSeedBuiltInDiveTypesSql);
    }

    // Backstop for schema-version collisions (issue #395; same disease
    // as the v77/v82/v83 sync-branch incidents): a parallel branch build
    // that claims the same schema version can advance user_version past
    // the v99 block without creating its objects, and no later migration
    // would ever repair that. The ALTER is PRAGMA-guarded, so re-assert
    // the v99 object on a full pass. (buddy_roles was also created here
    // historically; v147 dropped it, so it must NOT be re-created below
    // -- doing so would resurrect the dropped table on each full pass.)
    final certCols = await customSelect(
      "PRAGMA table_info('certifications')",
    ).get();
    final hasInstructorId = certCols.any(
      (c) => c.read<String>('name') == 'instructor_id',
    );
    if (certCols.isNotEmpty && !hasInstructorId) {
      await customStatement(
        'ALTER TABLE certifications ADD COLUMN instructor_id TEXT '
        'REFERENCES buddies (id) ON DELETE SET NULL',
      );
    }

    // v100 backstop: re-assert the dive plan tables (same collision
    // disease; createTable is idempotent). Their indexes
    // (idx_dive_plan_tanks_plan_id / idx_dive_plan_segments_plan_id) are
    // in the canonical performance-index set and created by
    // ensurePerformanceIndexes, which before_open.dart calls after this,
    // so they are not re-declared here.
    await Migrator(this).createTable(divePlans);
    await Migrator(this).createTable(divePlanTanks);
    await Migrator(this).createTable(divePlanSegments);

    // v244 backstop: re-assert the DPV mission tables. A database that
    // arrives by restore or sync-adopt never runs onUpgrade.
    await _assertDivePlanMissionSchema();

    // v103 and v272 backstops: the dive role vocabulary and
    // dives.diver_role, then the role junctions (issue #1221).
    await _assertDiveRoleVocabularySchema();
    await _assertDiveRoleLinkSchema();

    // v104 backstop: weight prediction tables + columns (same collision
    // disease; all DDL idempotent). Indexes for the new tables are in the
    // canonical performance-index set, as above.
    await Migrator(this).createTable(diverWeightEntries);
    await Migrator(this).createTable(divePlanEquipment);
    Future<void> addColumnIfMissing(
      String table,
      String column,
      String type,
    ) async {
      final cols = await customSelect("PRAGMA table_info('$table')").get();
      final has = cols.any((c) => c.read<String>('name') == column);
      if (cols.isNotEmpty && !has) {
        await customStatement('ALTER TABLE $table ADD COLUMN $column $type');
      }
    }

    await addColumnIfMissing('dives', 'weighting_feedback', 'TEXT');
    await addColumnIfMissing('dives', 'weighting_feedback_kg', 'REAL');
    await addColumnIfMissing('equipment', 'buoyancy_kg', 'REAL');
    await addColumnIfMissing('equipment', 'weight_kg', 'REAL');
    await addColumnIfMissing('dive_plans', 'planned_weight_kg', 'REAL');
    await addColumnIfMissing('dive_plans', 'planned_weight_placement', 'TEXT');

    // v105 backstop: heading column on dive_profiles.
    final profilesCols = await customSelect(
      "PRAGMA table_info('dive_profiles')",
    ).get();
    final hasHeadingCol = profilesCols.any(
      (c) => c.read<String>('name') == 'heading',
    );
    if (profilesCols.isNotEmpty && !hasHeadingCol) {
      await customStatement(
        'ALTER TABLE dive_profiles ADD COLUMN heading REAL',
      );
    }
  }
}
