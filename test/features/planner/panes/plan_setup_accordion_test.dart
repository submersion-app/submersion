import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_deco_section.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_environment_section.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/presentation/panes/plan_setup_accordion.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/providers/planner_layout_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/ccr_settings_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_sheet.dart';

import '../../../helpers/info_sheets.dart';
import '../../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _harness() => testApp(
  overrides: [settingsProvider.overrideWith((ref) => _TestSettingsNotifier())],
  locale: const Locale('en'),
  child: const SingleChildScrollView(child: PlanSetupAccordion()),
);

void main() {
  testWidgets('renders all sections collapsed; CCR hidden on OC plans', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    expect(find.byType(ExpansionTile), findsNWidgets(7));
    expect(find.byType(CcrSettingsSection), findsNothing);
    expect(find.byType(PlanDecoSection), findsNothing);
  });

  testWidgets('tapping a section expands its content', (tester) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Decompression'));
    await tester.pumpAndSettle();
    expect(find.byType(PlanDecoSection), findsOneWidget);
  });

  testWidgets('sections with text fields expand without PageStorage crash', (
    tester,
  ) async {
    // Regression: ExpansionTile + PageStorageKey persisted a bool that the
    // reserve TextField's Scrollable read back as a double scroll offset.
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gas'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsWidgets);

    // Expanding Gas pushes the Environment header below the fold, so the tap
    // derived an offset that hit nothing and the section never opened.
    await tester.ensureVisible(find.text('Environment'));
    await tester.tap(find.text('Environment'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // A collapsed ExpansionTile builds no children, so this fails if the tap
    // above is a no-op and the section never opened.
    expect(find.byType(PlanEnvironmentSection), findsOneWidget);
  });

  testWidgets('CCR section appears for CCR plans', (tester) async {
    await tester.pumpWidget(_harness());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanSetupAccordion)),
    );
    container
        .read(divePlanNotifierProvider.notifier)
        .updateMode(domain.PlanMode.ccr);
    await tester.pumpAndSettle();
    expect(find.byType(ExpansionTile), findsNWidgets(8));
    expect(find.text('CCR'), findsOneWidget);
  });

  testWidgets('SCR section appears for SCR plans (#4660)', (tester) async {
    await tester.pumpWidget(_harness());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanSetupAccordion)),
    );
    container
        .read(divePlanNotifierProvider.notifier)
        .updateMode(domain.PlanMode.scr);
    await tester.pumpAndSettle();
    expect(find.byType(ExpansionTile), findsNWidgets(8));
    expect(find.text('SCR'), findsOneWidget);
  });

  for (final mode in domain.PlanMode.values) {
    testWidgets('the contingencies info sheet names the turn rule only on '
        'open circuit: ${mode.name} (issue #6258)', (tester) async {
      await tester.pumpWidget(_harness());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlanSetupAccordion)),
      );
      container.read(divePlanNotifierProvider.notifier).updateMode(mode);
      await tester.pumpAndSettle();

      final info = find.descendant(
        of: find.byKey(const ValueKey('planSetup_contingencies')),
        matching: find.byType(HeaderInfoButton),
      );
      await tester.ensureVisible(info);
      await tester.tap(info);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('turn rule'),
        mode == domain.PlanMode.oc ? findsWidgets : findsNothing,
      );
      expect(find.textContaining('deeper and longer'), findsOneWidget);
    });
  }

  testWidgets('the contingencies info sheet names the turn rule on a loop dive '
      'an open-circuit dive follows (issue #6258)', (tester) async {
    await tester.pumpWidget(_harness());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanSetupAccordion)),
    );
    final editor = container.read(divePlanNotifierProvider.notifier);
    editor.addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
    container.read(planSeriesNotifierProvider.notifier)
      ..addDive()
      ..select(0);
    editor.updateMode(domain.PlanMode.ccr);
    await tester.pumpAndSettle();

    final info = find.descendant(
      of: find.byKey(const ValueKey('planSetup_contingencies')),
      matching: find.byType(HeaderInfoButton),
    );
    await tester.ensureVisible(info);
    await tester.tap(info);
    await tester.pumpAndSettle();
    expect(find.textContaining('turn rule'), findsWidgets);
  });

  for (final (name, mode, customBands) in [
    ('open circuit', domain.PlanMode.oc, false),
    ('a loop', domain.PlanMode.ccr, false),
    ('custom ppO2 bands', domain.PlanMode.oc, true),
  ]) {
    testWidgets('the gas info sheet explains what the form shows: $name', (
      tester,
    ) async {
      await tester.pumpWidget(_harness());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlanSetupAccordion)),
      );
      final editor = container.read(divePlanNotifierProvider.notifier);
      editor.updateMode(mode);
      if (customBands) editor.updateGasOptions(ppO2DecoBand1: 1.4);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gas'));
      await tester.pumpAndSettle();

      const optional = {'RMV factor', 'Deco ppO₂', 'Hypercapnia bailout phase'};
      final shown = {
        for (final label in optional)
          if (find.text(label).evaluate().isNotEmpty) label,
      };
      expect(shown, switch (name) {
        'open circuit' => {'RMV factor', 'Deco ppO₂'},
        'a loop' => {'Deco ppO₂', 'Hypercapnia bailout phase'},
        _ => {'RMV factor'},
      });

      final info = find.descendant(
        of: find.byKey(const ValueKey('planSetup_gas')),
        matching: find.byType(HeaderInfoButton),
      );
      await tester.ensureVisible(info);
      await tester.tap(info);
      await tester.pumpAndSettle();
      final terms = tester
          .widget<InfoSheetBody>(find.byType(InfoSheetBody))
          .content
          .terms
          .map((entry) => entry.term)
          .toSet();
      expect(terms.intersection(optional), shown);
      // Every term is a name the form itself carries.
      for (final term in terms) {
        expect(
          find.descendant(
            of: find.byType(PlanSetupAccordion),
            matching: find.text(term),
          ),
          findsWidgets,
          reason: term,
        );
      }
    });
  }

  testWidgets('setup focus expands the requested section and clears', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanSetupAccordion)),
    );
    container.read(setupFocusSectionProvider.notifier).state = 'deco';
    await tester.pumpAndSettle();
    expect(find.byType(PlanDecoSection), findsOneWidget);
    expect(container.read(setupFocusSectionProvider), isNull);
  });

  testWidgets('setup focus on an unavailable section still clears', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanSetupAccordion)),
    );
    // 'ccr' has no section on an OC plan (no controller registered). The focus
    // must still be consumed, or it would re-schedule work on every rebuild.
    container.read(setupFocusSectionProvider.notifier).state = 'ccr';
    await tester.pumpAndSettle();
    expect(container.read(setupFocusSectionProvider), isNull);
  });
  testWidgets('every section has an info icon beside its arrow', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    final tiles = find.byType(ExpansionTile);
    final count = tiles.evaluate().length;
    expect(find.byType(InfoButton), findsNWidgets(count));
    expect(find.byIcon(Icons.expand_more), findsNWidgets(count));

    await tester.tap(find.byType(InfoButton).first);
    await tester.pumpAndSettle();
    // The sheet opened and the section did not expand.
    expect(
      find.byType(BottomSheet).evaluate().isNotEmpty ||
          find.byType(Dialog).evaluate().isNotEmpty,
      isTrue,
    );
    expect(find.byType(PlanDecoSection), findsNothing);
  });

  testWidgets('every section info icon opens its sheet', (tester) async {
    tester.view.physicalSize = const Size(600, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    expect(await openEveryInfoSheet(tester), greaterThanOrEqualTo(5));
  });
}
