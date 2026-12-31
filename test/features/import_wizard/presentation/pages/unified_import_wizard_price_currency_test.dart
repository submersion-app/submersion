import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/import_wizard/domain/adapters/import_source_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/presentation/pages/unified_import_wizard.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_wizard_providers.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/entity_review_list.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/import_currency_notice.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/wizard/wizard_step_def.dart';

import '../../../../helpers/material_fonts.dart';
import '../../../../helpers/mock_providers.dart';

// Issue #6235: the currency question inside the whole wizard, whose app bar
// and step indicator decide how much height the review step really gets.

/// The test font draws every letter a full em wide, so a line that fits a
/// phone wraps. Under a name of its own: a loaded font stays for the isolate.
const _realFont = 'PriceCurrencyRoboto';

final _canAdvance = Provider<bool>((_) => true);

/// Builds the bundle afresh on every entry to the review step, with the
/// default currency, as the file import does.
class _Adapter extends Fake implements ImportSourceAdapter {
  @override
  void resetState() {}

  @override
  ImportSourceType get sourceType => ImportSourceType.universal;

  @override
  String get displayName => 'File Import';

  @override
  String get defaultTagName => 'File Import 2026-04-02';

  @override
  List<WizardStepDef> get acquisitionSteps => [
    WizardStepDef(
      label: 'Confirm Source',
      builder: (_) => const Center(child: Text('Step 1')),
      canAdvance: _canAdvance,
    ),
  ];

  @override
  Set<DuplicateAction> get supportedDuplicateActions => const {
    DuplicateAction.skip,
    DuplicateAction.importAsNew,
  };

  @override
  Set<DuplicateAction> duplicateActionsFor(ImportEntityType type) =>
      supportedDuplicateActions;

  @override
  Future<ImportBundle> buildBundle() async => ImportBundle(
    source: const ImportSourceInfo(
      type: ImportSourceType.universal,
      displayName: 'File Import',
    ),
    groups: {
      ImportEntityType.equipment: EntityGroup(
        items: [
          for (var i = 0; i < 8; i++)
            EntityItem(title: 'Gear $i', subtitle: ''),
        ],
        duplicateIndices: const {0, 1},
      ),
    },
    priceCurrency: 'USD',
  );

  @override
  Future<ImportBundle> checkDuplicates(ImportBundle bundle) async => bundle;
}

void main() {
  setUpAll(() async {
    await (FontLoader(
      _realFont,
    )..addFont(materialFont('Roboto-Regular'))).load();
  });

  late ImportWizardNotifier notifier;

  Future<void> openReview(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final adapter = _Adapter();
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          nextDiveNumberProvider.overrideWith((ref) async => 1),
        ].cast(),
        child: MaterialApp(
          theme: ThemeData(fontFamily: _realFont),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: UnifiedImportWizard(
            adapter: adapter,
            notifierFactoryOverride: (_) =>
                notifier = ImportWizardNotifier(adapter),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
  }

  testWidgets('Back and Next keep the picked currency', (tester) async {
    await openReview(tester, const Size(1000, 900));
    await tester.tap(find.byKey(const Key('import_price_currency_change')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('currency-picker-EUR')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Step 1'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    expect(find.textContaining('imported as EUR'), findsOneWidget);
    expect(notifier.state.bundle!.priceCurrency, 'EUR');
  });

  testWidgets('a landscape phone fits the notice beside undecided '
      'duplicates', (tester) async {
    // Turned sideways once the review is open: while the pages slide, the
    // step before still lends the wizard its own bottom bar.
    await openReview(tester, const Size(360, 640));
    tester.view.physicalSize = const Size(640, 360);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(TabBarView)).height, greaterThan(48));
    expect(notifier.state.hasPendingReviews, isTrue);
    expect(find.byType(ImportCurrencyNotice).hitTestable(), findsOneWidget);
    expect(find.text('Import Selected').hitTestable(), findsOneWidget);

    // Review brings the duplicates into view, past the notice above them.
    await tester.tap(find.widgetWithText(TextButton, 'Review'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byType(EntityReviewList)).dy,
      moreOrLessEquals(tester.getTopLeft(find.byType(TabBarView)).dy),
    );
  });
}
