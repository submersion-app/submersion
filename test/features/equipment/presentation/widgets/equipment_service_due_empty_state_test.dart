import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/models/equipment_filter_state.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_list_content.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/equipment_query_fakes.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// The empty state a severity filter lands on when nothing is in that bucket.
///
/// The severities come from the home strip's service chips, and the strip only
/// shows a chip for a bucket that has something in it -- so these are the
/// states a diver reaches by narrowing the list themselves, or by coming back
/// after servicing the gear the chip counted.
Future<ProviderContainer> _pumpFiltered(
  WidgetTester tester,
  ServiceDueFilter severity, {
  int? days,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        currentDiverIdProvider.overrideWith(
          (ref) => MockCurrentDiverIdNotifier(),
        ),
        activeEquipmentProvider.overrideWith(
          (ref) async => const <EquipmentItem>[],
        ),
        allEquipmentProvider.overrideWith(
          (ref) async => const <EquipmentItem>[],
        ),
        serviceDueEquipmentProvider.overrideWith(
          (ref, _) async => const <EquipmentItem>[],
        ),
        fakeEquipmentQueryIds(),
        equipmentListViewModeProvider.overrideWith(
          (ref) => ListViewMode.detailed,
        ),
        equipmentFilterProvider.overrideWith(
          (ref) => EquipmentFilterState(
            serviceDue: severity,
            serviceDueWithinDays: days,
          ),
        ),
      ],
      child: const EquipmentListContent(showAppBar: true),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(EquipmentListContent)),
  );
}

void main() {
  group('service-due empty state', () {
    testWidgets('names the severity it looked for', (tester) async {
      await _pumpFiltered(tester, ServiceDueFilter.overdue);
      expect(find.text('No equipment overdue for service'), findsOneWidget);
    });

    testWidgets('due soon names its own severity', (tester) async {
      await _pumpFiltered(tester, ServiceDueFilter.dueSoon);
      expect(find.text('No equipment due for service soon'), findsOneWidget);
    });

    testWidgets('an empty due-soon list does not claim the kit is up to '
        'date', (tester) async {
      // Nothing due soon says nothing about what has already lapsed, so the
      // celebratory line would be a claim the list cannot support.
      await _pumpFiltered(tester, ServiceDueFilter.dueSoon);
      expect(
        find.text('All your equipment is up to date on service!'),
        findsNothing,
      );
      expect(find.text('Nothing is due for service soon.'), findsOneWidget);
    });

    testWidgets('an empty overdue list says only that nothing has lapsed', (
      tester,
    ) async {
      await _pumpFiltered(tester, ServiceDueFilter.overdue);
      expect(
        find.text('All your equipment is up to date on service!'),
        findsNothing,
      );
      expect(find.text('Nothing is overdue for service.'), findsOneWidget);
    });

    testWidgets('the combined filter keeps its celebratory line', (
      tester,
    ) async {
      // With both buckets empty, nothing is due at all, so the claim holds.
      await _pumpFiltered(tester, ServiceDueFilter.any);
      expect(
        find.text('All your equipment is up to date on service!'),
        findsOneWidget,
      );
    });
  });
  group('due within N days (#1713)', () {
    testWidgets('the windowed empty state names the window', (tester) async {
      await _pumpFiltered(tester, ServiceDueFilter.withinDays, days: 14);
      expect(
        find.textContaining('equipment due for service within 14 days'),
        findsOneWidget,
      );
      expect(
        find.text('Nothing is overdue or due in the next 14 days.'),
        findsOneWidget,
      );
    });

    testWidgets('a long headline wraps centred inside the side margins', (
      tester,
    ) async {
      await _pumpFiltered(tester, ServiceDueFilter.withinDays, days: 14);
      final headline = find.textContaining(
        'equipment due for service within 14 days',
      );
      expect(tester.widget<Text>(headline).textAlign, TextAlign.center);
      final subtitle = find.text(
        'Nothing is overdue or due in the next 14 days.',
      );
      expect(tester.widget<Text>(subtitle).textAlign, TextAlign.center);
      final screen = tester.getRect(find.byType(EquipmentListContent));
      final box = tester.getRect(headline);
      expect(box.left - screen.left, greaterThanOrEqualTo(16));
      expect(screen.right - box.right, greaterThanOrEqualTo(16));
    });

    testWidgets('the active chip names the window and clears the choice', (
      tester,
    ) async {
      final container = await _pumpFiltered(
        tester,
        ServiceDueFilter.withinDays,
        days: 14,
      );
      final chip = find.widgetWithText(InputChip, 'Due within 14 days');
      expect(chip, findsOneWidget);
      tester.widget<InputChip>(chip).onDeleted!();
      await tester.pumpAndSettle();
      final filter = container.read(equipmentFilterProvider);
      expect(filter.serviceDue, isNull);
      expect(filter.serviceDueWithinDays, isNull);
    });
  });
}
