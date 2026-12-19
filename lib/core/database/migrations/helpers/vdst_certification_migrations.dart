part of '../app_database_migrations.dart';

/// VDST's own course list (issue #5735).
extension VdstCertificationMigrations on AppDatabase {
  /// VDST's own courses each built-in specialty currency rule gains: the
  /// rebreather, cavern and decompression courses that replace the generic
  /// levels a VDST diver picked from the shared pool before, which these
  /// rules already listed.
  static const _vdstCurrencyRuleLevelAdditions = {
    'rebreather_currency': [
      'vdstScrRec',
      'vdstCcrBasic',
      'vdstCcrRec',
      'vdstCcrNormoxicTrimix',
      'vdstCcrAdvancedTrimix',
    ],
    'cave_currency': ['vdstCavern'],
    'deco_currency': [
      'vdstNitrox2',
      'vdstNitrox3',
      'vdstTecBasic',
      'vdstTrimix1',
      'vdstTrimix2',
    ],
    // A database that already seeded vdst_refresher, on a build of this
    // branch, gains the legacy tech levels the fresh seed lists.
    'vdst_refresher': [
      'nitrox',
      'advancedNitrox',
      'decompression',
      'trimix',
      'cavern',
      'cave',
      'rebreather',
    ],
  };

  /// v458: the built-in currency rules follow VDST's own course list.
  ///
  /// more_agencies_refresher no longer lists 'vdst': VDST has its own
  /// vdst_refresher now, which kSeedBuiltInCurrencyRulesSql adds as a new
  /// id. INSERT OR IGNORE can never rewrite more_agencies_refresher's
  /// already-seeded row, so without this an upgraded database keeps 'vdst'
  /// there, while a fresh install does not have it, and a VDST card saved
  /// with a CMAS star matches both refreshers. The same removal
  /// generic_refresher had for TDI at v273. The specialty rules gain
  /// VDST's courses for the same reason, as they gained TDI's.
  ///
  /// Built-in rows only: a diver's own copy keeps its scope, and the
  /// currency engine keeps it from doubling up with vdst_refresher
  /// (kInheritedCurrencyScopes). Idempotent.
  Future<void> _applyVdstCourseListToCurrencyRules() async {
    if (!await _tableExists('certification_currency_rules')) return;
    await _rewriteBuiltInScope(
      ruleId: 'more_agencies_refresher',
      column: 'applicable_agencies',
      transform: (current) => current.contains('vdst')
          ? current.where((a) => a != 'vdst').toList()
          : null,
    );
    for (final entry in _vdstCurrencyRuleLevelAdditions.entries) {
      await _rewriteBuiltInScope(
        ruleId: entry.key,
        column: 'applicable_levels',
        transform: (current) {
          final missing = entry.value.where((l) => !current.contains(l));
          return missing.isEmpty ? null : [...current, ...missing];
        },
      );
    }
  }
}
