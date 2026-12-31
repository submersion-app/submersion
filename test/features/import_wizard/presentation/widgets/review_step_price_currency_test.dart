import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/import_wizard/domain/adapters/import_source_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_wizard_providers.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/import_currency_notice.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/review_step.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

// Issue #6235: the review step names the currency a file's prices are read
// in and lets the diver change it for this import.

class _Adapter extends Fake implements ImportSourceAdapter {
  @override
  Set<DuplicateAction> duplicateActionsFor(ImportEntityType type) => const {
    DuplicateAction.skip,
  };
}

ImportBundle _bundle(String? currency) => ImportBundle(
  source: const ImportSourceInfo(
    type: ImportSourceType.universal,
    displayName: 'File Import',
  ),
  groups: const {
    ImportEntityType.equipment: EntityGroup(
      items: [EntityItem(title: 'Regulator', subtitle: '')],
    ),
  },
  priceCurrency: currency,
);

void main() {
  late ImportWizardNotifier notifier;

  Future<void> pump(
    WidgetTester tester,
    String? currency, {
    Size size = const Size(1000, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    notifier = ImportWizardNotifier(_Adapter())..setBundle(_bundle(currency));
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          importWizardNotifierProvider.overrideWith((ref) => notifier),
          nextDiveNumberProvider.overrideWith((ref) async => 1),
        ].cast(),
        child: ReviewStep(onImport: () {}),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('says the currency, and the pick replaces it', (tester) async {
    await pump(tester, 'USD');
    expect(find.textContaining('imported as USD'), findsOneWidget);

    await tester.tap(find.byKey(const Key('import_price_currency_change')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('currency-picker-EUR')));
    await tester.pumpAndSettle();

    expect(find.textContaining('imported as EUR'), findsOneWidget);
    expect(notifier.state.bundle!.priceCurrency, 'EUR');
    expect(notifier.state.bundle!.groups, hasLength(1));
  });

  testWidgets('the pick stays when the bundle is built again', (tester) async {
    await pump(tester, 'USD');
    notifier.setPriceCurrency('EUR');

    notifier.setBundle(_bundle('USD'));
    expect(notifier.state.bundle!.priceCurrency, 'EUR');

    // Nothing to ask about in this one.
    notifier.setBundle(_bundle(null));
    expect(notifier.state.bundle!.priceCurrency, isNull);

    // A new import starts with the default again.
    notifier
      ..reset()
      ..setBundle(_bundle('USD'));
    expect(notifier.state.bundle!.priceCurrency, 'USD');
  });

  testWidgets('closing the picker keeps the currency', (tester) async {
    await pump(tester, 'USD');
    await tester.tap(find.byKey(const Key('import_price_currency_change')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(notifier.state.bundle!.priceCurrency, 'USD');
  });

  testWidgets('shows nothing when there is nothing to ask', (tester) async {
    await pump(tester, null);
    expect(find.byType(ImportCurrencyNotice), findsNothing);

    notifier.setPriceCurrency('EUR');
    expect(notifier.state.bundle!.priceCurrency, isNull);
  });

  testWidgets('fits a landscape phone', (tester) async {
    await pump(tester, 'USD', size: const Size(640, 320));
    expect(find.byType(ImportCurrencyNotice), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
