import 'package:flutter/widgets.dart';

import 'package:submersion/features/equipment/domain/services/gear_display_names.dart';

/// The line under a gear alert's name: what tells the item apart from
/// same-named gear, then the service due (issue #5622).
///
/// The marks are what tell two items apart, and a serial often differs only
/// in its last characters, so they are never cut: when the line is short,
/// the service type gives way first, and marks longer than the whole line
/// wrap onto a second one.
class GearMarksLine extends StatelessWidget {
  /// The worded marks (`S/N 4711`, `P2`).
  final String marks;

  /// The service due; null or blank draws the marks alone.
  final String? serviceKind;

  /// Merged over the ambient text style.
  final TextStyle? style;

  const GearMarksLine({
    required this.marks,
    this.serviceKind,
    this.style,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final textStyle = DefaultTextStyle.of(context).style.merge(style);
    final kind = serviceKind?.trim() ?? '';
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: marks, style: textStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final fits = painter.width <= box.maxWidth;
        painter.dispose();
        if (!fits) {
          // Longer than the whole line: wrapped whole, the type left out.
          return Text(marks, style: textStyle);
        }
        if (kind.isEmpty) {
          return Text(marks, style: textStyle, maxLines: 1, softWrap: false);
        }
        return Row(
          children: [
            Text(marks, style: textStyle, maxLines: 1, softWrap: false),
            Expanded(
              child: Text(
                '$gearNameSeparator$kind',
                style: textStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );
      },
    );
  }
}
