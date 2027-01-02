import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/detail_row/copyable_detail_row.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row_group.dart';
import 'package:submersion/shared/widgets/detail_row/render_detail_row.dart';

/// A detail-page row: an optional leading icon and a label, then the value
/// right beside them rather than at the far edge (issue #3678).
///
/// Inside a [DetailRowGroup] the labels form one column as wide as the
/// group's widest label, so a card's values all start at the same place.
/// The column never takes more than [maxLabelShare] of the row; a longer
/// label wraps within it. The value starts at the column's end, aligned to
/// the start, and wraps within the rest of the row.
///
/// The row adds no semantics of its own: a caller that reads the row as
/// one node, or makes it a button, wraps it as before. The exception is a
/// row with a [copyValue], which reads as one "label: value" node and needs
/// no such wrapper: one would also swallow its copy button.
class DetailRow extends StatefulWidget {
  const DetailRow({
    super.key,
    required this.label,
    required this.value,
    this.labelStyle,
    this.icon,
    this.iconSize = 20,
    this.iconGap = 12,
    this.iconColor,
    this.padding = const EdgeInsets.symmetric(vertical: Spacing.s8),
    this.copyValue,
    this.valueOnOneLine = false,
  });

  /// A row whose value is plain text. A [copyable] row copies [value].
  DetailRow.text({
    Key? key,
    required String label,
    required String value,
    TextStyle? valueStyle,
    int? maxLines,
    TextOverflow? overflow,
    TextStyle? labelStyle,
    IconData? icon,
    double iconSize = 20,
    double iconGap = 12,
    Color? iconColor,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
      vertical: Spacing.s8,
    ),
    bool copyable = false,
  }) : this(
         key: key,
         label: label,
         value: Text(
           value,
           style: valueStyle,
           maxLines: maxLines,
           overflow: overflow,
         ),
         labelStyle: labelStyle,
         icon: icon,
         iconSize: iconSize,
         iconGap: iconGap,
         iconColor: iconColor,
         padding: padding,
         copyValue: copyable && canCopy(value) ? value : null,
       );

  /// Whether [value] has anything to copy: a blank value would only empty
  /// the clipboard.
  static bool canCopy(String value) => value.trim().isNotEmpty;

  /// The space between the label column and the value.
  static const double gap = 16;

  /// The most of the row's width the label column may take.
  static const double maxLabelShare = 0.4;

  /// The field name. An empty label leaves the cell blank, so the value of
  /// a continuation row lines up under the value above it. A group whose
  /// rows have no label at all has no gap either, so its values start at
  /// the edge.
  final String label;
  final Widget value;

  /// Defaults to `bodyMedium` in `onSurfaceVariant`.
  final TextStyle? labelStyle;

  /// Drawn before the label, inside the label column.
  final IconData? icon;
  final double iconSize;
  final double iconGap;

  /// Defaults to the primary colour.
  final Color? iconColor;
  final EdgeInsetsGeometry padding;

  /// Keeps the value on one line, for one that reads as a unit such as three
  /// temperatures: where it does not fit beside the label it goes below it,
  /// and shrinks only where a whole line is not enough.
  final bool valueOnOneLine;

  /// When set, the row can be copied, for a value worth pasting elsewhere
  /// such as a card or serial number (issue #3362). See [CopyableDetailRow].
  final String? copyValue;

  @override
  State<DetailRow> createState() => _DetailRowState();
}

class _DetailRowState extends State<DetailRow> {
  @override
  void initState() {
    super.initState();
    // A font that arrives after the first frame (a theme's font fetched at
    // runtime) changes the label's width, so measure it again.
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    super.dispose();
  }

  void _fontsChanged() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    var style = DefaultTextStyle.of(context).style.merge(
      widget.labelStyle ??
          theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
    );
    // Measured as Text renders it: bold under the Bold Text setting.
    if (MediaQuery.boldTextOf(context)) {
      style = style.merge(const TextStyle(fontWeight: FontWeight.bold));
    }

    // Measured while building, so every row of a group has reported its
    // width before any of them lays out.
    final painter = TextPainter(
      text: TextSpan(text: widget.label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    final textWidth = widget.label.isEmpty ? 0.0 : painter.width;
    final lineHeight = painter.preferredLineHeight;
    painter.dispose();

    final hasIcon = widget.icon != null;
    // The first line is as tall as the taller of the icon and a line of
    // text; whichever is shorter is centred on it.
    final firstLine = hasIcon
        ? math.max(lineHeight, widget.iconSize)
        : lineHeight;
    final textTop = (firstLine - lineHeight) / 2;

    final labelCell = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasIcon) ...[
          SizedBox(
            width: widget.iconSize,
            height: firstLine,
            child: Center(
              child: Icon(
                widget.icon,
                size: widget.iconSize,
                color: widget.iconColor ?? theme.colorScheme.primary,
              ),
            ),
          ),
          SizedBox(width: widget.iconGap),
        ],
        Flexible(
          child: Padding(
            padding: EdgeInsets.only(top: textTop),
            child: Text(widget.label, style: style),
          ),
        ),
      ],
    );

    final copyValue = widget.copyValue;
    final row = Padding(
      padding: widget.padding,
      child: DetailRowLayout(
        label: labelCell,
        value: Padding(
          padding: EdgeInsetsDirectional.only(
            top: textTop,
            end: copyValue == null ? 0 : CopyableDetailRow.buttonWidth,
          ),
          child: widget.valueOnOneLine
              ? FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.topStart,
                  child: widget.value,
                )
              : widget.value,
        ),
        column: DetailRowGroup.maybeOf(context),
        ownLabelWidth:
            textWidth + (hasIcon ? widget.iconSize + widget.iconGap : 0),
        gap: DetailRow.gap,
        maxLabelShare: DetailRow.maxLabelShare,
        valueOnOneLine: widget.valueOnOneLine,
      ),
    );
    if (copyValue == null) return row;

    final inset = widget.padding.resolve(Directionality.of(context));
    return CopyableDetailRow(
      copyValue: copyValue,
      semanticsLabel: '${widget.label}: $copyValue',
      buttonHeight: inset.top + firstLine + inset.bottom,
      child: row,
    );
  }
}
