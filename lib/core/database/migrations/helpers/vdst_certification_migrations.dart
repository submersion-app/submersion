part of '../app_database_migrations.dart';

/// VDST's own course list (issue #5735).
extension VdstCertificationMigrations on AppDatabase {
  /// v444: more_agencies_refresher no longer lists 'vdst'. VDST has its own
  /// vdst_refresher now, which kSeedBuiltInCurrencyRulesSql adds as a new
  /// id. INSERT OR IGNORE can never rewrite more_agencies_refresher's
  /// already-seeded row, so without this an upgraded database keeps 'vdst'
  /// there, while a fresh install does not have it, and a VDST card saved
  /// with a CMAS star matches both refreshers. The same removal
  /// generic_refresher had for TDI at v273. A built-in row only: a diver's
  /// own copy keeps its scope. Idempotent.
  Future<void> _removeVdstFromMoreAgenciesRefresher() async {
    if (!await _tableExists('certification_currency_rules')) return;
    await _rewriteBuiltInScope(
      ruleId: 'more_agencies_refresher',
      column: 'applicable_agencies',
      transform: (current) => current.contains('vdst')
          ? current.where((a) => a != 'vdst').toList()
          : null,
    );
  }
}
