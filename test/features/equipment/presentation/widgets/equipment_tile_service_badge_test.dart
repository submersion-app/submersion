import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_list_tile.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_list_content.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// Branch coverage for the service badge on both equipment list tiles:
/// ledger worst-clock, legacy overdue fallback, days-until, and status.
void main() {
  final t0 = DateTime(2025, 1, 1);

  RollupClock worstClock(EquipmentItem item, ServiceClockSeverity severity) => (
    ownerId: item.id,
    ownerName: item.name,
    status: ServiceClockStatus(
      schedule: ServiceSchedule(
        id: 's1',
        equipmentId: item.id,
        serviceKindId: 'hydro',
        createdAt: t0,
        updatedAt: t0,
      ),
      kind: ServiceKind(
        id: 'hydro',
        name: 'Hydrostatic test',
        defaultIntervalDays: 1825,
        isBuiltIn: true,
        createdAt: t0,
        updatedAt: t0,
      ),
      anchor: t0,
      dueDate: DateTime(2026, 1, 1),
      severity: severity,
      now: DateTime(2026, 7, 1),
    ),
  );

  Widget wrap(Widget child, {Map<String, RollupClock> worst = const {}}) {
    return ProviderScope(
      overrides: [
        equipmentRollupClockProvider.overrideWith((ref) async => worst),
        equipmentComponentsIndexProvider.overrideWith(
          (ref) async => ComponentsIndex.empty,
        ),
        // The tile reads the color-accent toggle, so settings must be
        // stubbed: the real notifier reaches for SharedPreferences.
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    );
  }

  group('compact EquipmentListTile', () {
    testWidgets('shows the worst clock kind when the ledger has one', (
      tester,
    ) async {
      const item = EquipmentItem(
        id: 'e1',
        name: 'AL80',
        type: EquipmentType.tank,
      );
      await tester.pumpWidget(
        wrap(
          const EquipmentListTile(mode: ListViewMode.compact, item: item),
          worst: {'e1': worstClock(item, ServiceClockSeverity.overdue)},
        ),
      );
      await tester.pumpAndSettle();

      // The dense tile used to render the bare kind here while the standard
      // tile said "overdue"; both now read the same (#2260).
      expect(find.text('Hydrostatic test overdue'), findsOneWidget);
    });

    testWidgets('dueSoon clock renders in tertiary styling', (tester) async {
      const item = EquipmentItem(
        id: 'e1',
        name: 'AL80',
        type: EquipmentType.tank,
      );
      await tester.pumpWidget(
        wrap(
          const EquipmentListTile(mode: ListViewMode.compact, item: item),
          worst: {'e1': worstClock(item, ServiceClockSeverity.dueSoon)},
        ),
      );
      await tester.pumpAndSettle();

      // Due soon now says so rather than relying on amber alone (#2260).
      expect(find.text('Hydrostatic test due in 0d'), findsOneWidget);
    });
  });

  group('EquipmentListTile', () {
    testWidgets('worst clock badge names the kind (overdue)', (tester) async {
      const item = EquipmentItem(
        id: 'e1',
        name: 'AL80',
        type: EquipmentType.tank,
      );
      await tester.pumpWidget(
        wrap(
          const EquipmentListTile(item: item),
          worst: {'e1': worstClock(item, ServiceClockSeverity.overdue)},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hydrostatic test overdue'), findsOneWidget);
    });

    testWidgets('worst clock badge names the kind (due soon)', (tester) async {
      const item = EquipmentItem(
        id: 'e1',
        name: 'AL80',
        type: EquipmentType.tank,
      );
      await tester.pumpWidget(
        wrap(
          const EquipmentListTile(item: item),
          worst: {'e1': worstClock(item, ServiceClockSeverity.dueSoon)},
        ),
      );
      await tester.pumpAndSettle();

      // Due soon now says so rather than relying on amber alone (#2260).
      expect(find.text('Hydrostatic test due in 0d'), findsOneWidget);
    });

    testWidgets('no badge when the ledger has no entry (legacy ignored)', (
      tester,
    ) async {
      final item = EquipmentItem(
        id: 'e1',
        name: 'Old Reg',
        type: EquipmentType.regulator,
        lastServiceDate: DateTime.now().subtract(const Duration(days: 400)),
        serviceIntervalDays: 365,
      );
      await tester.pumpWidget(wrap(EquipmentListTile(item: item)));
      await tester.pumpAndSettle();

      expect(find.text('Service Due'), findsNothing);
      expect(find.textContaining('Service in '), findsNothing);
    });

    testWidgets('non-active status renders when nothing is due', (
      tester,
    ) async {
      const item = EquipmentItem(
        id: 'e1',
        name: 'Shelf Queen',
        type: EquipmentType.regulator,
        status: EquipmentStatus.retired,
      );
      await tester.pumpWidget(wrap(const EquipmentListTile(item: item)));
      await tester.pumpAndSettle();

      expect(find.text('Retired'), findsOneWidget);
    });
  });
}
