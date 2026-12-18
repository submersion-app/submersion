import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// Which frame an [EntityListItem] draws: the three looks every entity list
/// (dives, sites, trips, buddies, dive centers, gear, certifications and
/// the rest) shares in its detailed, compact and dense view modes.
enum EntityListItemLayout {
  /// A card with a 16 by 4 margin and 12 of padding.
  detailed,

  /// A card with a 16 by 2 margin and 10 of padding.
  compact,

  /// A flat row with a hairline divider below it, padded 16 by 10.
  dense,
}

/// The frame one record takes in an entity list (issue #5542).
///
/// Every list draws its rows through this widget, so the card or row, its
/// margins, highlight fill, ink and semantics are written once. What a row
/// shows is the [child]: each list keeps its own content, and this widget
/// only frames it.
///
/// Everything that differs between looks of one row (a map background, a
/// highlight marker) belongs in [child], below the InkWell: the splash lives
/// in the InkWell's state, so everything down to it keeps its type and key
/// across a change of look (issue #3474).
///
/// A selected state that a ListTile in [child] declares belongs to that
/// tile: two nodes that declare one cannot merge, which would split the
/// row's button role from its tap. Leave [selected] null for such a row.
class EntityListItem extends StatelessWidget {
  const EntityListItem({
    super.key,
    required this.child,
    this.layout = EntityListItemLayout.detailed,
    this.color,
    this.onTap,
    this.onDoubleTap,
    this.onLongPress,
    this.semanticsLabel,
    this.selected,
    this.addSemantics = true,
    this.clipBehavior,
    this.margin,
    this.padding,
    this.ownsInk = true,
    this.wrapInk,
    this.footer,
  }) : assert(
         footer == null || layout != EntityListItemLayout.dense,
         'A dense row is a flat line with no card to hold a footer.',
       ),
       assert(
         ownsInk ||
             (onTap == null && onDoubleTap == null && onLongPress == null),
         'A child that owns its ink takes its own gestures: the frame builds '
         'no InkWell for them.',
       );

  final Widget child;
  final EntityListItemLayout layout;

  /// The card's or row's fill. Null keeps the theme's card colour, or no
  /// fill for a dense row.
  final Color? color;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onLongPress;

  /// The row's button label. Its content's own text follows it.
  final String? semanticsLabel;

  /// The semantics selected flag. Null declares none.
  final bool? selected;

  /// False leaves the row's semantics to [child] entirely.
  final bool addSemantics;

  /// The card's clip. Ignored for a dense row.
  final Clip? clipBehavior;

  /// Replaces the layout's default card margin. Ignored for a dense row.
  final EdgeInsetsGeometry? margin;

  /// Replaces the layout's default padding inside the ink. Ignored when
  /// [ownsInk] is false.
  final EdgeInsetsGeometry? padding;

  /// False when [child] draws its own ink, as a ListTile does: the frame
  /// then adds no InkWell and no padding, and taps go to [child], so
  /// [onTap], [onDoubleTap] and [onLongPress] must stay null.
  final bool ownsInk;

  /// Wraps the ink inside the frame, for a decoration the content sits on,
  /// such as an upcoming trip's edge stripe.
  final Widget Function(Widget ink)? wrapInk;

  /// Drawn inside the card below the row's ink, with taps and semantics of
  /// its own: an assembly's fold strip and part rows (issue #5869). With a
  /// footer, [color] fills only the row, so a selected row does not tint
  /// the rows under it, and the card clips so the footer's ink keeps the
  /// card's corners. Card layouts only.
  final Widget? footer;

  static const _detailedMargin = EdgeInsets.symmetric(
    horizontal: Spacing.s16,
    vertical: Spacing.s4,
  );
  static const _compactMargin = EdgeInsets.symmetric(
    horizontal: Spacing.s16,
    vertical: Spacing.s2,
  );
  static const _densePadding = EdgeInsets.symmetric(
    horizontal: kRecordRowDenseHorizontalPadding,
    vertical: kRecordRowDenseVerticalPadding,
  );

  EdgeInsetsGeometry get _padding =>
      padding ??
      switch (layout) {
        EntityListItemLayout.detailed => const EdgeInsets.all(
          kRecordCardDetailedPadding,
        ),
        EntityListItemLayout.compact => const EdgeInsets.all(
          kRecordCardCompactPadding,
        ),
        EntityListItemLayout.dense => _densePadding,
      };

  Widget _withSemantics(Widget content) => addSemantics
      ? Semantics(
          // The button role belongs to whatever takes the tap: a ListTile
          // child that owns its ink declares its own.
          button: ownsInk ? true : null,
          selected: selected,
          label: semanticsLabel,
          child: content,
        )
      : content;

  Widget _ink({ShapeBorder? customBorder, Color? fill}) {
    if (!ownsInk) return child;
    final ink = InkWell(
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      onLongPress: onLongPress,
      customBorder: customBorder,
      child: Padding(padding: _padding, child: child),
    );
    // Ink rather than a coloured box, which would hide the splash painted
    // on the card beneath it.
    return fill == null ? ink : Ink(color: fill, child: ink);
  }

  Widget _wrapped(Widget ink) => wrapInk?.call(ink) ?? ink;

  @override
  Widget build(BuildContext context) {
    if (layout == EntityListItemLayout.dense) {
      final scheme = Theme.of(context).colorScheme;
      return _withSemantics(
        DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            border: Border(
              bottom: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.5),
                width: 0.5,
              ),
            ),
          ),
          child: _wrapped(_ink()),
        ),
      );
    }

    // The ink takes the card's own shape: a splash keeps the shape it
    // started with, and a card that switches to a layout without clipping
    // before the splash has finished would otherwise spill past its
    // corners. Card corners vary by theme, so the shape is the theme's,
    // falling back to Material's default card corners.
    final shape =
        Theme.of(context).cardTheme.shape ??
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.r12));
    // A ListTile child (one that owns its ink) is its own semantics node,
    // labelled from outside the card as those lists always were; the frame's
    // own ink takes the label inside the card, merged with its content.
    final footer = this.footer;
    final rowFill = footer == null ? null : color;
    // A row above a footer ends mid-card, so its ink is square: the card's
    // clip rounds the outer corners, and rounded ink would curve in above
    // the footer.
    final inkBorder = footer == null ? shape : null;
    final row = _wrapped(
      ownsInk
          ? _withSemantics(_ink(customBorder: inkBorder, fill: rowFill))
          : _ink(customBorder: inkBorder, fill: rowFill),
    );
    final card = Container(
      margin:
          margin ??
          (layout == EntityListItemLayout.compact
              ? _compactMargin
              : _detailedMargin),
      child: Card(
        margin: EdgeInsets.zero,
        color: footer == null ? color : null,
        clipBehavior: footer == null
            ? clipBehavior
            : clipBehavior ?? Clip.antiAlias,
        child: footer == null
            ? row
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [row, footer],
              ),
      ),
    );
    return ownsInk ? card : _withSemantics(card);
  }
}
