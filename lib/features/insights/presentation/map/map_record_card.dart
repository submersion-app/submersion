import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// The widest a record card grows, as the site card.
const double _maxCardWidth = 420;

/// A tapped record's card on the Insights map (issue #6086): the frame the
/// site card has, for every other layer. A title cut to one line, a line of
/// facts, whatever the layer adds under them, and its actions. Given less
/// height than it needs, it keeps its title and actions and scrolls the
/// part between.
class MapRecordCard extends StatelessWidget {
  const MapRecordCard({
    super.key,
    required this.title,
    this.facts = const [],
    this.body,
    this.actions = const [],
  });

  final String title;

  /// Short facts, shown on one line joined by a bullet.
  final List<String> facts;
  final Widget? body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _maxCardWidth),
      child: Card(
        key: const ValueKey('map_record_card'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s12,
            Spacing.s8,
            Spacing.s4,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                key: const ValueKey('map_record_card_title'),
                style: textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (facts.isNotEmpty) ...[
                const SizedBox(height: Spacing.s4),
                Text(
                  facts.join(' \u2022 '),
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              // The part that gives way when the map is shorter than the
              // card: the title and the actions stay put and this scrolls.
              if (body != null)
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(
                      top: Spacing.s4,
                      right: Spacing.s8,
                    ),
                    child: body,
                  ),
                ),
              if (actions.isNotEmpty)
                Wrap(alignment: WrapAlignment.end, children: actions)
              else
                const SizedBox(height: Spacing.s8),
            ],
          ),
        ),
      ),
    );
  }
}
