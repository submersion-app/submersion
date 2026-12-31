import 'package:flutter/material.dart';

import 'package:submersion/core/text/fuzzy_match.dart';
import 'package:submersion/core/theme/spacing.dart';

/// The two lines of capitals at the foot of the data page, in the manner of
/// a passport's machine readable zone. Decoration only: nothing reads it, so
/// it is kept from a screen reader.
class PassportMachineStrip extends StatelessWidget {
  final String name;
  final String? level;
  final int dives;
  final int sites;

  const PassportMachineStrip({
    super.key,
    required this.name,
    required this.level,
    required this.dives,
    required this.sites,
  });

  static const int _width = 40;

  /// [text] as the strip spells it: unaccented capitals, filler between
  /// words, anything else dropped.
  static String _spell(String text) => foldForSearch(text.trim())
      .toUpperCase()
      .split(RegExp(r'\s+'))
      .map((word) => word.replaceAll(RegExp('[^A-Z0-9]'), ''))
      .where((word) => word.isNotEmpty)
      .join('<');

  static String _line(String text) =>
      text.padRight(_width, '<').substring(0, _width);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spelledLevel = _spell(level ?? '');
    final lines = [
      _line('D<<${_spell(name)}'),
      _line(
        '${spelledLevel.isEmpty ? '' : '$spelledLevel<<'}'
        '${dives}DIVES<<${sites}SITES',
      ),
    ];
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Spacing.s8,
        children: [
          Divider(height: 1, color: theme.colorScheme.outlineVariant),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              lines.join('\n'),
              textDirection: TextDirection.ltr,
              softWrap: false,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFamily: 'monospace',
                fontFamilyFallback: const ['Menlo', 'Consolas', 'Courier New'],
                letterSpacing: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
