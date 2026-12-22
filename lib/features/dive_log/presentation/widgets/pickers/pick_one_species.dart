import 'package:flutter/material.dart';

import 'package:submersion/features/dive_log/presentation/widgets/pickers/species_picker_sheet.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens the species picker and returns the one species the diver picks, or
/// null when it is dismissed (issue #5884). No amount or notes are asked: the
/// caller only needs the species, as when a sighting or a photo tag changes
/// species.
Future<Species?> pickOneSpecies(BuildContext context) async {
  Species? picked;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, controller) => SpeciesPickerSheet(
        scrollController: controller,
        showAbundance: false,
        askDetails: false,
        title: context.l10n.diveLog_editSighting_changeSpecies,
        onSpeciesSelected: (species, _, _) {
          picked = species;
          Navigator.of(sheetContext).pop();
        },
      ),
    ),
  );
  return picked;
}
