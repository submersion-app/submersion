part of '../app_database_migrations.dart';

/// diver_settings columns for the gas model, cylinder pressures and how gas
/// consumption is shown, split out of diver_migrations.dart to keep it under
/// the migration file size limit (issue #6133).
extension DiverGasSettingsMigrations on AppDatabase {
  /// Raw O2 cell output columns on dive_profiles (issue #810). PRAGMA-guarded
  /// so a healthy database no-ops and a partial schema does not throw.
  /// Add `diver_settings.gas_model` if it is missing (v155, issue #828).
  Future<void> _assertGasModelColumn() async {
    final cols = await customSelect(
      "PRAGMA table_info('diver_settings')",
    ).get();
    if (cols.isEmpty) return;
    final names = cols.map((c) => c.read<String>('name')).toSet();
    if (!names.contains('gas_model')) {
      await customStatement(
        "ALTER TABLE diver_settings ADD COLUMN gas_model TEXT NOT NULL "
        "DEFAULT 'real'",
      );
    }
  }

  /// v161: default_show_o2_cell_mv on diver_settings (issue #1235). The
  /// per-cell O2 mV toggle previously had no persisted default; this lets a
  /// diver make it visible by default on the profile chart.
  Future<void> _assertO2CellMvDefaultColumn() async {
    final cols = await customSelect(
      "PRAGMA table_info('diver_settings')",
    ).get();
    if (cols.isEmpty) return;
    final names = cols.map((c) => c.read<String>('name')).toSet();
    if (!names.contains('default_show_o2_cell_mv')) {
      await customStatement(
        'ALTER TABLE diver_settings ADD COLUMN default_show_o2_cell_mv '
        'INTEGER NOT NULL DEFAULT 0 '
        'CHECK (default_show_o2_cell_mv IN (0, 1))',
      );
    }
  }

  /// v177: the GTR (gas time remaining) settings on diver_settings: default
  /// visibility, computer-vs-calculated source, and the reserve pressure
  /// (bar) the calculated value counts down to.
  Future<void> _assertGtrSettingsColumns() async {
    final cols = await customSelect(
      "PRAGMA table_info('diver_settings')",
    ).get();
    if (cols.isEmpty) return;
    final names = cols.map((c) => c.read<String>('name')).toSet();
    if (!names.contains('default_show_gtr')) {
      await customStatement(
        'ALTER TABLE diver_settings ADD COLUMN default_show_gtr '
        'INTEGER NOT NULL DEFAULT 0 '
        'CHECK (default_show_gtr IN (0, 1))',
      );
    }
    if (!names.contains('default_gtr_source')) {
      await customStatement(
        'ALTER TABLE diver_settings ADD COLUMN default_gtr_source '
        'INTEGER NOT NULL DEFAULT 1',
      );
    }
    if (!names.contains('gtr_reserve_pressure')) {
      await customStatement(
        'ALTER TABLE diver_settings ADD COLUMN gtr_reserve_pressure '
        'REAL NOT NULL DEFAULT 50.0',
      );
    }
  }

  /// v163: default_show_estimated_tank_pressure on diver_settings (issue
  /// #731). Synthesized "(est.)" pressure lines previously had no off switch.
  /// Defaults to 1 so existing databases keep drawing them.
  Future<void> _assertEstimatedTankPressureDefaultColumn() async {
    final cols = await customSelect(
      "PRAGMA table_info('diver_settings')",
    ).get();
    if (cols.isEmpty) return;
    final names = cols.map((c) => c.read<String>('name')).toSet();
    if (!names.contains('default_show_estimated_tank_pressure')) {
      await customStatement(
        'ALTER TABLE diver_settings ADD COLUMN '
        'default_show_estimated_tank_pressure '
        'INTEGER NOT NULL DEFAULT 1 '
        'CHECK (default_show_estimated_tank_pressure IN (0, 1))',
      );
    }
  }

  /// v165: trim_tank_pressure_at_surfacing on diver_settings (issue #1092).
  /// Dive computers keep recording after the diver surfaces, so the last
  /// pressure in the profile is not the pressure at the end of the dive. On
  /// by default, because the reading it prefers can only ever be the higher,
  /// earlier one.
  Future<void> _assertSurfacingPressureColumn() async {
    final cols = await customSelect(
      "PRAGMA table_info('diver_settings')",
    ).get();
    if (cols.isEmpty) return;
    final names = cols.map((c) => c.read<String>('name')).toSet();
    if (!names.contains('trim_tank_pressure_at_surfacing')) {
      await customStatement(
        'ALTER TABLE diver_settings ADD COLUMN trim_tank_pressure_at_surfacing '
        'INTEGER NOT NULL DEFAULT 1 '
        'CHECK (trim_tank_pressure_at_surfacing IN (0, 1))',
      );
    }
  }

  /// v170: diver_settings.sac_unit becomes gas_consumption_display and its
  /// values move from a unit choice to a lane choice (discussions #354 and
  /// #803). Guarded like the v160 rename, so a database that reaches 170 by
  /// restore or sync-adopt (neither runs onUpgrade) heals in beforeOpen. The
  /// value rewrite is idempotent: it only touches the two retired spellings
  /// and anything that is not a known lane name.
  Future<int> _assertGasConsumptionDisplayColumn() async {
    final cols = await customSelect(
      "PRAGMA table_info('diver_settings')",
    ).get();
    if (cols.isEmpty) return 0;
    final names = cols.map((c) => c.read<String>('name')).toSet();
    if (names.contains('sac_unit') &&
        !names.contains('gas_consumption_display')) {
      await customStatement(
        'ALTER TABLE diver_settings '
        'RENAME COLUMN sac_unit TO gas_consumption_display',
      );
    } else if (!names.contains('gas_consumption_display')) {
      await customStatement(
        'ALTER TABLE diver_settings ADD COLUMN gas_consumption_display '
        "TEXT NOT NULL DEFAULT 'both'",
      );
      return 0;
    }
    return customUpdate(
      'UPDATE diver_settings SET gas_consumption_display = '
      'CASE gas_consumption_display '
      "WHEN 'litersPerMin' THEN 'rmv' "
      "WHEN 'pressurePerMin' THEN 'sac' "
      "WHEN 'sac' THEN 'sac' WHEN 'rmv' THEN 'rmv' WHEN 'both' THEN 'both' "
      "ELSE 'both' END "
      "WHERE gas_consumption_display NOT IN ('sac', 'rmv', 'both')",
    );
  }

  /// v170, rung only: a saved dive-table layout names its columns by enum
  /// value, and the sacRate column split into sac and rmv. Point each
  /// diver's layout at the lane they were seeing. Runs after
  /// [_assertGasConsumptionDisplayColumn] so the lane names are final.
  ///
  /// Never called from beforeOpen: diveFieldFromName aliases sacRate to sac
  /// for layouts that arrive later by sync, and re-running this on every
  /// open would rewrite rows the diver has since changed. No
  /// HLC bump: every device applies the same deterministic rewrite to its
  /// own rows, so there is nothing to push.
  Future<void> _rewriteLegacySacRateLayouts() async {
    final tables = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name IN ('view_configs', 'diver_settings')",
    ).get();
    if (tables.length < 2) return;
    await customStatement('''
      UPDATE view_configs
        SET config_json = REPLACE(config_json, '"sacRate"', '"rmv"')
        WHERE config_json LIKE '%"sacRate"%'
          AND diver_id IN (SELECT diver_id FROM diver_settings
                           WHERE gas_consumption_display = 'rmv')
    ''');
    await customStatement('''
      UPDATE view_configs
        SET config_json = REPLACE(config_json, '"sacRate"', '"sac"')
        WHERE config_json LIKE '%"sacRate"%'
    ''');
  }
}
