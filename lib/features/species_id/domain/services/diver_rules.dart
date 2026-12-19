import 'package:submersion/features/species_id/domain/entities/diver_check.dart';

/// The most divers kept from one photo's check: the pack's `maxBoxes`
/// (slice 2 found at most 10 real divers in one image).
const int maxDiverMarks = 12;

/// Whether a photo needs checking for divers (issue #5887): it has no
/// check made with the installed diver model, whose id is
/// [peopleDetectorId]. With no diver model installed ([peopleDetectorId]
/// null) nothing is checked.
bool needsDiverCheck({
  required DiverCheck? check,
  required String? peopleDetectorId,
}) {
  if (peopleDetectorId == null) return false;
  return check?.peopleDetectorId != peopleDetectorId;
}
