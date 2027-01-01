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
    // One count over every trip, so a side trip deleted with its parent
    // counts its photos.
    final count = await repository.countTripOnlyMedia(tripIds);
    return count == 0 ? null : l10n.trips_delete_photosNote(count);
  } catch (_) {
    return null;
  }
}
