import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// A line of Species to review with the buttons that answer what it heads
/// (issues #5127 and #5762): a section's heading, or the summary on top of
/// the whole log. The buttons sit at the end of the line, and move together
/// under the text when the two cannot share it, as on a phone or in a
/// longer language.
class SpeciesReviewSectionHeading extends StatelessWidget {
  const SpeciesReviewSectionHeading({
    super.key,
    required this.title,
    required this.actions,
    this.summary = false,
  });

  final String title;
  final List<Widget> actions;

  /// The summary on top of the whole log: body text, a little more room
  /// above, and no heading of its own.
  final bool summary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final text = Text(
      title,
      style: summary ? textTheme.bodyMedium : textTheme.titleSmall,
    );
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        Spacing.s16,
        summary ? Spacing.s12 : Spacing.s8,
        Spacing.s8,
        0,
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // A heading to move by, so a screen reader knows which section
          // the same-named buttons that follow answer.
          if (summary) text else Semantics(header: true, child: text),
          Wrap(children: actions),
        ],
      ),
    );
  }
}
