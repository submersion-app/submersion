import 'package:flutter/material.dart';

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

  /// The size of the "i" itself.
  static const double iconSize = 18;

  /// The button's square tap target.
  static const double buttonSize = 48;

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
          size: iconSize,
          color: Theme.of(context).colorScheme.outline,
          semanticLabel: label,
        ),
        constraints: const BoxConstraints(
          minWidth: buttonSize,
          minHeight: buttonSize,
        ),
        padding: EdgeInsets.zero,
        onPressed: () => showInfoSheet(context, content(context)),
      ),
    );
  }
}

/// An [InfoButton] for a header row, laid out [height] tall so the row keeps
/// its height.
///
/// The 48 px button overflows the slot, so its splash and focus ring look as
/// usual; taps land within the slot's [width] and [height], the title line the
/// icon sits on.
///
/// With [flushEnd] the "i" is drawn against the end of its slot, so a card
/// header that ends with it puts the icon in the card's top end corner, on
/// the line its content starts and ends on, rather than half a button
/// further in (issue #5242). The slot then gives up the room the icon would
/// have kept beyond it, and taps still land anywhere in what is left.
class HeaderInfoButton extends StatelessWidget {
  const HeaderInfoButton({
    super.key,
    required this.title,
    required this.content,
    this.height = 24,
    this.width = InfoButton.buttonSize,
    this.flushEnd = false,
  }) : assert(width <= InfoButton.buttonSize);

  final String title;
  final InfoContentBuilder content;

  /// The height of the header's title line.
  final double height;

  /// The slot's width: 48 by default, or a row's shared control width where
  /// the header lines up a set of equal icon buttons.
  final double width;

  /// Draw the icon against the end of the slot, for the last thing in a
  /// card's header.
  final bool flushEnd;

  @override
  Widget build(BuildContext context) {
    if (!flushEnd) {
      return SizedBox(
        width: width,
        height: height,
        child: OverflowBox(
          maxWidth: InfoButton.buttonSize,
          maxHeight: InfoButton.buttonSize,
          child: InfoButton(title: title, content: content),
        ),
      );
    }
    // The slot ends where the icon does: it drops the room the centred icon
    // left after itself.
    final slot = (width + InfoButton.iconSize) / 2;
    // The button keeps its size and runs past the slot's end, its centre
    // half an icon in from it.
    final buttonStart =
        slot - InfoButton.iconSize / 2 - InfoButton.buttonSize / 2;
    return SizedBox(
      width: slot,
      height: height,
      child: OverflowBox(
        maxWidth: InfoButton.buttonSize,
        maxHeight: InfoButton.buttonSize,
        alignment: AlignmentDirectional(
          2 * buttonStart / (slot - InfoButton.buttonSize) - 1,
          0,
        ),
        child: InfoButton(title: title, content: content),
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
    this.flushEnd = false,
  });

  /// The header's title widget, usually its text.
  final Widget title;

  /// The name the icon is read out with, "About {label}".
  final String label;

  final InfoContentBuilder? info;

  /// The height of the title line, passed to [HeaderInfoButton].
  final double height;

  /// Passed to [HeaderInfoButton]: the icon ends where the row does.
  final bool flushEnd;

  @override
  Widget build(BuildContext context) {
    final builder = info;
    if (builder == null) return title;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: title),
        HeaderInfoButton(
          title: label,
          content: builder,
          height: height,
          flushEnd: flushEnd,
        ),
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
        PositionedDirectional(
          top: 0,
          end: 0,
          child: HeaderInfoButton(title: title, content: builder),
        ),
      ],
    );
  }
}
