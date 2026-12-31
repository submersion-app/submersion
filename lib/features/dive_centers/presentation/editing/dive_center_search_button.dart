import 'package:flutter/material.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_autofill.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_search_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Looks the center being edited up by its name and fills its empty fields
/// from the match picked (issue #4663). Off while the name is blank.
///
/// Its parent rebuilds it as [session] changes.
class DiveCenterSearchButton extends StatelessWidget {
  const DiveCenterSearchButton({super.key, required this.session});

  final EditSession<DiveCenter> session;

  Future<void> _search(BuildContext context) async {
    // The card may have closed by the time a match is picked.
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    // Else the name takes the focus back as the sheet closes, and a phone's
    // keyboard covers what was filled.
    FocusManager.instance.primaryFocus?.unfocus();
    final place = await showDiveCenterSearchSheet(
      context,
      name: session.valueOf(diveCenterNameField),
      city: session.valueOf(diveCenterCityField),
      country: session.valueOf(diveCenterCountryField),
    );
    if (place == null || session.isDisposed || session.isFrozen) return;
    final fill = fillDiveCenterFrom(session, place);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            fill.count == 0
                ? l10n.diveCenters_search_nothingToFill
                : l10n.diveCenters_search_filled(fill.count),
          ),
          persist: false,
          action: fill.count == 0
              ? null
              : SnackBarAction(
                  label: l10n.diveCenters_search_undo,
                  onPressed: fill.undo,
                ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final named = session.valueOf(diveCenterNameField).trim().isNotEmpty;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: OutlinedButton.icon(
        key: const ValueKey('dive-center-edit-search'),
        onPressed: named ? () => _search(context) : null,
        icon: const Icon(Icons.travel_explore),
        label: Text(context.l10n.diveCenters_search_title),
      ),
    );
  }
}
