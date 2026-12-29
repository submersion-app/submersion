import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// The diver's last dive: not a plan nobody has dived, and not in the future.
/// Null means the logbook was read and has none; a failed read throws.
///
/// What a voice assistant says and what it shows both come from here, so they
/// are always the same dive.
Future<Dive?> lastDoneDive({
  required DiveRepository dives,
  required String diverId,
  required DateTime nowWallClockUtc,
}) async {
  final times = await dives.getMostRecentDiveTimes(
    diverId: diverId,
    notAfter: nowWallClockUtc,
  );
  return times == null ? null : dives.getDiveById(times.id);
}
