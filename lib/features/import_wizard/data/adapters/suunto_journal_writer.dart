import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/effective_visibility_scale.dart';
import 'package:submersion/core/constants/enums.dart' hide Visibility;
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/suunto_cloud/suunto_dive_parser.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_fill_if_empty_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_water_types.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_weight.dart';
import 'package:submersion/features/import_wizard/data/adapters/suunto_journal_mapping.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/data/services/imported_species_resolver.dart';

/// Brings the dive details a diver logged in the Suunto app (the workout
/// journal) onto the imported dive (issue #3491): dive center, visibility,
/// current, weight, marine life, and the rest as custom fields.
///
/// Each detail fills only what the dive does not have yet, so nothing
/// written in Submersion is overwritten and a re-import adds nothing. The
/// dive is already saved by now, so each detail is written on its own and a
/// failure is logged rather than thrown: one detail failing never costs the
/// dive the others or stops the import.
class SuuntoJournalWriter {
  SuuntoJournalWriter({
    DiveFillIfEmptyRepository? fill,
    DiveCenterRepository? centers,
    DiveRepository? dives,
    SpeciesRepository? species,
    Future<Map<String, DiveWaterTypes>> Function(List<String> diveIds)?
    readWaterTypes,
    Future<Map<String, VisibilityScale>> Function(List<String> diveIds)?
    readTripScales,
  }) : _readWaterTypes = readWaterTypes ?? readDiveWaterTypesFor,
       _readTripScales = readTripScales ?? readDiveTripVisibilityScalesFor,
       _fill = fill ?? DiveFillIfEmptyRepository(),
       _centers = centers ?? DiveCenterRepository(),
       _dives = dives ?? DiveRepository(),
       _species = species ?? SpeciesRepository();

  static final _log = LoggerService.forClass(SuuntoJournalWriter);

  final DiveFillIfEmptyRepository _fill;

  /// Reads a dive's water type, to pick its visibility scale (issue #5212).
  final Future<Map<String, DiveWaterTypes>> Function(List<String> diveIds)
  _readWaterTypes;

  /// Reads the scale a dive's trip lends it (issue #5543).
  final Future<Map<String, VisibilityScale>> Function(List<String> diveIds)
  _readTripScales;
  final DiveCenterRepository _centers;
  final DiveRepository _dives;
  final SpeciesRepository _species;

  /// [diveId]'s water type, or null (the salt scale) when it cannot be
  /// read: the band still lands, as it did before the scale was split.
  Future<WaterType?> _effectiveWaterType(String diveId) async {
    try {
      return (await _readWaterTypes([diveId]))[diveId]?.effective;
    } catch (e) {
      _log.warning('Could not read the water type of $diveId: $e');
      return null;
    }
  }

  /// [diveId]'s trip scale, or null (its water type's scale) when it has
  /// none or it cannot be read.
  Future<VisibilityScale?> _tripScale(String diveId) async {
    try {
      return (await _readTripScales([diveId]))[diveId];
    } catch (e) {
      _log.warning('Could not read the trip scale of $diveId: $e');
      return null;
    }
  }

  /// Writes [parsed]'s journal onto [diveId] for [diverId]. A visibility
  /// band becomes that band's metres on the diver's scale for the dive's
  /// water type, as a band pick in the edit form does (issue #5212). A new
  /// Suunto dive has no water type yet, so its band reads on salt; a site
  /// linked later keeps those metres.
  Future<void> attach(
    String diveId,
    SuuntoParsedDive parsed,
    String diverId, {
    required VisibilityScales scales,
  }) async {
    final journal = parsed.journal;
    if (journal.isEmpty) return;

    final centerName = journal.diveCenter;
    if (centerName != null) {
      await _try('dive center', diveId, () async {
        // Checked first so a dive that has a center never gains an unlinked
        // one in the diver's list; the link itself stays guarded.
        if (await _fill.hasDiveCenter(diveId)) return;
        final center = await _centers.findOrCreateByName(
          centerName,
          diverId: diverId,
        );
        await _fill.linkDiveCenterIfNone(diveId, center.id);
      });
    }

    final band = switch (journal.visibility) {
      final coded? => suuntoVisibilityBand(coded.id),
      null => null,
    };
    if (band != null) {
      await _try('visibility', diveId, () async {
        final scale = effectiveVisibilityScale(
          diverScales: scales,
          waterType: await _effectiveWaterType(diveId),
          tripScale: await _tripScale(diveId),
        );
        await _fill.fillVisibilityRangeIfEmpty(diveId, scale.rangeFor(band));
      });
    }

    final strength = switch (journal.current) {
      final coded? => suuntoCurrentStrength(coded.id),
      null => null,
    };
    if (strength != null) {
      await _try(
        'current',
        diveId,
        () => _fill.fillCurrentStrengthIfEmpty(diveId, strength),
      );
    }

    final weightKg = journal.weightKg;
    if (weightKg != null) {
      await _try(
        'weight',
        diveId,
        () => _dives.addWeightIfNone(
          diveId,
          // Suunto does not say what kind of weight it is; a belt is the
          // plainest reading, as for Garmin Connect, and the diver can change
          // it.
          DiveWeight(
            id: '',
            diveId: diveId,
            weightType: WeightType.belt,
            amountKg: weightKg,
          ),
        ),
      );
    }

    if (journal.marineLife.isNotEmpty) {
      final sighted = await _try('marine life', diveId, () async {
        return {
          for (final s in await _species.getSightingsForDive(diveId))
            s.speciesId,
        };
      });
      // Each animal on its own, so one failing does not cost the others.
      // Suunto gives a bare name, which may be a group's (issue #5692).
      if (sighted != null) {
        final resolver = ImportedSpeciesResolver(_species);
        for (final name in journal.marineLife) {
          await _try('sighting of $name', diveId, () async {
            final species = await resolver.resolve(
              commonName: name,
              category: SpeciesCategory.other,
            );
            if (!sighted.add(species.id)) return;
            await _species.addSighting(diveId: diveId, speciesId: species.id);
          });
        }
      }
    }

    final fields = suuntoCustomFields(journal);
    if (fields.isNotEmpty) {
      await _try(
        'custom fields',
        diveId,
        () => _fill.addCustomFieldsIfMissing(diveId, fields),
      );
    }
  }

  /// Runs [write], logging rather than throwing a failure; returns its
  /// result, or null when it failed.
  Future<T?> _try<T>(
    String what,
    String diveId,
    Future<T> Function() write,
  ) async {
    try {
      return await write();
    } catch (e, st) {
      _log.error(
        'Could not bring the Suunto $what onto dive $diveId',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }
}
