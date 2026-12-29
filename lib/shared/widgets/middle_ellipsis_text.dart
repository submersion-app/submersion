import 'package:flutter/material.dart';

/// One line of text cut in the middle when it does not fit, keeping its end.
///
/// For file names: the number and extension that tell two files apart are at
/// the end, where `TextOverflow.ellipsis` cuts.
class MiddleEllipsisText extends StatelessWidget {
  const MiddleEllipsisText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  static const _ellipsis = '\u2026';

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Text(
      _fitted(context, constraints.maxWidth),
      style: style,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.clip,
      // Read out whole, however much of it shows.
      semanticsLabel: text,
    ),
  );

  /// The most of [text] that fits in [maxWidth], as much from its end as from
  /// its start.
  String _fitted(BuildContext context, double maxWidth) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    final effective = DefaultTextStyle.of(context).style.merge(style);
    bool fits(String candidate) {
      painter
        ..text = TextSpan(text: candidate, style: effective)
        ..layout();
      return painter.width <= maxWidth;
    }

    try {
      if (fits(text)) return text;
      final letters = text.characters;
      String keeping(int count) {
        final head = count ~/ 2;
        return '${letters.take(head)}$_ellipsis'
            '${letters.takeLast(count - head)}';
      }

      var low = 0;
      var high = letters.length - 1;
      while (low < high) {
        final middle = (low + high + 1) ~/ 2;
        if (fits(keeping(middle))) {
          low = middle;
        } else {
          high = middle - 1;
        }
      }
      return keeping(low);
    } finally {
      painter.dispose();
    }
  }
}
