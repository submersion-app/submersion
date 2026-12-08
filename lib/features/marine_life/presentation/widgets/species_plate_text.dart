import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;

import 'package:submersion/core/theme/spacing.dart';

/// The text over a species plate (issue #5531): the common name, the
/// scientific name, the dive count and, in a Trip or Site grouping, the
/// First seen here marker.
///
/// The plate's height never changes with the text, so when the lines do not
/// fit in [maxHeight] they are dropped in a fixed order: the scientific name,
/// then the name's second line, then the marker. The name and the dive count
/// always stay; anything still too tall is clipped rather than overflowing.
class SpeciesPlateText extends StatelessWidget {
  const SpeciesPlateText({
    super.key,
    required this.name,
    this.scientificName,
    required this.divesLabel,
    this.markerLabel,
    required this.color,
    required this.maxHeight,
  });

  final String name;
  final String? scientificName;
  final String divesLabel;
  final String? markerLabel;
  final Color color;

  /// The most the text block may take, its padding included.
  final double maxHeight;

  /// Space between the lines' block and the plate's edges.
  static const padding = EdgeInsetsDirectional.fromSTEB(
    Spacing.s8,
    0,
    Spacing.s8,
    Spacing.s8,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Measured as drawn: a Text draws the ambient style merged with its own,
    // with the ambient height behaviour.
    final ambient = DefaultTextStyle.of(context);
    TextStyle styled(TextStyle? style) =>
        ambient.style.merge(style).copyWith(color: color);
    final nameStyle = styled(theme.textTheme.titleSmall);
    final smallStyle = styled(theme.textTheme.bodySmall);
    final scientificStyle = smallStyle.copyWith(fontStyle: FontStyle.italic);
    final markerStyle = styled(theme.textTheme.labelSmall);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - padding.horizontal).clamp(
          0.0,
          double.infinity,
        );
        final scaler = MediaQuery.textScalerOf(context);
        final direction = Directionality.of(context);
        double height(String text, TextStyle? style, int lines) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            maxLines: lines,
            ellipsis: '…',
            textScaler: scaler,
            textDirection: direction,
            textHeightBehavior: ambient.textHeightBehavior,
          )..layout(maxWidth: width);
          final h = painter.height;
          painter.dispose();
          return h;
        }

        final scientific = scientificName;
        final marker = markerLabel;
        // Each line measured once; the layouts only add them up.
        final nameHeights = {
          1: height(name, nameStyle, 1),
          2: height(name, nameStyle, 2),
        };
        final scientificHeight = scientific == null
            ? 0.0
            : height(scientific, scientificStyle, 1);
        final divesHeight = height(divesLabel, smallStyle, 1);
        final markerHeight = marker == null
            ? 0.0
            : height(marker, markerStyle, 1);
        // From the fullest layout to the barest: the first that fits wins.
        final layouts = <_Lines>[
          _Lines(nameLines: 2, scientific: scientific, marker: marker),
          _Lines(nameLines: 2, marker: marker),
          _Lines(nameLines: 1, marker: marker),
          const _Lines(nameLines: 1),
        ];
        double heightOf(_Lines l) =>
            padding.vertical +
            nameHeights[l.nameLines]! +
            (l.scientific == null ? 0 : scientificHeight) +
            divesHeight +
            (l.marker == null ? 0 : markerHeight);
        final lines = layouts.firstWhere(
          (l) => heightOf(l) <= maxHeight,
          orElse: () => layouts.last,
        );
        // Clipped rather than overflowing when even the barest layout is
        // too tall (a very narrow plate at a very large text size): from the
        // top, so the dive count at the foot is what stays.
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: ClipRect(
            child: OverflowBox(
              fit: OverflowBoxFit.deferToChild,
              maxHeight: double.infinity,
              alignment: AlignmentDirectional.bottomStart,
              child: Padding(
                padding: padding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: lines.nameLines,
                      overflow: TextOverflow.ellipsis,
                      style: nameStyle,
                    ),
                    if (lines.scientific != null)
                      Text(
                        lines.scientific!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: scientificStyle,
                      ),
                    Text(
                      divesLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: smallStyle,
                    ),
                    if (lines.marker != null)
                      Text(
                        lines.marker!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: markerStyle,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Lines {
  const _Lines({required this.nameLines, this.scientific, this.marker});

  final int nameLines;
  final String? scientific;
  final String? marker;
}
