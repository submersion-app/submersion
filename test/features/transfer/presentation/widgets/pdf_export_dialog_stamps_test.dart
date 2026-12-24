import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/pdf_templates.dart';
import 'package:submersion/features/transfer/presentation/widgets/pdf_export_dialog.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// #6013: a dive center's saved stamp fills the Official Stamp boxes only
/// when the diver turns that on in the export sheet.
void main() {
  Future<ValueGetter<Object?>> open(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    Size size = const Size(800, 1600),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Object? result = #pending;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await PdfExportDialog.show(context);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return () => result;
  }

  Finder row(String title) => find.widgetWithText(SwitchListTile, title);
  final areas = row('Include Verification Areas');
  final stamps = row('Print Dive Center Stamps');

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('starts off, and waits for the boxes it fills', (tester) async {
    final result = await open(tester);

    expect(tester.widget<SwitchListTile>(stamps).value, isFalse);
    expect(tester.widget<SwitchListTile>(stamps).onChanged, isNull);

    await tap(tester, areas);
    expect(tester.widget<SwitchListTile>(stamps).value, isFalse);
    expect(tester.widget<SwitchListTile>(stamps).onChanged, isNotNull);

    await tap(tester, find.text('Export PDF'));
    final options = result() as PdfExportOptions;
    expect(options.includeVerificationAreas, isTrue);
    expect(options.printCenterStamps, isFalse);
  });

  testWidgets('returns the choice to print the stamps', (tester) async {
    final result = await open(tester);

    await tap(tester, areas);
    await tap(tester, stamps);
    await tap(tester, find.text('Export PDF'));

    final options = result() as PdfExportOptions;
    expect(options.includeVerificationAreas, isTrue);
    expect(options.printCenterStamps, isTrue);
  });

  testWidgets('turning the boxes off again takes the stamps with them', (
    tester,
  ) async {
    final result = await open(tester);

    await tap(tester, areas);
    await tap(tester, stamps);
    await tap(tester, areas);
    expect(tester.widget<SwitchListTile>(stamps).value, isFalse);
    expect(tester.widget<SwitchListTile>(stamps).onChanged, isNull);

    await tap(tester, find.text('Export PDF'));
    expect((result() as PdfExportOptions).printCenterStamps, isFalse);
  });

  testWidgets('only the Detailed template offers it', (tester) async {
    final result = await open(tester);

    await tap(tester, areas);
    await tap(tester, stamps);
    await tap(tester, find.text('Simple'));
    expect(stamps, findsNothing);

    await tap(tester, find.text('Export PDF'));
    expect((result() as PdfExportOptions).printCenterStamps, isFalse);
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('fits a narrow phone in ${locale.languageCode}', (
      tester,
    ) async {
      await open(tester, locale: locale, size: const Size(320, 1800));

      final l10n = lookupAppLocalizations(locale);
      expect(tester.takeException(), isNull);
      expect(row(l10n.transfer_pdfExport_printCenterStamps), findsOneWidget);
    });
  }
}
