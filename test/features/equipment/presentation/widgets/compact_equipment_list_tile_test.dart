import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/condition_badge_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/compact_equipment_list_tile.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_avatar.dart';
import 'package:submersion/features/firmware/domain/firmware_catalogue.dart';
import 'package:submersion/features/firmware/domain/firmware_status.dart';
import 'package:submersion/features/firmware/presentation/providers/firmware_status_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/entity_list_item.dart';

import '../../../../helpers/mock_providers.dart';

const _firmwareUpdate = FirmwareUpdateAvailable(
  FirmwareModel(
    id: 'm',
    manufacturer: 'Maker',
    model: 'Model',
    equipmentTypes: {EquipmentType.computer},
    releases: [FirmwareRelease(version: '2')],
  ),
  [FirmwareRelease(version: '2')],
);

/// The compact equipment card lays out like the compact dive and site cards
/// (issue #5542): the compact frame, no avatar, a one-line semibold name with
/// the type at its end, and the detail with any badge at the end below it.
void main() {
  const plain = EquipmentItem(
    id: 'reg',
    name: 'Apeks XTX50',
    type: EquipmentType.regulator,
  );
  const retired = EquipmentItem(
    id: 'suit',
    name: 'Hollis drysuit',
    type: EquipmentType.drysuit,
    brand: 'Hollis',
    model: 'BTR2',
    status: EquipmentStatus.retired,
  );

  Future<void> pump(
    WidgetTester tester,
    EquipmentItem item, {
    bool isSelected = false,
    List<Diver>? divers,
    String? activeDiverId,
    ConditionBadge? finding,
    bool firmwareUpdate = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          equipmentRollupClockProvider.overrideWith((ref) async => const {}),
          equipmentComponentsIndexProvider.overrideWith(
            (ref) async => ComponentsIndex.empty,
          ),
          activeEquipmentProvider.overrideWith((ref) async => [item]),
          if (firmwareUpdate)
            firmwareStatusProvider(
              item.id,
            ).overrideWith((ref) => _firmwareUpdate),
          if (finding != null)
            conditionBadgeProvider.overrideWith(
              (ref) async => {item.id: finding},
            ),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          if (divers != null)
            allDiversProvider.overrideWith((ref) async => divers),
          validatedCurrentDiverIdProvider.overrideWith(
            (ref) async => activeDiverId,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: CompactEquipmentListTile(
                item: item,
                isSelected: isSelected,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('uses the compact frame and no avatar, like a compact site', (
    tester,
  ) async {
    await pump(tester, plain);
    final frame = tester.widget<EntityListItem>(find.byType(EntityListItem));
    expect(frame.layout, EntityListItemLayout.compact);
    expect(find.byType(EquipmentAvatar), findsNothing);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('styles the name like the compact site and dive names', (
    tester,
  ) async {
    await pump(tester, plain);
    final context = tester.element(find.byType(CompactEquipmentListTile));
    final bodyMedium = Theme.of(context).textTheme.bodyMedium!;
    final name = tester.widget<Text>(find.text('Apeks XTX50'));
    expect(name.style!.fontWeight, FontWeight.w600);
    expect(name.style!.fontSize, bodyMedium.fontSize);
    expect(name.maxLines, 1);
  });

  testWidgets('puts the type at the end of the name line', (tester) async {
    await pump(tester, plain);
    final name = tester.getRect(find.text('Apeks XTX50'));
    final type = tester.getRect(find.text('Regulator'));
    expect(type.left, greaterThan(name.right));
    expect(type.center.dy, inInclusiveRange(name.top, name.bottom));
  });

  testWidgets('puts a badge at the end of the line under the name', (
    tester,
  ) async {
    await pump(tester, retired);
    final detail = tester.getRect(find.text('Hollis BTR2'));
    final badge = tester.getRect(find.text('Retired'));
    expect(badge.left, greaterThan(detail.right));
    expect(badge.center.dy, inInclusiveRange(detail.top, detail.bottom));
  });

  testWidgets('gear not owned says so, over any finding left on it', (
    tester,
  ) async {
    // Global search shows its gear on this card (#3326). A finding from
    // when the item was thought owned, or a firmware release, must not take
    // the badge, whichever way its switch is set.
    for (final isActive in [false, true]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pump(
        tester,
        retired.copyWith(status: EquipmentStatus.rental, isActive: isActive),
        finding: (
          severity: ConditionSeverity.significant,
          rule: ConditionRuleId.values.first,
        ),
        firmwareUpdate: true,
      );
      expect(find.text('Not owned'), findsOneWidget, reason: '$isActive');
    }
  });

  testWidgets('reads as one node with every line in it', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, retired);
    expect(
      find.bySemanticsLabel(
        RegExp(
          'Hollis drysuit[\\s\\S]*Drysuit[\\s\\S]*Hollis BTR2'
          '[\\s\\S]*Retired',
        ),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('announces the open item as selected, as a site card does', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, retired, isSelected: true);
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Hollis drysuit'))),
      isSemantics(isButton: true, isSelected: true, hasSelectedState: true),
    );
    semantics.dispose();
  });

  testWidgets('reads as a button, like the other compact cards', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, retired);
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Hollis drysuit'))),
      isSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  group('owner icon on shared gear (issue #2046)', () {
    final t = DateTime(2026, 1, 1);
    final divers = [
      Diver(id: 'me', name: 'Eric', createdAt: t, updatedAt: t),
      Diver(id: 'wife', name: 'Dana', createdAt: t, updatedAt: t),
    ];
    const hers = EquipmentItem(
      id: 'spare',
      name: 'Spare regulator',
      type: EquipmentType.regulator,
      diverId: 'wife',
    );
    const mine = EquipmentItem(
      id: 'mine',
      name: 'My regulator',
      type: EquipmentType.regulator,
      diverId: 'me',
    );
    const icon = ValueKey('equipment-owner-icon-wife');

    testWidgets('marks another profile\'s gear after the name', (tester) async {
      await pump(tester, hers, divers: divers, activeDiverId: 'me');
      expect(find.byKey(icon), findsOneWidget);
      final name = tester.getRect(find.text('Spare regulator'));
      final mark = tester.getRect(find.byKey(icon));
      expect(mark.left, greaterThanOrEqualTo(name.right));
      expect(mark.right, lessThan(tester.getRect(find.text('Regulator')).left));
      expect(mark.center.dy, inInclusiveRange(name.top, name.bottom));
    });

    testWidgets('names the owner in a tooltip and to a screen reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, hers, divers: divers, activeDiverId: 'me');
      expect(
        tester
            .widget<Tooltip>(
              find.ancestor(
                of: find.byKey(icon),
                matching: find.byType(Tooltip),
              ),
            )
            .message,
        'Dana',
      );
      expect(
        find.bySemanticsLabel(RegExp('Spare regulator[\\s\\S]*Owned by Dana')),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('leaves the diver\'s own gear unmarked', (tester) async {
      await pump(tester, mine, divers: divers, activeDiverId: 'me');
      expect(
        find.byKey(const ValueKey('equipment-owner-icon-me')),
        findsNothing,
      );
    });

    testWidgets('marks nothing with a single profile', (tester) async {
      await pump(
        tester,
        hers,
        divers: divers.take(1).toList(),
        activeDiverId: 'me',
      );
      expect(find.byKey(icon), findsNothing);
    });
  });
}
