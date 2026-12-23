import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_action_button.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_choice_tile.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One answer of a tile question (issue #6052).
typedef DebriefChoice = ({
  String label,
  String? caption,
  bool selected,
  VoidCallback onTap,
});

/// The least width, at the default text size, at which the tiles sit two
/// to a row. Narrower than that, or at a larger text size, they stack so
/// each keeps room for its words.
const double _twoColumnWidth = 300;

/// The answers of a tile question, two to a row where there is room.
class DebriefChoiceGrid extends StatelessWidget {
  const DebriefChoiceGrid({super.key, required this.choices});

  final List<DebriefChoice> choices;

  @override
  Widget build(BuildContext context) {
    DiveDayChoiceTile tile(DebriefChoice c) => DiveDayChoiceTile(
      label: c.label,
      caption: c.caption,
      selected: c.selected,
      onTap: c.onTap,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        if (constraints.maxWidth < _twoColumnWidth * scale) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, choice) in choices.indexed) ...[
                if (index > 0) const SizedBox(height: Spacing.s12),
                tile(choice),
              ],
            ],
          );
        }
        return Column(
          children: [
            for (var row = 0; row < choices.length; row += 2) ...[
              if (row > 0) const SizedBox(height: Spacing.s12),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: tile(choices[row])),
                    const SizedBox(width: Spacing.s12),
                    Expanded(
                      child: row + 1 < choices.length
                          ? tile(choices[row + 1])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// A star of the rating row, big enough to hit with a gloved finger.
const double _starSize = 56;

/// One to five stars, each a tap.
class DebriefRating extends StatelessWidget {
  const DebriefRating({super.key, required this.rating, required this.onRate});

  /// The dive's rating now, or null for none.
  final int? rating;
  final ValueChanged<int> onRate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final rated = rating ?? 0;
    return Row(
      children: [
        for (var stars = 1; stars <= 5; stars++)
          Expanded(
            child: Semantics(
              button: true,
              selected: stars == rated,
              label: l10n.diveDay_debrief_stars(stars),
              // The star's own tap goes with the semantics excluded below:
              // without this a screen reader reads a button it cannot press.
              onTap: () => onRate(stars),
              excludeSemantics: true,
              child: InkResponse(
                onTap: () => onRate(stars),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Spacing.s16),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Icon(
                      stars <= rated ? Icons.star : Icons.star_border,
                      size: _starSize,
                      color: stars <= rated
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A few words to add to the dive's notes, and a big Done.
class DebriefNote extends StatefulWidget {
  const DebriefNote({
    super.key,
    required this.addsToExisting,
    required this.onDone,
  });

  /// Whether the dive already has notes, which this adds to.
  final bool addsToExisting;
  final Future<void> Function(String text) onDone;

  @override
  State<DebriefNote> createState() => _DebriefNoteState();
}

class _DebriefNoteState extends State<DebriefNote> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          minLines: 3,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: l10n.diveDay_debrief_noteHint,
            border: const OutlineInputBorder(),
          ),
        ),
        if (widget.addsToExisting) ...[
          const SizedBox(height: Spacing.s8),
          Text(
            l10n.diveDay_debrief_noteAdded,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: Spacing.s16),
        DiveDayActionButton(
          label: l10n.diveDay_debrief_done,
          icon: Icons.check,
          primary: false,
          onPressed: () => widget.onDone(_controller.text),
        ),
      ],
    );
  }
}
