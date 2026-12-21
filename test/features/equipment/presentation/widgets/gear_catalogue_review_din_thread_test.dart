import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_catalogue_offer_line.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The review ties a DIN thread to a DIN connection (issue #5808), so it
/// never applies a thread the save would drop.
void main() {
  const dst = EquipmentCatalogueRecord(
    id: 'apeks-dst',
    manufacturer: 'Apeks',
    model: 'DST',
    type: EquipmentType.firstStage,
    attributes: {'connection': 'din', 'din_thread': 'm26x2'},
  );
  final catalogue = EquipmentCatalogue(
    EquipmentCatalogueFile(
      format: 1,
      generatedAt: DateTime.utc(2026, 11, 27),
      records: const [dst],
    ),
  );
  const yokeStage = EquipmentItem(
    id: 'e1',
    name: 'Stage reg',
    type: EquipmentType.firstStage,
    brand: 'Apeks',
    model: 'DST',
    attributes: [
      EquipmentAttribute(
        id: 'c',
        equipmentId: 'e1',
        key: 'connection',
        valueText: 'yoke',
      ),
    ],
  );

  late String? savedIntl;
  setUp(() async {
    savedIntl = Intl.defaultLocale;
    Intl.defaultLocale = 'en_US';
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
  });
  tearDown(() async {
    Intl.defaultLocale = savedIntl;
    await tearDownTestDatabase();
  });

  Future<void> openReview(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.reset);
    final session = EditSession(yokeStage);
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          equipmentCatalogueProvider.overrideWith(
            (ref) => Future.value(catalogue),
          ),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListenableBuilder(
              listenable: session,
              builder: (_, _) => GearCatalogueOfferLine(session: session),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
  }

  bool ticked(WidgetTester tester, String field) => tester
      .widget<Checkbox>(find.byKey(ValueKey('catalogue-tick-$field')))
      .value!;

  testWidgets('ticking the thread on a yoke item ticks DIN connection too', (
    tester,
  ) async {
    await openReview(tester);
    expect(ticked(tester, 'din_thread'), isFalse);
    expect(ticked(tester, 'connection'), isFalse);

    await tester.tap(find.byKey(const ValueKey('catalogue-tick-din_thread')));
    await tester.pumpAndSettle();

    expect(ticked(tester, 'din_thread'), isTrue);
    expect(ticked(tester, 'connection'), isTrue);
  });

  testWidgets('unticking the connection unticks the thread', (tester) async {
    await openReview(tester);
    await tester.tap(find.byKey(const ValueKey('catalogue-tick-din_thread')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('catalogue-tick-connection')));
    await tester.pumpAndSettle();

    expect(ticked(tester, 'connection'), isFalse);
    expect(ticked(tester, 'din_thread'), isFalse);
  });
}
