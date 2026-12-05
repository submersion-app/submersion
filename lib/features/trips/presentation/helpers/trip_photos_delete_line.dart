import 'package:submersion/features/trips/data/repositories/trip_media_repository.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The delete confirmation's line for the photos on [tripIds] themselves
/// that the delete removes (issue #1746): their media rows only, the files
/// untouched. Null when none go.
Future<String?> tripPhotosDeleteLine(
  AppLocalizations l10n,
  TripMediaRepository repository,
  List<String> tripIds,
) async {
  // A courtesy line: a read that fails leaves it out, and the dialog still
  // asks.
  try {
    var count = 0;
    for (final id in tripIds) {
      count += await repository.countTripOnlyMedia(id);
    }
    return count == 0 ? null : l10n.trips_delete_photosNote(count);
  } catch (_) {
    return null;
  }
}
