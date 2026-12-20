// Confirm Source names what was detected in the diver's language, for a sure
// and for an uncertain detection alike (issue #5945).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/universal_import/data/models/detection_result.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/presentation/providers/universal_import_providers.dart';
import 'package:submersion/features/universal_import/presentation/widgets/source_confirmation_step.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

Future<void> _pumpWith(WidgetTester tester, DetectionResult detection) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(container.dispose);
  container.read(universalImportNotifierProvider.notifier).state = container
      .read(universalImportNotifierProvider)
      .copyWith(detectionResult: detection);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        locale: Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SourceConfirmationStep()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final de = lookupAppLocalizations(const Locale('de'));

  testWidgets('names a sure detection in German', (tester) async {
    const detection = DetectionResult(
      format: ImportFormat.diveMateDdb,
      sourceApp: SourceApp.diveMate,
      confidence: 0.95,
    );

    await _pumpWith(tester, detection);

    expect(
      find.text(de.universalImport_detected_format('DiveMate')),
      findsWidgets,
    );
    expect(find.textContaining('Detected'), findsNothing);
  });

  testWidgets('names an uncertain detection in German', (tester) async {
    const detection = DetectionResult(
      format: ImportFormat.uddf,
      sourceApp: SourceApp.shearwater,
      confidence: 0.5,
    );

    await _pumpWith(tester, detection);

    final described = de.universalImport_detected_appFormat(
      'Shearwater',
      'UDDF',
    );
    expect(find.text(described), findsWidgets);
    expect(
      find.bySemanticsLabel(
        de.universalImport_semantics_sourceUncertain(described),
      ),
      findsOneWidget,
    );
  });
}
