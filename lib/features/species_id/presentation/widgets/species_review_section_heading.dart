import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// A section heading of Species to review with the buttons that answer the
/// whole section (issues #5127 and #5762). The buttons sit at the end of
/// the heading's line, and move together under it when the heading is too
/// long to share the line, as on a phone or in a longer language.
class SpeciesReviewSectionHeading extends StatelessWidget {
  const SpeciesReviewSectionHeading({
    super.key,
    required this.title,
    required this.actions,
  });

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(
      Spacing.s16,
      Spacing.s8,
      Spacing.s8,
      0,
    ),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // A heading to move by, so a screen reader knows which section the
        // same-named buttons that follow answer.
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleSmall),
        ),
        Wrap(children: actions),
      ],
    ),
  );
}
