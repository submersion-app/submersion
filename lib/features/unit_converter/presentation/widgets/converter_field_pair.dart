import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/converter_number_field.dart';

/// The narrowest a field of a pair may be, at normal text size, before the
/// pair stacks. Off the spacing scale on purpose: it is a reading width, the
/// room "Your unit" and a one-line error need beside a short number.
const double kConverterPairedFieldMinWidth = 160;

/// Two converter fields of one quantity (bar and psi, L/min and cuft/min):
/// side by side when each gets a readable width at the current text size,
/// one above the other when not, so a long locale at large text wraps its
/// marker and errors instead of cutting them off.
class ConverterFieldPair extends StatelessWidget {
  const ConverterFieldPair({
    super.key,
    required this.first,
    required this.second,
  });

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    // The room a card needs grows as its label does. Scaled by how much the
    // label text itself grows, not as if 160 were a font size: Android 14 and
    // later scale large text nonlinearly, and a size near 160 barely moves
    // while the labels nearly double.
    final labelSize =
        ConverterNumberField.labelStyle(Theme.of(context))?.fontSize ??
        kDefaultFontSize;
    final growth =
        MediaQuery.textScalerOf(context).scale(labelSize) / labelSize;
    final minWidth = kConverterPairedFieldMinWidth * growth;
    return LayoutBuilder(
      builder: (context, constraints) {
        final sideBySide = (constraints.maxWidth - Spacing.s12) / 2 >= minWidth;
        if (sideBySide) {
          // One height for both, so a label that wraps in one card does not
          // leave the pair ragged.
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Spacing.s12,
              children: [
                Expanded(child: first),
                Expanded(child: second),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Spacing.s12,
          children: [first, second],
        );
      },
    );
  }
}
