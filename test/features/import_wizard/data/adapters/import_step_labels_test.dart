import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/import_wizard/data/adapters/universal_adapter.dart';
import 'package:submersion/features/import_wizard/domain/adapters/localized_import_title.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Issue #5945: the import wizards showed their step labels and the file
/// import's title in English in every language.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));

  Future<UniversalAdapter> buildAdapter(
    WidgetTester tester, {
    String? displayName,
  }) async {
    late UniversalAdapter adapter;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              adapter = displayName == null
                  ? UniversalAdapter(ref: ref)
                  : UniversalAdapter(ref: ref, displayName: displayName);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    return adapter;
  }

  testWidgets('file import steps are named in the diver\'s language', (
    tester,
  ) async {
    final adapter = await buildAdapter(tester);
    final steps = adapter.acquisitionSteps;

    expect(
      [for (final s in steps) s.labelFor(en)],
      [for (final s in steps) s.label],
    );
    expect(
      [for (final s in steps) s.labelFor(de)],
      [
        de.universalImport_step_selectFile,
        de.universalImport_step_confirmSource,
        de.universalImport_step_mapFields,
        de.universalImport_step_divers,
        de.universalImport_step_photos,
      ],
    );
  });

  testWidgets('a plain file import shows the translated title but stores '
      'the English name', (tester) async {
    final adapter = await buildAdapter(tester);

    expect(adapter.displayName, UniversalAdapter.defaultDisplayName);
    expect(importWizardTitle(adapter, de), de.universalImport_title);
  });

  testWidgets('a file import with its own name keeps that name', (
    tester,
  ) async {
    final adapter = await buildAdapter(tester, displayName: 'divelogs.de');

    expect(importWizardTitle(adapter, de), 'divelogs.de');
  });

  test('every import adapter step has a translated label', () {
    final dir = Directory(
      p.join('lib', 'features', 'import_wizard', 'data', 'adapters'),
    );
    final missing = <String>[];
    for (final file in dir.listSync().whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (!RegExp(r"^\s*label: '").hasMatch(lines[i])) continue;
        final next = i + 1 < lines.length ? lines[i + 1] : '';
        if (!next.trimLeft().startsWith('localizedLabel:')) {
          missing.add('${p.basename(file.path)}:${i + 1}');
        }
      }
    }
    expect(missing, isEmpty, reason: 'steps without localizedLabel');
  });
}
