import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/models/equipment_attr_condition.dart';
import 'package:submersion/features/equipment/domain/models/equipment_filter_state.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_filter_sheet.dart';
import 'package:submersion/features/settings/presentation/pages/equipment_default_view_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/theme_sentinels.dart';

/// Opens the sheet the way the equipment list does: as a modal bottom sheet
/// handed a [WidgetRef]. Going through a real route keeps "Apply"'s
/// Navigator.pop legitimate.
class _SheetLauncher extends ConsumerWidget {
  const _SheetLauncher();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => showEquipmentFilterSheet(context, ref),
          child: const Text('open'),
        ),
      ),
    );
  }
}

EquipmentItem _item(String id, EquipmentType type) =>
    EquipmentItem(id: id, name: id, type: type);

final _gear = [
  _item('reg', EquipmentType.regulator),
  _item('bcd', EquipmentType.bcd),
  _item('suit', EquipmentType.wetsuit),
];

Future<ProviderContainer> _container({
  EquipmentFilterState filter = const EquipmentFilterState(),
  List<EquipmentItem>? owned,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      currentDiverIdProvider.overrideWith(
        (ref) => MockCurrentDiverIdNotifier(),
      ),
      allEquipmentProvider.overrideWith((ref) async => owned ?? _gear),
      equipmentFilterProvider.overrideWith((ref) => filter),
    ],
  );
}

Widget _app(ProviderContainer container, {ThemeData? theme}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: theme,
      // Pinned so assertions on English labels do not depend on the host
      // machine's locale, which flutter_test forwards.
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const _SheetLauncher(),
    ),
  );
}

/// The sheet lists every status and every owned category, which is taller than
/// a default test window; the overflow is a layout artifact of the surface
/// size, not the behavior under test.
void _useTallSurface(WidgetTester tester) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1000, 2200);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _openSheet(
  WidgetTester tester,
  ProviderContainer container, {
  ThemeData? theme,
}) async {
  await tester.pumpWidget(_app(container, theme: theme));
  await tester.pumpAndSettle();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// Null is the default view, Default View; [_allStatusesChip] is the
/// choice that shows every status (#2590).
Finder _statusChip(EquipmentStatus? status) => find.byKey(
  ValueKey('equipment_filter_status_${status?.name ?? 'current'}'),
);

final _allStatusesChip = find.byKey(
  const ValueKey('equipment_filter_status_all'),
);

Finder _typeChip(EquipmentType? type) =>
    find.byKey(ValueKey('equipment_filter_type_${type?.name ?? 'all'}'));

bool _isSelected(WidgetTester tester, Finder chip) =>
    tester.widget<ChoiceChip>(chip).selected;

void main() {
  group('EquipmentFilterSheet', () {
    testWidgets('opens showing the filter already in force', (tester) async {
      _useTallSurface(tester);
      final container = await _container(
        filter: const EquipmentFilterState(
          status: EquipmentStatus.retired,
          type: EquipmentType.bcd,
        ),
      );

      await _openSheet(tester, container);

      expect(_isSelected(tester, _statusChip(EquipmentStatus.retired)), isTrue);
      expect(_isSelected(tester, _typeChip(EquipmentType.bcd)), isTrue);
      expect(_isSelected(tester, _statusChip(null)), isFalse);
      expect(_isSelected(tester, _typeChip(null)), isFalse);
    });

    testWidgets('offers a Not owned status (#3326)', (tester) async {
      _useTallSurface(tester);
      final container = await _container();

      await _openSheet(tester, container);
      final chip = _statusChip(EquipmentStatus.notOwned);
      expect(
        find.descendant(of: chip, matching: find.text('Not owned')),
        findsOneWidget,
      );
    });

    testWidgets('offers only the categories the diver owns', (tester) async {
      _useTallSurface(tester);
      final container = await _container();

      await _openSheet(tester, container);

      expect(_typeChip(EquipmentType.regulator), findsOneWidget);
      expect(_typeChip(EquipmentType.bcd), findsOneWidget);
      expect(_typeChip(EquipmentType.wetsuit), findsOneWidget);
      expect(_typeChip(EquipmentType.dpv), findsNothing);
    });

    testWidgets('keeps a selected category the diver no longer owns', (
      tester,
    ) async {
      // Otherwise the filter would be stuck: the panel is the only place it
      // can be turned off from.
      _useTallSurface(tester);
      final container = await _container(
        filter: const EquipmentFilterState(type: EquipmentType.dpv),
        owned: _gear,
      );

      await _openSheet(tester, container);

      expect(_typeChip(EquipmentType.dpv), findsOneWidget);
      expect(_isSelected(tester, _typeChip(EquipmentType.dpv)), isTrue);
    });

    testWidgets('hides the category section when there is no gear', (
      tester,
    ) async {
      _useTallSurface(tester);
      final container = await _container(owned: const []);

      await _openSheet(tester, container);

      expect(find.text('Category'), findsNothing);
      expect(_typeChip(null), findsNothing);
      // The status axis is still offered.
      expect(_statusChip(null), findsOneWidget);
    });

    testWidgets('writes the provider only on Apply', (tester) async {
      _useTallSurface(tester);
      final container = await _container();

      await _openSheet(tester, container);
      await tester.tap(_typeChip(EquipmentType.bcd));
      await tester.pumpAndSettle();

      expect(container.read(equipmentFilterProvider).type, isNull);

      await tester.tap(find.byKey(const ValueKey('equipment_filter_apply')));
      await tester.pumpAndSettle();

      expect(container.read(equipmentFilterProvider).type, EquipmentType.bcd);
      expect(find.byType(EquipmentFilterSheet), findsNothing);
    });

    testWidgets('Cancel discards the draft', (tester) async {
      _useTallSurface(tester);
      final container = await _container(
        filter: const EquipmentFilterState(type: EquipmentType.wetsuit),
      );

      await _openSheet(tester, container);
      await tester.tap(_typeChip(EquipmentType.bcd));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(
        container.read(equipmentFilterProvider).type,
        EquipmentType.wetsuit,
      );
    });

    testWidgets('Clear All empties the draft without touching the list', (
      tester,
    ) async {
      _useTallSurface(tester);
      final container = await _container(
        filter: const EquipmentFilterState(
          status: EquipmentStatus.retired,
          type: EquipmentType.bcd,
        ),
      );

      await _openSheet(tester, container);
      await tester.tap(find.widgetWithText(TextButton, 'Clear All'));
      await tester.pumpAndSettle();

      expect(_isSelected(tester, _statusChip(null)), isTrue);
      expect(_isSelected(tester, _typeChip(null)), isTrue);
      // Still nothing written until Apply.
      expect(
        container.read(equipmentFilterProvider),
        const EquipmentFilterState(
          status: EquipmentStatus.retired,
          type: EquipmentType.bcd,
        ),
      );

      await tester.tap(find.byKey(const ValueKey('equipment_filter_apply')));
      await tester.pumpAndSettle();

      expect(container.read(equipmentFilterProvider).hasActiveFilters, isFalse);
    });

    testWidgets('labels the default view Current, beside a real All (#2590)', (
      tester,
    ) async {
      _useTallSurface(tester);
      final container = await _container();

      await _openSheet(tester, container);

      expect(
        find.descendant(
          of: _statusChip(null),
          matching: find.text('Default View'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _allStatusesChip,
          matching: find.text('All Equipment'),
        ),
        findsOneWidget,
      );
      expect(_isSelected(tester, _statusChip(null)), isTrue);
      expect(_isSelected(tester, _allStatusesChip), isFalse);
    });

    testWidgets('All Equipment applies every status, and Current undoes it', (
      tester,
    ) async {
      _useTallSurface(tester);
      final container = await _container(
        filter: const EquipmentFilterState(status: EquipmentStatus.retired),
      );

      await _openSheet(tester, container);
      await tester.tap(_allStatusesChip);
      await tester.pumpAndSettle();

      expect(_isSelected(tester, _allStatusesChip), isTrue);
      expect(
        _isSelected(tester, _statusChip(EquipmentStatus.retired)),
        isFalse,
      );
      expect(_isSelected(tester, _statusChip(null)), isFalse);

      await tester.tap(find.byKey(const ValueKey('equipment_filter_apply')));
      await tester.pumpAndSettle();

      expect(
        container.read(equipmentFilterProvider),
        const EquipmentFilterState(allStatuses: true),
      );

      await _openSheet(tester, container);
      expect(_isSelected(tester, _allStatusesChip), isTrue);
      await tester.tap(_statusChip(null));
      await tester.pumpAndSettle();
      expect(_isSelected(tester, _allStatusesChip), isFalse);
      await tester.tap(find.byKey(const ValueKey('equipment_filter_apply')));
      await tester.pumpAndSettle();

      expect(container.read(equipmentFilterProvider).hasActiveFilters, isFalse);
    });

    testWidgets('a status or Service Due chip turns All Equipment off', (
      tester,
    ) async {
      _useTallSurface(tester);
      final container = await _container(
        filter: const EquipmentFilterState(allStatuses: true),
      );

      await _openSheet(tester, container);
      await tester.tap(_statusChip(EquipmentStatus.sold));
      await tester.pumpAndSettle();
      expect(_isSelected(tester, _allStatusesChip), isFalse);

      await tester.tap(_allStatusesChip);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('equipment_filter_status_serviceDue')),
      );
      await tester.pumpAndSettle();
      expect(_isSelected(tester, _allStatusesChip), isFalse);

      await tester.tap(find.byKey(const ValueKey('equipment_filter_apply')));
      await tester.pumpAndSettle();
      expect(container.read(equipmentFilterProvider).allStatuses, isFalse);
    });

    testWidgets('Clear All turns All Equipment off', (tester) async {
      _useTallSurface(tester);
      final container = await _container(
        filter: const EquipmentFilterState(allStatuses: true),
      );

      await _openSheet(tester, container);
      await tester.tap(find.widgetWithText(TextButton, 'Clear All'));
      await tester.pumpAndSettle();

      expect(_isSelected(tester, _allStatusesChip), isFalse);
      expect(_isSelected(tester, _statusChip(null)), isTrue);
    });

    testWidgets('picking a status turns Service Due off, and back', (
      tester,
    ) async {
      // The list reads one provider, so the two are a single choice.
      _useTallSurface(tester);
      final container = await _container(
        filter: const EquipmentFilterState(serviceDue: ServiceDueFilter.any),
      );

      await _openSheet(tester, container);
      await tester.tap(_statusChip(EquipmentStatus.retired));
      await tester.pumpAndSettle();

      expect(
        _isSelected(
          tester,
          find.byKey(const ValueKey('equipment_filter_status_serviceDue')),
        ),
        isFalse,
      );

      await tester.tap(
        find.byKey(const ValueKey('equipment_filter_status_serviceDue')),
      );
      await tester.pumpAndSettle();
      expect(
        _isSelected(tester, _statusChip(EquipmentStatus.retired)),
        isFalse,
      );

      await tester.tap(find.byKey(const ValueKey('equipment_filter_apply')));
      await tester.pumpAndSettle();

      final applied = container.read(equipmentFilterProvider);
      expect(applied.serviceDue, ServiceDueFilter.any);
      expect(applied.status, isNull);
    });

    testWidgets('each service severity is its own choice', (tester) async {
      // The home strip seeds these two, so the diver has to be able to
      // reach and re-select the same state by hand.
      _useTallSurface(tester);
      final container = await _container();

      await _openSheet(tester, container);
      expect(find.text('Overdue'), findsOneWidget);
      expect(find.text('Due Soon'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('equipment_filter_status_serviceOverdue')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('equipment_filter_apply')));
      await tester.pumpAndSettle();

      expect(
        container.read(equipmentFilterProvider).serviceDue,
        ServiceDueFilter.overdue,
      );
    });

    testWidgets('the service severities are mutually exclusive', (
      tester,
    ) async {
      // One provider, one choice: picking Due Soon must release Overdue
      // rather than leaving both chips lit.
      _useTallSurface(tester);
      final container = await _container(
        filter: const EquipmentFilterState(
          serviceDue: ServiceDueFilter.overdue,
        ),
      );

      await _openSheet(tester, container);
      await tester.tap(
        find.byKey(const ValueKey('equipment_filter_status_serviceDueSoon')),
      );
      await tester.pumpAndSettle();

      expect(
        _isSelected(
          tester,
          find.byKey(const ValueKey('equipment_filter_status_serviceOverdue')),
        ),
        isFalse,
      );

      await tester.tap(find.byKey(const ValueKey('equipment_filter_apply')));
      await tester.pumpAndSettle();
      expect(
        container.read(equipmentFilterProvider).serviceDue,
        ServiceDueFilter.dueSoon,
      );
    });

    testWidgets('tapping a lit service severity releases it', (tester) async {
      // The chips toggle, so the diver drops the narrowing from the same
      // chip that applied it rather than hunting for All Equipment.
      _useTallSurface(tester);
      final container = await _container(
        filter: const EquipmentFilterState(
          serviceDue: ServiceDueFilter.overdue,
        ),
      );

      await _openSheet(tester, container);
      await tester.tap(
        find.byKey(const ValueKey('equipment_filter_status_serviceOverdue')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('equipment_filter_apply')));
      await tester.pumpAndSettle();

      expect(container.read(equipmentFilterProvider).serviceDue, isNull);
    });

    testWidgets('picking a status releases a service severity', (tester) async {
      _useTallSurface(tester);
      final container = await _container(
        filter: const EquipmentFilterState(
          serviceDue: ServiceDueFilter.overdue,
        ),
      );

      await _openSheet(tester, container);
      await tester.tap(_statusChip(EquipmentStatus.retired));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('equipment_filter_apply')));
      await tester.pumpAndSettle();

      final applied = container.read(equipmentFilterProvider);
      expect(applied.serviceDue, isNull);
      expect(applied.status, EquipmentStatus.retired);
    });

    group('Due within N days (#1713)', () {
      final withinChip = find.byKey(
        const ValueKey('equipment_filter_status_serviceDueWithin'),
      );
      Finder preset(int days) => find.byKey(
        ValueKey('equipment_filter_serviceDueWithin_preset_$days'),
      );
      final field = find.byKey(
        const ValueKey('equipment_filter_serviceDueWithin_field'),
      );
      final apply = find.byKey(const ValueKey('equipment_filter_apply'));

      testWidgets('Due within opens at 30 days and applies the chosen preset', (
        tester,
      ) async {
        _useTallSurface(tester);
        final container = await _container();

        await _openSheet(tester, container);
        expect(preset(30), findsNothing);
        await tester.tap(withinChip);
        await tester.pumpAndSettle();
        expect(_isSelected(tester, withinChip), isTrue);
        for (final d in [7, 14, 30, 90]) {
          expect(_isSelected(tester, preset(d)), d == 30, reason: '$d');
        }
        expect(
          find.text(
            'Overdue gear, plus anything with a date due in the next 30 days.',
          ),
          findsOneWidget,
        );
        await tester.tap(preset(14));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).controller!.text, '14');
        await tester.tap(apply);
        await tester.pumpAndSettle();

        final applied = container.read(equipmentFilterProvider);
        expect(applied.serviceDue, ServiceDueFilter.withinDays);
        expect(applied.serviceDueWithinDays, 14);
      });

      testWidgets('a typed window applies, an invalid one keeps the last', (
        tester,
      ) async {
        _useTallSurface(tester);
        final container = await _container(
          filter: const EquipmentFilterState(
            serviceDue: ServiceDueFilter.withinDays,
            serviceDueWithinDays: 45,
          ),
        );

        await _openSheet(tester, container);
        expect(_isSelected(tester, withinChip), isTrue);
        expect(tester.widget<TextField>(field).controller!.text, '45');
        for (final d in [7, 14, 30, 90]) {
          expect(_isSelected(tester, preset(d)), isFalse, reason: '$d');
        }
        for (final bad in ['0', '4000', '']) {
          await tester.enterText(field, bad);
          await tester.pumpAndSettle();
          expect(
            find.text('Enter a whole number from 1 to 3650'),
            findsOneWidget,
            reason: bad,
          );
        }
        await tester.tap(apply);
        await tester.pumpAndSettle();
        expect(
          container.read(equipmentFilterProvider).serviceDueWithinDays,
          45,
        );

        await _openSheet(tester, container);
        await tester.enterText(field, '7');
        await tester.pumpAndSettle();
        expect(find.text('Enter a whole number from 1 to 3650'), findsNothing);
        expect(_isSelected(tester, preset(7)), isTrue);
        await tester.tap(apply);
        await tester.pumpAndSettle();
        expect(container.read(equipmentFilterProvider).serviceDueWithinDays, 7);
      });

      testWidgets('typing past the range one key at a time keeps the window', (
        tester,
      ) async {
        _useTallSurface(tester);
        final container = await _container(
          filter: const EquipmentFilterState(
            serviceDue: ServiceDueFilter.withinDays,
            serviceDueWithinDays: 30,
          ),
        );

        await _openSheet(tester, container);
        // As a diver types it: 4, 40 and 400 are each valid on the way to an
        // invalid 4000, which must not leave the window at 400.
        for (final text in ['4', '40', '400', '4000']) {
          await tester.enterText(field, text);
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(
          find.text('Enter a whole number from 1 to 3650'),
          findsOneWidget,
        );
        await tester.tap(apply);
        await tester.pumpAndSettle();
        expect(
          container.read(equipmentFilterProvider).serviceDueWithinDays,
          30,
        );
      });

      testWidgets('leaving the field with invalid text shows the window', (
        tester,
      ) async {
        _useTallSurface(tester);
        final container = await _container(
          filter: const EquipmentFilterState(
            serviceDue: ServiceDueFilter.withinDays,
            serviceDueWithinDays: 30,
          ),
        );

        await _openSheet(tester, container);
        await tester.enterText(field, '0');
        await tester.pumpAndSettle();
        expect(
          find.text('Enter a whole number from 1 to 3650'),
          findsOneWidget,
        );
        // Announced as it appears: the field quietly keeps the old window.
        expect(
          find.ancestor(
            of: find.text('Enter a whole number from 1 to 3650'),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && (w.properties.liveRegion ?? false),
            ),
          ),
          findsOneWidget,
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).controller!.text, '30');
        expect(find.text('Enter a whole number from 1 to 3650'), findsNothing);
      });

      testWidgets('the field takes digits only', (tester) async {
        _useTallSurface(tester);
        final container = await _container();

        await _openSheet(tester, container);
        await tester.tap(withinChip);
        await tester.pumpAndSettle();
        await tester.enterText(field, '2a1');
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).controller!.text, '21');
      });

      testWidgets('the block hides when another status is chosen', (
        tester,
      ) async {
        _useTallSurface(tester);
        final container = await _container();

        await _openSheet(tester, container);
        await tester.tap(withinChip);
        await tester.pumpAndSettle();
        expect(field, findsOneWidget);
        await tester.tap(_statusChip(EquipmentStatus.retired));
        await tester.pumpAndSettle();
        expect(field, findsNothing);
        expect(_isSelected(tester, withinChip), isFalse);
        await tester.tap(apply);
        await tester.pumpAndSettle();

        final applied = container.read(equipmentFilterProvider);
        expect(applied.serviceDue, isNull);
        expect(applied.serviceDueWithinDays, isNull);
        expect(applied.status, EquipmentStatus.retired);
      });
    });

    testWidgets('needsService is not offered as a status', (tester) async {
      // The computed Service Due choice is what divers mean by it.
      _useTallSurface(tester);
      final container = await _container();

      await _openSheet(tester, container);

      expect(_statusChip(EquipmentStatus.needsService), findsNothing);
      expect(find.text('Service Due'), findsOneWidget);
    });

    testWidgets('sold is offered as a status so sold gear stays reachable', (
      tester,
    ) async {
      _useTallSurface(tester);
      final container = await _container();

      await _openSheet(tester, container);

      await tester.scrollUntilVisible(
        _statusChip(EquipmentStatus.sold),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      expect(_statusChip(EquipmentStatus.sold), findsOneWidget);
    });

    /// Tap [finder] in the sheet, scrolling it into view first: the chips
    /// under a picked category sit below the fold of the lazy list.
    Future<void> tapInSheet(WidgetTester tester, Finder finder) async {
      if (finder.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          finder,
          120,
          scrollable: find.byType(Scrollable).last,
        );
      }
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    const hoseHp = EquipmentAttrCondition(
      key: 'hose_type',
      choices: {'hp'},
      types: {EquipmentType.hose},
    );

    testWidgets(
      'a picked category offers its choice fields, applied on Apply',
      (tester) async {
        _useTallSurface(tester);
        final container = await _container(
          owned: [..._gear, _item('hose', EquipmentType.hose)],
        );
        await _openSheet(tester, container);

        expect(find.text('Hose type'), findsNothing);
        await tapInSheet(tester, _typeChip(EquipmentType.hose));
        expect(find.text('Hose type'), findsOneWidget);

        await tapInSheet(
          tester,
          find.byKey(const ValueKey('equipment_filter_attr_hose_type_hp')),
        );
        await tester.tap(find.byKey(const ValueKey('equipment_filter_apply')));
        await tester.pumpAndSettle();

        expect(container.read(equipmentFilterProvider).attrConditions, [
          hoseHp,
        ]);
      },
    );

    testWidgets('switching category drops the chips of the old one', (
      tester,
    ) async {
      _useTallSurface(tester);
      final container = await _container(
        owned: [..._gear, _item('hose', EquipmentType.hose)],
        filter: const EquipmentFilterState(
          type: EquipmentType.hose,
          attrConditions: [hoseHp],
        ),
      );
      await _openSheet(tester, container);

      // The filter in force shows its chip selected before the switch.
      final hpChip = find.byKey(
        const ValueKey('equipment_filter_attr_hose_type_hp'),
      );
      await tester.scrollUntilVisible(
        hpChip,
        120,
        scrollable: find.byType(Scrollable).last,
      );
      expect(tester.widget<FilterChip>(hpChip).selected, isTrue);

      await tapInSheet(tester, _typeChip(EquipmentType.bcd));
      await tester.tap(find.byKey(const ValueKey('equipment_filter_apply')));
      await tester.pumpAndSettle();

      final applied = container.read(equipmentFilterProvider);
      expect(applied.type, EquipmentType.bcd);
      expect(applied.attrConditions, isEmpty);
    });

    testWidgets('spare is offered as a status so spare gear is filterable '
        '(#1803)', (tester) async {
      _useTallSurface(tester);
      final container = await _container();

      await _openSheet(tester, container);

      await tester.scrollUntilVisible(
        _statusChip(EquipmentStatus.spare),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      expect(_statusChip(EquipmentStatus.spare), findsOneWidget);
      expect(find.text('Spare'), findsOneWidget);
    });
  });

  testWidgets('orders the category chips by their label (#2937)', (
    tester,
  ) async {
    // Owned in enum order regulator, bcd, wetsuit; a selected but unowned
    // DPV joins them. Alphabetically BCD and DPV lead.
    _useTallSurface(tester);
    final container = await _container(
      filter: const EquipmentFilterState(type: EquipmentType.dpv),
    );

    await _openSheet(tester, container);

    final keys = [
      for (final chip in tester.widgetList<ChoiceChip>(find.byType(ChoiceChip)))
        (chip.key! as ValueKey<String>).value,
    ].where((k) => k.startsWith('equipment_filter_type_')).toList();
    expect(keys, [
      'equipment_filter_type_all',
      'equipment_filter_type_bcd',
      'equipment_filter_type_dpv',
      'equipment_filter_type_regulator',
      'equipment_filter_type_wetsuit',
    ]);
  });

  testWidgets('Edit default opens the default view settings over the panel', (
    tester,
  ) async {
    _useTallSurface(tester);
    final container = await _container();
    addTearDown(container.dispose);
    await _openSheet(tester, container);

    await tester.tap(
      find.byKey(const ValueKey('equipment_filter_editDefault')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(EquipmentDefaultViewPage), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(EquipmentFilterSheet), findsOneWidget);
  });

  testWidgets('the button bar shadow follows the theme', (tester) async {
    _useTallSurface(tester);
    final container = await _container();
    addTearDown(container.dispose);
    await _openSheet(tester, container, theme: sentinelTheme());

    final shadows = boxShadowsUnder(tester, find.byType(EquipmentFilterSheet));
    expect(shadows, isNotEmpty);
    expect(
      shadows.every((s) => sameHue(s.color, sentinelShadow)),
      isTrue,
      reason: 'a shadow is fixed black instead of the theme shadow',
    );
  });
}
