import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// The widest a record card grows, as the site card.
const double _maxCardWidth = 420;

/// The least height, at the default text size, in which a card keeps its
/// title and actions in place: a title line, two rows of actions (a long
/// translation wraps them) and a line of what lies between. In less, the
/// whole card scrolls instead.
const double _pinnedMinHeight = 160;

/// A tapped mark's card on the Insights map (issue #6086): one frame for
/// every layer, the Sites layer's included. A title cut to one line, a line
/// of facts, whatever the layer adds under them, and its actions.
///
/// It is never taller than the room it is given. Short of room, it keeps
/// its title and actions and scrolls the part between. In too little room
/// even for those (a phone on its side with the layers panel open), the
/// whole card scrolls, so nothing on it is ever out of reach. Whatever
/// scrolls shows its scroll thumb, so a diver can see there is more: on a
/// phone a thumb otherwise appears only once the content has been dragged.
class MapRecordCard extends StatefulWidget {
  const MapRecordCard({
    super.key,
    required this.title,
    this.facts = const [],
    this.body,
    this.actions = const [],
    this.cardKey = const ValueKey('map_record_card'),
    this.titleKey = const ValueKey('map_record_card_title'),
  });

  final String title;

  /// Short facts, shown on one line joined by a bullet.
  final List<String> facts;
  final Widget? body;
  final List<Widget> actions;

  /// The keys of the card and of its title, for a layer whose tests and
  /// callers know its card by a name of its own.
  final Key cardKey;
  final Key titleKey;

  @override
  State<MapRecordCard> createState() => _MapRecordCardState();
}

class _MapRecordCardState extends State<MapRecordCard> {
  /// Of whichever part scrolls: the part between, or the whole card.
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// [child] scrolling, with its thumb showing whenever there is more of it
  /// than fits.
  Widget _scrolling(Widget child) => Scrollbar(
    controller: _scroll,
    thumbVisibility: true,
    child: SingleChildScrollView(controller: _scroll, child: child),
  );

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final MapRecordCard(:title, :facts, :body, :actions) = widget;

    final heading = Text(
      title,
      key: widget.titleKey,
      style: textTheme.titleMedium,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final between = <Widget>[
      if (facts.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: Spacing.s4),
          child: Text(
            facts.join(' \u2022 '),
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      if (body != null)
        Padding(
          padding: const EdgeInsetsDirectional.only(
            top: Spacing.s4,
            end: Spacing.s8,
          ),
          child: body,
        ),
    ];
    final footer = actions.isNotEmpty
        ? Wrap(alignment: WrapAlignment.end, children: actions)
        : const SizedBox(height: Spacing.s8);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _maxCardWidth),
      child: Card(
        key: widget.cardKey,
        // So the scroll thumb follows the card's rounded corners.
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pinned =
                constraints.maxHeight >=
                MediaQuery.textScalerOf(context).scale(_pinnedMinHeight);
            final content = Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                Spacing.s16,
                Spacing.s12,
                Spacing.s8,
                Spacing.s4,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  heading,
                  if (between.isNotEmpty && pinned)
                    // The part that gives way when the map is shorter than
                    // the card: the title and the actions stay put.
                    Flexible(
                      child: _scrolling(
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: between,
                        ),
                      ),
                    )
                  else
                    ...between,
                  footer,
                ],
              ),
            );
            return pinned ? content : _scrolling(content);
          },
        ),
      ),
    );
  }
}
