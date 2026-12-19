import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';

/// A species description folded to its first lines, with Show more when it
/// is longer (issue #5905). [text] is what [child] draws, measured as plain
/// body text at the width given to decide whether it needs folding.
class SpeciesDescriptionFold extends StatefulWidget {
  const SpeciesDescriptionFold({
    super.key,
    required this.text,
    required this.child,
  });

  final String text;
  final Widget child;

  /// The lines shown while folded.
  static const foldedLines = 3;

  @override
  State<SpeciesDescriptionFold> createState() => _SpeciesDescriptionFoldState();
}

class _SpeciesDescriptionFoldState extends State<SpeciesDescriptionFold> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(Theme.of(context).textTheme.bodyMedium);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: SpeciesDescriptionFold.foldedLines,
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
        )..layout(maxWidth: constraints.maxWidth);
        final folds = painter.didExceedMaxLines;
        final foldedHeight = painter.height;
        painter.dispose();
        if (!folds) return widget.child;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_open)
              widget.child
            else
              SizedBox(
                height: foldedHeight,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: AlignmentDirectional.topStart,
                    maxHeight: double.infinity,
                    child: widget.child,
                  ),
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: const ValueKey('species_description_toggle'),
                onPressed: () => setState(() => _open = !_open),
                child: Text(
                  _open
                      ? l10n.marineLife_speciesDetail_descriptionLess
                      : l10n.marineLife_speciesDetail_descriptionMore,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
