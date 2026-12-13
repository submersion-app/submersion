import 'package:flutter/material.dart';

import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/selection/selection_checkbox_slot.dart';
import 'package:submersion/shared/selection/selection_leading.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_colors.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_style.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_leading.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_stat.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/shared/widgets/one_line_overflow_row.dart';
import 'package:submersion/shared/widgets/record_list_card.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// One record in an entity list: a dive, site, buddy, trip, dive center,
/// piece of equipment, certification, course, species or track.
///
/// Every list draws its rows with this widget, so they share one look in
/// every theme preset (issue #5542). The widget alone decides padding, the
/// divider, the selection tint, text roles, the stat colour, the leading
/// picture's shape and size, the chevron, the selection checkbox and the
/// row's semantics. A feature only fills the slots.
///
/// A row is flat: no card, a hairline divider below it, and
/// [recordCardSelectionFill] while it is open in the detail pane or checked
/// in a bulk selection.
class EntityListItem extends ConsumerWidget {
  const EntityListItem({
    super.key,
    required this.featureId,
    required this.title,
    this.mode = ListViewMode.detailed,
    this.leading,
    this.titleBadges = const [],
    this.subtitle,
    this.stats = const [],
    this.statBadges = const [],
    this.trailing,
    this.footer = const [],
    this.background,
    this.fill,
    this.decoration,
    this.isSelected = false,
    this.isChecked = false,
    this.isSelectionMode = false,
    this.isSelectable = true,
    this.onCheckedChanged,
    this.onTap,
    this.onDoubleTap,
    this.onLongPress,
    this.semanticsLabel,
    this.showDivider = true,
  });

  /// Test handles.
  static const Key surfaceKey = ValueKey('entity_list_item_surface');
  static const Key dividerKey = ValueKey('entity_list_item_divider');
  static const Key contentPaddingKey = ValueKey('entity_list_item_padding');

  /// The feature whose accent colours the stats and the leading picture.
  final String featureId;

  final String title;

  /// Detailed draws the full row; anything else draws the compact one.
  final ListViewMode mode;

  final EntityListLeading? leading;

  /// Small marks after the title: a rating, a shared icon, flags, a tag.
  final List<Widget> titleBadges;

  /// The second line, usually a place with its flag.
  final Widget? subtitle;

  final List<EntityListStat> stats;

  /// Badges at the end of the stats line, such as dive type and mode.
  final List<Widget> statBadges;

  /// A block at the end of the first line: a date, a pill, a status, a
  /// control that stays live in selection mode.
  final Widget? trailing;

  /// Chips and extra fields under the stats. Detailed rows only.
  final List<Widget> footer;

  /// Wraps the row's content in a full-bleed background (a cover photo or a
  /// map). Not drawn while the row is tinted.
  final Widget Function(BuildContext context, Widget content)? background;

  /// The row's own fill, such as an attribute colour or a photo's scrim
  /// base. Text colours follow it through [RecordCardColors.forFill]. The
  /// selection tint replaces it.
  final Color? fill;

  /// Wraps the whole row, divider included, for a list-wide mark such as a
  /// trip's upcoming stripe or a closed center's dimming.
  final Widget Function(Widget row)? decoration;

  /// Open in the detail pane. Ignored in selection mode.
  final bool isSelected;

  /// Checked in a bulk selection.
  final bool isChecked;
  final bool isSelectionMode;

  /// False for rows that cannot be acted on in selection mode.
  final bool isSelectable;
  final ValueChanged<bool>? onCheckedChanged;

  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onLongPress;

  /// What a screen reader says for the row in place of the title and the
  /// leading picture; the subtitle, stats, badges and trailing still follow.
  /// Null reads the row's text as drawn.
  final String? semanticsLabel;

  /// False inside a host that bounds the row itself, such as a card.
  final bool showDivider;

  bool get _compact => EntityListItemStyle.isCompact(mode);

  /// How a compact row's second line shares out: the badges keep their own
  /// width up to a share of the line, and of what they leave the stats may
  /// take three parts to the subtitle's one.
  static const int _compactSubtitleFlex = 1;
  static const int _compactStatsFlex = 3;
  static const double _compactBadgesMaxWidthFraction = 0.45;

  bool get _tinted => isSelectionMode ? isChecked : isSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final featureAccent = resolveFeatureAccent(
      context,
      ref,
      surface: AccentSurface.list,
      featureId: featureId,
    );
    // Under a photo or map the fill only picks the text colours: the surface
    // stays clear, so a row whose picture is loading or failed shows the
    // page, not a solid band.
    final rowFill = _tinted
        ? recordCardSelectionFill(scheme)
        : (this.background == null ? fill : null);
    final onFill = !_tinted && fill != null;
    // A tinted row's text reads against the tint as drawn: blended over the
    // surface, since the selection fill is translucent. Its stats keep the
    // feature accent.
    final tintColors = _tinted
        ? RecordCardColors.forFill(
            scheme,
            Color.alphaBlend(recordCardSelectionFill(scheme), scheme.surface),
          )
        : null;
    final fillColors = onFill ? RecordCardColors.forFill(scheme, fill) : null;
    // Over a light photo scrim the faded secondary colour washes into the
    // picture, so the details take the title's colour there, as the dive
    // card always did. A dark map keeps its lighter details.
    final washedOut =
        fillColors != null &&
        this.background != null &&
        theme.brightness == Brightness.light &&
        fill!.computeLuminance() >= 0.5;
    final secondaryOnFill = washedOut
        ? fillColors.primaryText
        : fillColors?.secondaryText ?? tintColors?.secondaryText;

    Widget content = Padding(
      key: contentPaddingKey,
      padding: EdgeInsets.symmetric(
        horizontal: Spacing.s16,
        vertical: _compact ? Spacing.s8 : Spacing.s12,
      ),
      child: RecordListChevronRow(
        showChevron: !isSelectionMode,
        chevronSize: _compact
            ? RecordListChevron.compactSize
            : RecordListChevron.detailedSize,
        chevronColor: secondaryOnFill ?? scheme.onSurfaceVariant,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (semanticsLabel != null)
              ExcludeSemantics(child: _leading(featureAccent))
            else
              _leading(featureAccent),
            const SizedBox(width: Spacing.s12),
            Expanded(child: _textColumn(context)),
          ],
        ),
      ),
    );

    final background = this.background;
    if (background != null && !_tinted) {
      content = background(context, content);
    }
    if (showDivider) {
      content = DecoratedBox(
        key: dividerKey,
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: scheme.outlineVariant,
              width: EntityListItemStyle.dividerThickness,
            ),
          ),
        ),
        child: content,
      );
    }

    Widget row = EntityListItemColors(
      primaryText:
          fillColors?.primaryText ??
          tintColors?.primaryText ??
          scheme.onSurface,
      secondaryText: secondaryOnFill ?? scheme.onSurfaceVariant,
      accent: fillColors?.accent ?? featureAccent ?? scheme.primary,
      child: Semantics(
        container: true,
        button: true,
        selected: isSelectionMode ? null : isSelected,
        checked: isSelectionMode ? isChecked : null,
        label: semanticsLabel,
        child: Material(
          key: surfaceKey,
          color: rowFill ?? Colors.transparent,
          child: InkWell(
            onTap: onTap,
            onDoubleTap: onDoubleTap,
            onLongPress: onLongPress,
            child: content,
          ),
        ),
      ),
    );
    final decoration = this.decoration;
    if (decoration != null) row = decoration(row);
    return row;
  }

  Widget _leading(Color? featureAccent) {
    final leading = this.leading;
    if (leading == null) {
      return SelectionCheckboxSlot(
        isSelectionMode: isSelectionMode,
        isChecked: isChecked,
        isSelectable: isSelectable,
        onChanged: onCheckedChanged,
        gap: 0,
      );
    }
    return SelectionLeading(
      isSelectionMode: isSelectionMode,
      isChecked: isChecked,
      isSelectable: isSelectable,
      onChanged: onCheckedChanged,
      child: EntityListLeadingBox(
        leading: leading,
        size: EntityListItemStyle.leadingSize(mode),
        iconSize: EntityListItemStyle.leadingIconSize(mode),
        accent: featureAccent,
        accentAlpha: EntityListItemStyle.leadingAccentAlpha,
        compact: _compact,
      ),
    );
  }

  Widget _textColumn(BuildContext context) {
    return Builder(
      builder: (context) {
        final colors = EntityListItemColors.of(context);
        final textTheme = Theme.of(context).textTheme;
        final titleText = Text(
          title,
          style: (_compact ? textTheme.titleSmall : textTheme.titleMedium)
              ?.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.primaryText,
              ),
          // A detailed row wraps a long name rather than hide part of it, as
          // the site rows always did; a compact row keeps to one line.
          maxLines: _compact ? 1 : null,
          overflow: _compact ? TextOverflow.ellipsis : null,
        );
        // The label stands in for the title only when it names it; a title
        // slot set to another field (a depth, an email) is still read.
        final described = semanticsLabel?.contains(title) ?? false;
        final titleLine = LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: described
                          ? ExcludeSemantics(child: titleText)
                          : titleText,
                    ),
                    if (titleBadges.isNotEmpty) ...[
                      const SizedBox(width: Spacing.s4),
                      // The badges keep their own width up to a share of the
                      // line; past it, the ones that do not fit fold into "+N"
                      // so the title always keeps room (a narrow phone in
                      // selection mode, a long translated tag).
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth:
                              constraints.maxWidth *
                              EntityListItemStyle.titleBadgesMaxWidthFraction,
                        ),
                        // The overflow row fills the width it is offered;
                        // IntrinsicWidth offers it just its badges' width.
                        child: IntrinsicWidth(
                          child: OneLineOverflowRow(
                            spacing: Spacing.s4,
                            overflowBuilder: (context, hidden) => Text(
                              '+$hidden',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(color: colors.secondaryText),
                            ),
                            children: titleBadges,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: Spacing.s8),
                // A long date or status may take part of the line, never so
                // much that the title loses its place.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth:
                        constraints.maxWidth *
                        EntityListItemStyle.trailingMaxWidthFraction,
                  ),
                  child: trailing!,
                ),
              ],
            ],
          ),
        );
        final subtitleStyle =
            (_compact ? textTheme.bodySmall : textTheme.bodyMedium)?.copyWith(
              color: colors.secondaryText,
            );
        final lines = _compact
            ? _compactLines(subtitleStyle)
            : _detailedLines(subtitleStyle);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [titleLine, lines],
        );
      },
    );
  }

  Widget _subtitle(TextStyle? style, {required int maxLines}) =>
      DefaultTextStyle.merge(
        style: style,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        child: IconTheme.merge(
          data: IconThemeData(color: style?.color),
          child: subtitle!,
        ),
      );

  Widget _detailedLines(TextStyle? subtitleStyle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (subtitle != null) ...[
          const SizedBox(height: Spacing.s2),
          _subtitle(subtitleStyle, maxLines: 2),
        ],
        if (stats.isNotEmpty || statBadges.isNotEmpty) ...[
          const SizedBox(height: Spacing.s4),
          Row(
            // Badges stay on the first stat line when the stats wrap, rather
            // than floating between the lines.
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: Spacing.s12,
                  runSpacing: Spacing.s4,
                  children: [
                    for (final stat in stats) EntityListStatView(stat: stat),
                  ],
                ),
              ),
              if (statBadges.isNotEmpty) ...[
                const SizedBox(width: Spacing.s8),
                // Badges take what the stats leave, up to half the line, so a
                // long run of them collapses (a badge row's own "+N") rather
                // than pushing off the row.
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: _StatBadges(badges: statBadges),
                  ),
                ),
              ],
            ],
          ),
        ],
        for (final part in footer) ...[
          const SizedBox(height: Spacing.s6),
          part,
        ],
      ],
    );
  }

  Widget _compactLines(TextStyle? subtitleStyle) {
    final shown = stats.take(EntityListItemStyle.compactMaxStats).toList();
    if (subtitle == null && shown.isEmpty && statBadges.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s2),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          // Stats and badges keep their own width up to a share of the
          // line, so short figures never ellipsize to leave room the badges
          // do not use; the subtitle takes what is left.
          final statsLine = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, stat) in shown.indexed) ...[
                if (i > 0) const SizedBox(width: Spacing.s12),
                Flexible(child: EntityListStatView(stat: stat)),
              ],
            ],
          );
          return Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    // The figures outrank the place on a compact line: the
                    // stats may take most of what the badges leave.
                    if (subtitle != null)
                      Flexible(
                        flex: _compactSubtitleFlex,
                        child: _subtitle(subtitleStyle, maxLines: 1),
                      ),
                    if (subtitle != null && shown.isNotEmpty)
                      const SizedBox(width: Spacing.s12),
                    if (shown.isNotEmpty)
                      Flexible(flex: _compactStatsFlex, child: statsLine),
                  ],
                ),
              ),
              if (statBadges.isNotEmpty) ...[
                const SizedBox(width: Spacing.s8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: width * _compactBadgesMaxWidthFraction,
                  ),
                  child: _StatBadges(badges: statBadges),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// A row's stat badges on one line: the earlier ones yield room (a dive
/// type row folds into its own "+N"), and the last of several keeps its full
/// size, as the dive mode badge must. A lone badge yields too.
class _StatBadges extends StatelessWidget {
  const _StatBadges({required this.badges});

  final List<Widget> badges;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, badge) in badges.indexed) ...[
          if (i > 0) const SizedBox(width: Spacing.s4),
          if (badges.length == 1 || i < badges.length - 1)
            Flexible(child: badge)
          else
            badge,
        ],
      ],
    );
  }
}
