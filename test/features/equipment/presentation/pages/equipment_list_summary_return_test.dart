import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_list_page.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_set_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_query_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_summary_widget.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/equipment_query_fakes.dart';
import '../../../../helpers/mock_providers.dart';

class _MockEquipNotifier extends StateNotifier<AsyncValue<List<EquipmentItem>>>
    implements EquipmentListNotifier {
  _MockEquipNotifier() : super(const AsyncValue.data(<EquipmentItem>[]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _EmptyTagList extends StateNotifier<AsyncValue<List<Tag>>>
    implements TagListNotifier {
  _EmptyTagList() : super(const AsyncValue.data([]));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EmptySetList extends StateNotifier<AsyncValue<List<EquipmentSet>>>
    implements EquipmentSetListNotifier {
  _EmptySetList() : super(const AsyncValue.data(<EquipmentSet>[]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<void> _pump(
  WidgetTester tester, {
  required Size window,
  String initialLocation = '/equipment',
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = window;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();

  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/equipment',
        builder: (context, state) => const EquipmentListPage(),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        currentDiverIdProvider.overrideWith(
          (ref) => MockCurrentDiverIdNotifier(),
        ),
        equipmentByStatusProvider.overrideWith(
          (ref, status) => <EquipmentItem>[],
        ),
        activeEquipmentProvider.overrideWith((ref) async => <EquipmentItem>[]),
        equipmentListNotifierProvider.overrideWith(
          (ref) => _MockEquipNotifier(),
        ),
        tagListNotifierProvider.overrideWith((ref) => _EmptyTagList()),
        equipmentSetListNotifierProvider.overrideWith((ref) => _EmptySetList()),
        fakeEquipmentQueryIds(),
        // The item stays listed, so the list remembers it (#3301).
        rememberedEquipmentIdProvider.overrideWith(
          (ref) => const AsyncData('e1'),
        ),
        allEquipmentProvider.overrideWith((ref) async => <EquipmentItem>[]),
        equipmentListViewModeProvider.overrideWith(
          (ref) => ListViewMode.detailed,
        ),
        equipmentSortProvider.overrideWith(
          (ref) => const SortState(
            field: EquipmentSortField.name,
            direction: SortDirection.ascending,
          ),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Issue #5330: on a wide window, once an item is open in the details pane,
/// tapping "Equipment" in the list header's switch (the name already showing)
/// takes the diver back to the Equipment summary.

final _switcher = find.byKey(const ValueKey('equipment_section_toggle'));

void main() {
  testWidgets('wide: the Equipment name returns an open item to the summary', (
    tester,
  ) async {
    await _pump(
      tester,
      window: const Size(1400, 900),
      initialLocation: '/equipment?selected=e1',
    );
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final router = GoRouter.of(tester.element(_switcher));
    expect(find.byType(EquipmentSummaryWidget), findsNothing);

    await tester.tap(
      find.descendant(
        of: _switcher,
        matching: find.text(l10n.equipment_tab_equipment),
      ),
    );
    await tester.pumpAndSettle();

    expect(router.state.uri.toString(), '/equipment');
    expect(find.byType(EquipmentSummaryWidget), findsOneWidget);
  });
}
