import 'package:flutter/material.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

/// A row an open card shows but another card edits, such as the dive types
/// on the header card. It names the card that edits it, and a tap opens that
/// card and scrolls to it, bringing it in when the diver has hidden it.
///
/// Without such a hint the row reads as a value that can no longer be
/// changed: a diver took the types on the header for a removed feature.
class DiveEditedElsewhereRow extends StatelessWidget {
  const DiveEditedElsewhereRow({
    super.key,
    required this.label,
    required this.value,
    required this.cardId,
    required this.cardTitle,
  });

  final String label;
  final String value;

  /// The id of the card that edits the value.
  final String cardId;

  /// That card's title, as the page shows it.
  final String cardTitle;

  @override
  Widget build(BuildContext context) {
    final edit = RecordEditScope.maybeOf<Dive>(context);
    return FormRow.display(
      label: label,
      value: value,
      helpText: context.l10n.diveLog_edit_editedOnCard(cardTitle),
      onTap: edit == null ? null : () => edit.addCard(cardId),
    );
  }
}
