import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../../architecture/spacing_literal_scanner.dart';

/// The Trim Calculator's widgets, and the rig editor it shares with the
/// Weight Calculator, take spacing, radii and colours from the theme
/// (docs/developer/ui-conventions.md; issue #5249).
void main() {
  final files = [
    ...Directory(p.join('lib', 'features', 'trim_calculator', 'presentation'))
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        // Generated artwork: path data, not layout.
        .where((f) => !f.path.endsWith('.gen.dart')),
    for (final name in ['plan_rig_profile_fields.dart', 'rig_composer.dart'])
      File(
        p.join(
          'lib',
          'features',
          'weight_planner',
          'presentation',
          'widgets',
          name,
        ),
      ),
  ];

  test('no spacing or radius is written as a bare number', () {
    final found = scanForSpacingLiterals(files: files, relativize: p.relative);
    expect([
      for (final l in found) '${l.file}:${l.line} ${l.call} ${l.value}',
    ], isEmpty);
  });

  test('no colour is written as a literal', () {
    final literal = RegExp(r'\bColors\.\w+|\bColor\(0x');
    final found = [
      for (final f in files)
        for (final (i, line) in f.readAsLinesSync().indexed)
          if (!line.trimLeft().startsWith('//') && literal.hasMatch(line))
            '${p.relative(f.path)}:${i + 1} ${line.trim()}',
    ];
    expect(found, isEmpty);
  });
}
