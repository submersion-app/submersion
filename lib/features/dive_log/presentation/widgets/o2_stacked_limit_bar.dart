import 'package:flutter/material.dart';

/// One oxygen total in the profile panel: a header with the label and the
/// value, a [O2StackedLimitBar], and a footer that names what came before
/// the dive and what the dive added.
///
/// Shared by the panel's OTU and ESOT rows, so the bars that follow the
/// profile cursor look and move alike.
class O2StackedLimitSection extends StatelessWidget {
  final String label;

  /// The value at the header's right edge, such as "50 / 250 / 500 ESOT".
  final String headerValue;

  /// The colour of [headerValue] and of the bar's total.
  final Color color;

  /// What a screen reader announces for the whole section.
  final String semanticsLabel;

  /// The footer's left text, what came before the dive.
  final String priorLabel;

  /// The footer's right text, what the dive added.
  final String addedLabel;

  final double totalFraction;
  final double priorFraction;
  final double? cursorFraction;

  const O2StackedLimitSection({
    super.key,
    required this.label,
    required this.headerValue,
    required this.color,
    required this.semanticsLabel,
    required this.priorLabel,
    required this.addedLabel,
    required this.totalFraction,
    required this.priorFraction,
    this.cursorFraction,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final footerStyle = textTheme.labelSmall?.copyWith(
      fontSize: 11,
      color: colorScheme.onSurfaceVariant,
    );

    return Semantics(
      label: semanticsLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                headerValue,
                style: textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          O2StackedLimitBar(
            totalColor: color,
            totalFraction: totalFraction,
            priorFraction: priorFraction,
            cursorFraction: cursorFraction,
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: Text(priorLabel, style: footerStyle)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  addedLabel,
                  style: footerStyle,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A bar of up to four layers, each a fraction of the bar's full width (the
/// limit):
///   1. the background track
///   2. the total, in [totalColor]
///   3. what the dive has added up to the profile cursor, from where the
///      prior part ends, in the primary colour
///   4. what came before the dive, always on top
class O2StackedLimitBar extends StatelessWidget {
  /// Keys for the layers, so tests can measure them.
  static const totalKey = ValueKey('o2-stacked-total');
  static const cursorKey = ValueKey('o2-stacked-cursor');
  static const priorKey = ValueKey('o2-stacked-prior');

  static const double height = 16;

  final Color totalColor;
  final double totalFraction;
  final double priorFraction;

  /// What the dive has added at the cursor, as a fraction of the limit;
  /// null when the cursor is not on the profile.
  final double? cursorFraction;

  const O2StackedLimitBar({
    super.key,
    required this.totalColor,
    required this.totalFraction,
    required this.priorFraction,
    this.cursorFraction,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final total = totalFraction.clamp(0.0, 1.0);
    final prior = priorFraction.clamp(0.0, 1.0);
    final cursor = cursorFraction?.clamp(0.0, 1.0 - prior);

    return ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(5)),
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Stack(
              children: [
                Container(
                  width: width,
                  height: height,
                  color: colorScheme.surfaceContainerHighest,
                ),
                Container(
                  key: totalKey,
                  width: width * total,
                  height: height,
                  color: totalColor,
                ),
                if (cursor != null && cursor > 0)
                  Positioned(
                    left: width * prior,
                    child: Container(
                      key: cursorKey,
                      width: width * cursor,
                      height: height,
                      color: colorScheme.primary,
                    ),
                  ),
                if (prior > 0)
                  Container(
                    key: priorKey,
                    width: width * prior,
                    height: height,
                    color: Colors.blueGrey,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
