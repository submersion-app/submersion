import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/condition_trend.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_exposure_totals.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_detail_page.dart';
import 'package:submersion/features/equipment/presentation/providers/condition_trend_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_condition_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_exposure_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_observation_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/equipment_media_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

class _NoServiceRecords extends StateNotifier<AsyncValue<List<ServiceRecord>>>
    implements ServiceRecordNotifier {
  _NoServiceRecords() : super(const AsyncValue.data([]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The gear page's end-of-ownership row and Owned For (issue #5588).
void main() {
  late String? savedIntlLocale;
  setUp(() {
    savedIntlLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'en_US';
  });
  tearDown(() => Intl.defaultLocale = savedIntlLocale);

  final t = DateTime(2025);
  final anna = Buddy(id: 'b1', name: 'Anna B.', createdAt: t, updatedAt: t);
  final anchor = DiveCenter(
    id: 'c1',
    name: 'Anchor Dive',
    createdAt: t,
    updatedAt: t,
  );

  EquipmentItem item({
    EquipmentStatus status = EquipmentStatus.active,
    bool isActive = true,
    DateTime? end,
  }) => EquipmentItem(
    id: 'e9',
    name: 'MK25 EVO',
    type: EquipmentType.regulator,
    status: status,
    isActive: isActive,
    purchaseDate: DateTime(2004, 2, 1),
    attributes: [
      if (end != null)
        EquipmentAttribute.curated(
          equipmentId: 'e9',
          key: EquipmentAttrKeys.ownershipEndDate,
          valueNum: end.millisecondsSinceEpoch.toDouble(),
        ),
    ],
  );

  Future<void> pump(WidgetTester tester, EquipmentItem equipment) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(600, 2000);
    addTearDown(tester.view.reset);
    final id = equipment.id;
    final overrides = await getBaseOverrides();
    final router = GoRouter(
      initialLocation: '/equipment/$id',
      routes: [
        GoRoute(
          path: '/equipment/:id',
          builder: (context, state) =>
              EquipmentDetailPage(equipmentId: state.pathParameters['id']!),
        ),
        GoRoute(
          path: '/buddies/:id',
          builder: (context, state) =>
              Text('BUDDY ${state.pathParameters['id']}'),
        ),
        GoRoute(
          path: '/dive-centers/:id',
          builder: (context, state) =>
              Text('CENTER ${state.pathParameters['id']}'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
          allBuddiesProvider.overrideWith((ref) async => [anna]),
          allDiveCentersProvider.overrideWith((ref) async => [anchor]),
          equipmentItemProvider(id).overrideWith((ref) async => equipment),
          equipmentDiveCountProvider(id).overrideWith((ref) async => 0),
          equipmentTripCountProvider(id).overrideWith((ref) async => 0),
          equipmentComponentsProvider(id).overrideWith((ref) async => const []),
          equipmentPartOfProvider(id).overrideWith((ref) async => const []),
          equipmentExposureTotalsProvider(
            id,
          ).overrideWith((ref) async => EquipmentExposureTotals.empty),
          equipmentConditionProvider(id).overrideWith((ref) async => const []),
          conditionTrendProvider((
            equipmentId: id,
            kind: null,
          )).overrideWith((ref) async => null),
          conditionTrendProvider((
            equipmentId: id,
            kind: ConditionTrendKind.scrubberMinutes,
          )).overrideWith((ref) async => null),
          childEquipmentProvider(id).overrideWith((ref) async => const []),
          observationsForEquipmentProvider(
            id,
          ).overrideWith((ref) async => const []),
          equipmentWorstClockProvider.overrideWith((ref) async => {}),
          serviceRecordNotifierProvider(
            id,
          ).overrideWith((ref) => _NoServiceRecords()),
          mediaForEquipmentProvider(
            id,
          ).overrideWith((ref) async => const <MediaItem>[]),
        ].cast(),
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a sold item shows when it was sold and owned until then', (
    tester,
  ) async {
    await pump(
      tester,
      item(
        status: EquipmentStatus.sold,
        isActive: false,
        end: DateTime(2010, 2, 1),
      ),
    );

    expect(find.text('Sold on'), findsOneWidget);
    expect(find.text('Owned For'), findsOneWidget);
    expect(find.text('6 years'), findsOneWidget);
  });

  testWidgets('a legacy retired row reads Retired on', (tester) async {
    await pump(tester, item(isActive: false, end: DateTime(2010, 2, 1)));

    expect(find.text('Retired on'), findsOneWidget);
    // The Status row above it agrees: the stored status still says
    // Active, but the row reads as the repository counts it (#636).
    expect(find.text('Active'), findsNothing);
    expect(find.text('Retired'), findsWidgets);
  });

  testWidgets('gone gear without a date shows neither row', (tester) async {
    await pump(tester, item(status: EquipmentStatus.lost));

    expect(find.text('Lost on'), findsNothing);
    expect(find.text('Owned For'), findsNothing);
  });

  testWidgets('owned gear ignores a stale end date', (tester) async {
    await pump(tester, item(end: DateTime(2010, 2, 1)));

    expect(find.text('Retired on'), findsNothing);
    expect(find.text('Owned For'), findsOneWidget);
    expect(find.text('6 years'), findsNothing);
  });
}
