import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/geography/sea_names.dart';
import 'package:submersion/core/services/geocoding/sea_area_index.dart';

/// The stored body-of-water texts of the diver's sites that name a sea the
/// search [query] names, or one inside it (#4990): a search for
/// "Mediterranean" finds a site whose sea reads "Adriatic Sea" or
/// "mer Adriatique".
///
/// Empty when the query names no sea or the sea table cannot be read; the
/// search then matches the stored text by its own words only, as before.
Future<List<String>> storedSeasNaming(
  AppDatabase db,
  String query,
  Future<SeaAreaIndex?> Function() seaAreas,
) async {
  final areas = (await seaAreas())?.areas ?? const [];
  final seas = seaNamesMatching(query, areas);
  if (seas.isEmpty) return const [];
  final rows = await db
      .customSelect(
        'SELECT DISTINCT body_of_water FROM dive_sites '
        'WHERE body_of_water IS NOT NULL',
        readsFrom: {db.diveSites},
      )
      .get();
  return [
    for (final row in rows)
      if (seaTextNames(row.read<String>('body_of_water'), seas, areas))
        row.read<String>('body_of_water'),
  ];
}
