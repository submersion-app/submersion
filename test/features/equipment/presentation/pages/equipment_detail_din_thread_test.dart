import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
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
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The Details card shows a first stage's DIN thread under a DIN connection
/// only (issue #5808).
void main() {
  late String? savedIntlLocale;
  setUp(() {
    savedIntlLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'en_US';
  });
  tearDown(() => Intl.defaultLocale = savedIntlLocale);

  EquipmentItem firstStage(String connection) => EquipmentItem(
    id: 'dst',
    name: 'DST',
    type: EquipmentType.firstStage,
    attributes: [
      EquipmentAttribute.curated(
        equipmentId: 'dst',
        key: EquipmentAttrKeys.connection,
        valueText: connection,
      ),
      EquipmentAttribute.curated(
        equipmentId: 'dst',
        key: EquipmentAttrKeys.dinThread,
        valueText: 'm26x2',
      ),
    ],
  );

  Future<void> pumpItem(WidgetTester tester, EquipmentItem item) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1400, 1600);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
          equipmentItemProvider(item.id).overrideWith((ref) async => item),
          equipmentDiveCountProvider(item.id).overrideWith((ref) async => 0),
          equipmentDiveTimeProvider(item.id).overrideWith((ref) async => 0),
          equipmentTripCountProvider(item.id).overrideWith((ref) async => 0),
          equipmentComponentsProvider(
            item.id,
          ).overrideWith((ref) async => const []),
          equipmentPartOfProvider(
            item.id,
          ).overrideWith((ref) async => const []),
          equipmentExposureTotalsProvider(
            item.id,
          ).overrideWith((ref) async => EquipmentExposureTotals.empty),
          equipmentConditionProvider(
            item.id,
          ).overrideWith((ref) async => const []),
          conditionTrendProvider((
            equipmentId: item.id,
            kind: null,
          )).overrideWith((ref) async => null),
          conditionTrendProvider((
            equipmentId: item.id,
            kind: ConditionTrendKind.scrubberMinutes,
          )).overrideWith((ref) async => null),
          childEquipmentProvider(item.id).overrideWith((ref) async => const []),
          observationsForEquipmentProvider(
            item.id,
          ).overrideWith((ref) async => const []),
          equipmentWorstClockProvider.overrideWith((ref) async => {}),
          serviceRecordNotifierProvider(
            item.id,
          ).overrideWith((ref) => _MockServiceRecordNotifier()),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: EquipmentDetailPage(equipmentId: item.id),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a first stage shows its DIN thread under a DIN connection', (
    tester,
  ) async {
    await pumpItem(tester, firstStage('din'));

    expect(find.text('DIN thread'), findsOneWidget);
    expect(find.text('M26\u00d72 (nitrox/O2)'), findsOneWidget);
  });

  testWidgets('a stored thread under a yoke connection is not shown', (
    tester,
  ) async {
    await pumpItem(tester, firstStage('yoke'));

    expect(find.text('Yoke (INT)'), findsOneWidget);
    expect(find.text('DIN thread'), findsNothing);
    expect(find.text('M26\u00d72 (nitrox/O2)'), findsNothing);
  });
}

class _MockServiceRecordNotifier
    extends StateNotifier<AsyncValue<List<ServiceRecord>>>
    implements ServiceRecordNotifier {
  _MockServiceRecordNotifier() : super(const AsyncValue.data([]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
