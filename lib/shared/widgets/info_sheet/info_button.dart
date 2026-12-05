import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_content.dart';
import 'package:submersion/shared/widgets/info_sheet/info_sheet.dart';

export 'package:submersion/shared/widgets/info_sheet/info_content.dart';

/// The discreet "i" at the far right of a card header.
///
/// [content] runs when the icon is tapped, not when the card builds, so the
/// sheet lists what the card shows at that moment.
class InfoButton extends StatelessWidget {
  const InfoButton({super.key, required this.title, required this.content});

  /// The card's title, read out as "About {title}".
  final String title;

  final InfoContentBuilder content;

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.info_button_semantics(title);
    // The tooltip stays out of semantics: the icon's label already says it,
    // and a screen reader would read it twice.
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: IconButton(
        icon: Icon(
          Icons.info_outline,
          size: _infoIconSize,
          color: Theme.of(context).colorScheme.outline,
          semanticLabel: label,
        ),
        constraints: const BoxConstraints(
          minWidth: _infoButtonBox,
          minHeight: _infoButtonBox,
        ),
        padding: EdgeInsets.zero,
        onPressed: () => showInfoSheet(context, content(context)),
      ),
    );
  }
}

/// The [InfoButton]'s box and icon sizes, which set how far the icon sits
/// inside the box on each side.
const double _infoButtonBox = 48;
const double _infoIconSize = 18;
const double _infoIconInset = (_infoButtonBox - _infoIconSize) / 2;

/// How far in from its block's end edge [InfoCorner]'s icon reaches: the
/// slot sits [_infoIconInset] in and its icon ends flush with the slot's end.
/// Content that runs under the corner stops short of this.
const double kInfoCornerIconReach = _infoIconInset + _infoIconSize;

/// An [InfoButton] for a header row, laid out [height] tall so the row keeps
/// its height.
///
/// The icon sits flush with the slot's end, so it lines up with the content
/// edge of the card it heads, in the card's top end corner (issue #5242). The
/// 48 px button overflows the slot around it, so its splash and focus ring look
/// as usual; taps land within the slot's [width] and [height], the title line
/// the icon sits on.
class HeaderInfoButton extends StatelessWidget {
  const HeaderInfoButton({
    super.key,
    required this.title,
    required this.content,
    this.height = 24,
    this.width = 48,
    this.centred = false,
    this.endGap = 0,
  });

  final String title;
  final InfoContentBuilder content;

  /// The height of the header's title line.
  final double height;

  /// The slot's width: 48 by default, which also keeps the icon clear of the
  /// title before it. The icon ends at the slot's end edge unless [centred].
  final double width;

  /// Whether the icon sits in the middle of the slot instead of at its end:
  /// for a slot that leads a row, such as a chart legend's, where the icon
  /// heads what follows it rather than closing a card's header.
  final bool centred;

  /// Room the slot keeps after the icon, for a control that follows it in
  /// the row, such as an expand arrow. Taps there open the sheet, as they did
  /// on the button before its icon moved to the slot's edge, and a gap of
  /// [Spacing.s16] holds the button's splash clear of that control.
  final double endGap;

  /// The slot width that ends the icon where a centred icon in a
  /// [buttonBox]-wide box would leave off its box, so a row of equal compact
  /// buttons keeps its gaps while the icon takes the row's end.
  static double endAlignedWidth(double buttonBox) =>
      (buttonBox + _infoIconSize) / 2;

  @override
  Widget build(BuildContext context) {
    // The button sits at the slot's end, so it leaves the start of a wide
    // slot uncovered. The slot answers those taps itself rather than passing
    // them to the row behind it (a section header's expand toggle, say); the
    // button keeps the taps on its own box, and its semantics.
    // The pointer shows a tap there as over the button itself.
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () => showInfoSheet(context, content(context)),
        child: SizedBox(
          width: width + endGap,
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              PositionedDirectional(
                start: centred ? (width - _infoButtonBox) / 2 : null,
                end: centred ? null : endGap - _infoIconInset,
                top: (height - _infoButtonBox) / 2,
                width: _infoButtonBox,
                height: _infoButtonBox,
                child: InfoButton(title: title, content: content),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A header's [title] with its info icon at the end, the title taking the
/// rest of the row. Without [info] it returns [title] alone.
class InfoTitleRow extends StatelessWidget {
  const InfoTitleRow({
    super.key,
    required this.title,
    required this.label,
    required this.info,
    this.height = 24,
  });

  /// The header's title widget, usually its text.
  final Widget title;

  /// The name the icon is read out with, "About {label}".
  final String label;

  final InfoContentBuilder? info;

  /// The height of the title line, passed to [HeaderInfoButton].
  final double height;

  @override
  Widget build(BuildContext context) {
    final builder = info;
    if (builder == null) return title;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: title),
        HeaderInfoButton(title: label, content: builder, height: height),
      ],
    );
  }
}

/// Puts an info icon in the top end corner of a block with no header of its
/// own, such as a grid of stat tiles. Without [info] it returns [child].
class InfoCorner extends StatelessWidget {
  const InfoCorner({
    super.key,
    required this.title,
    required this.child,
    this.info,
  });

  final String title;
  final Widget child;
  final InfoContentBuilder? info;

  @override
  Widget build(BuildContext context) {
    final builder = info;
    if (builder == null) return child;
    return Stack(
      children: [
        child,
        // Inset by the icon's inset in its button, so the icon stays clear of
        // the corner and the button's splash and focus ring stay within the
        // block's end edge. They still reach above its top edge, as the
        // 48 px button is taller than the 24 px slot.
        PositionedDirectional(
          top: 0,
          end: _infoIconInset,
          child: HeaderInfoButton(title: title, content: builder),
        ),
      ],
    );
  }
}
