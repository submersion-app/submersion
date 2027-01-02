import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Every read the Insights map makes follows the time slider (issue #6431).
///
/// The map has a filter of its own, `insightsMapFilterProvider`: the
/// Insights filter narrowed by the slider. A map read that takes the
/// Insights filter instead draws dives the slider has hidden, and its
/// numbers disagree with the layer beside it. Nothing else would notice, so
/// this reads the source.
void main() {
  final presentation = p.join('lib', 'features', 'insights', 'presentation');
  final providersDir = p.join(presentation, 'providers');

  String rel(String path) =>
      p.split(p.relative(path, from: presentation)).join('/');

  List<File> dartFiles(String dir) => [
    for (final f in Directory(dir).listSync(recursive: true))
      if (f is File && f.path.endsWith('.dart')) f,
  ];

  bool isMapProviders(String name) =>
      name.startsWith('insights_map_') ||
      name == 'site_map_measure_providers.dart';

  /// The map's own source, by path under `presentation/`.
  final mapSource = {
    for (final f in [
      ...dartFiles(p.join(presentation, 'map')),
      ...dartFiles(
        providersDir,
      ).where((f) => isMapProviders(p.basename(f.path))),
      File(p.join(presentation, 'pages', 'insights_map_page.dart')),
    ])
      rel(f.path): f.readAsStringSync(),
  };

  /// The files that may name the Insights filter or the Insights
  /// tap-through, and why.
  const allowed = {
    'providers/insights_map_time_providers.dart': 'builds the map filter',
    'pages/insights_map_page.dart': 'refits when the Insights filter changes',
    'map/open_map_dives.dart': "the map's one tap-through",
  };

  final direct = RegExp(r'\binsightsFilterProvider\b|\bopen\w*ChartDives\b');

  /// The files of [source] that reach past the map filter, outside [allowed].
  List<String> directUses(Map<String, String> source) => [
    for (final MapEntry(:key, :value) in source.entries)
      if (!allowed.containsKey(key) && direct.hasMatch(_code(value))) key,
  ];

  /// Providers declared outside the map whose body reads the Insights
  /// filter, itself or through the keep-alive helper the Insights cards
  /// share.
  Set<String> outsideFiltered() {
    final declaration = RegExp(
      r'^final (?:[\w<>?, ]+ )?(\w+Provider)\b',
      multiLine: true,
    );
    final reads = RegExp(
      r'\binsightsFilterProvider\b|\b_keepAliveWithExpiry\(ref\)',
    );
    final found = <String>{};
    for (final f in dartFiles(providersDir)) {
      final name = p.basename(f.path);
      if (isMapProviders(name) || name == 'insights_filter_provider.dart') {
        continue;
      }
      final code = _code(f.readAsStringSync());
      final starts = declaration.allMatches(code).toList();
      for (final (i, m) in starts.indexed) {
        final end = i + 1 < starts.length ? starts[i + 1].start : code.length;
        if (reads.hasMatch(code.substring(m.start, end))) found.add(m[1]!);
      }
    }
    // `awaitInsightsFilterCaches` reads this one: a date range reads no
    // cache, so what the Insights filter needs is what the map filter needs.
    found.remove('insightsFilterTablesProvider');
    return found;
  }

  List<String> indirectUses(Map<String, String> source, Set<String> outside) {
    final names = RegExp('\\b(${outside.join('|')})\\b');
    return [
      for (final MapEntry(:key, :value) in source.entries)
        for (final name in {
          for (final m in names.allMatches(_code(value))) m[1]!,
        })
          '$key reads $name',
    ];
  }

  test('no map file names the Insights filter or its tap-through', () {
    expect(mapSource.length, greaterThan(50), reason: 'the scan found the map');
    expect(
      directUses(mapSource),
      isEmpty,
      reason:
          'Read insightsMapFilterProvider (or mapScopeFilterProvider), and '
          'open dives through openMapDives, so the time slider is followed.',
    );
  });

  test('the page names the Insights filter only to listen to it', () {
    final page = _code(mapSource['pages/insights_map_page.dart']!);
    final uses = RegExp(r'\binsightsFilterProvider\b').allMatches(page).length;
    final listens = RegExp(
      r'ref\.listen\(\s*insightsFilterProvider\b',
    ).allMatches(page).length;
    expect(uses, listens);
    expect(RegExp(r'\bopen\w*ChartDives\b').hasMatch(page), isFalse);
  });

  test('no map file watches an outside provider that reads the Insights '
      'filter', () {
    final outside = outsideFiltered();
    expect(outside, contains('filteredDiveRecordsProvider'));
    expect(indirectUses(mapSource, outside), isEmpty);
  });

  test('the guard can fail', () {
    expect(directUses({'map/x.dart': 'ref.watch(insightsFilterProvider)'}), [
      'map/x.dart',
    ]);
    expect(directUses({'map/x.dart': 'openChartDives(context)'}), [
      'map/x.dart',
    ]);
    expect(
      directUses({'map/x.dart': '/// See insightsFilterProvider.'}),
      isEmpty,
    );
    expect(
      indirectUses({
        'map/x.dart': 'ref.watch(filteredDiveRecordsProvider.future)',
      }, outsideFiltered()),
      ['map/x.dart reads filteredDiveRecordsProvider'],
    );
  });
}

/// [source] without its comments and imports: a doc comment may name what
/// the code must not read.
String _code(String source) => source
    .split('\n')
    .where((l) => !l.trimLeft().startsWith(RegExp(r'//|import ')))
    .join('\n');
