import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/presentation/utils/dive_type_autofill.dart';
import 'package:submersion/features/dive_log/presentation/utils/entry_exit_autofill.dart';
import 'package:submersion/features/dive_log/presentation/utils/water_type_autofill.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    as domain;
import 'package:submersion/features/dive_sites/domain/site_dive_type_ids_codec.dart';
import 'package:submersion/features/dive_types/data/repositories/dive_type_repository.dart';
import 'package:submersion/features/site_types/data/repositories/site_type_dive_type_repository.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';

/// The `dives` columns a site link rewrites besides `site_id`: the water type
/// and entry/exit methods [site] carries, under the snap rules the dive form's
/// site picker applies (issue #3196). [dive] is the row as it stands; [site]
/// is null when the link is cleared, which keeps every value.
///
/// A column is written only when its value changes, so a stored string this
/// build does not recognise is never rewritten by a link that leaves it be.
DivesCompanion siteSnapColumns(Dive dive, domain.DiveSite? site) {
  final waterType = _parse(WaterType.values, dive.waterType);
  final entry = _parse(EntryMethod.values, dive.entryMethod);
  final exit = _parse(EntryMethod.values, dive.exitMethod);

  final snappedWater = waterTypeAfterSiteAssign(waterType, site);
  final snapped = entryExitAfterSiteAssign(
    currentEntry: entry,
    currentExit: exit,
    // Read off the stored strings, not the parsed values: an exit this build
    // does not recognise parses to null but is still the diver's own choice.
    currentLinked:
        dive.exitMethod == null || dive.exitMethod == dive.entryMethod,
    site: site,
  );

  return DivesCompanion(
    waterType: _changed(waterType, snappedWater),
    entryMethod: _changed(entry, snapped.entry),
    exitMethod: _changed(exit, snapped.exit),
  );
}

/// The ids of the dive types [siteId]'s site adds to [diverId]'s dive
/// (issue #2026): the site's own list when it has one, else what its types
/// add under the diver's mapping (see [resolveSiteDiveTypeIds]). Built-in
/// dive types plus the diver's own count.
Future<List<String>> diveTypeIdsForSite(String siteId, String? diverId) async {
  final db = DatabaseService.instance.database;
  final row = await (db.select(
    db.diveSites,
  )..where((t) => t.id.equals(siteId))).getSingleOrNull();
  if (row == null) return const [];
  final own = decodeSiteDiveTypeIds(row.diveTypeIds);
  final siteTypes = own == null
      ? await SiteClassificationRepository().getTypesForSite(siteId)
      : const <SiteTypeEntity>[];
  if (own == null && siteTypes.isEmpty) return const [];
  return resolveSiteDiveTypeIds(
    siteDiveTypeIds: own,
    siteTypes: siteTypes,
    diveTypes: await DiveTypeRepository().getAllDiveTypes(diverId: diverId),
    links: own == null
        ? await SiteTypeDiveTypeRepository().getLinks(diverId)
        : const [],
  );
}

T? _parse<T extends Enum>(List<T> values, String? name) =>
    name == null ? null : values.asNameMap()[name];

Value<String?> _changed<T extends Enum>(T? before, T? after) =>
    before == after ? const Value.absent() : Value(after?.name);
