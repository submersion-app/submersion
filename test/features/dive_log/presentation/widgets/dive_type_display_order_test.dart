import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_list_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/view_config_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_dive_list_tile.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_details_section.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_hero_header.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_type_badge_row.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_type_multi_select_field.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import '../../../../helpers/mock_providers.dart';

class _TestCardConfigNotifier extends CardViewConfigNotifier {
  _TestCardConfigNotifier() : super.withMode(ListViewMode.detailed) {
    state = CardViewConfig.defaultDetailed();
  }
}

/// A dive's own types are shown in the diver's order of dive types, display
/// only (issue #5418).
void main() {
  DiveTypeEntity type(String id, String name, {bool builtIn = true}) =>
      DiveTypeEntity(
        id: id,
        name: name,
        isBuiltIn: builtIn,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

  // diveTypesProvider already returns the diver's order; the dive stores its
  // types the other way round.
  final diverOrder = [
    type('wreck', 'Wreck'),
    type('night', 'Night'),
    type('muck', 'Muck', builtIn: false),
    type('boat', 'Boat'),
  ];
  const stored = ['muck', 'night', 'wreck'];
  const expectedLabels = ['Wreck', 'Night', 'Muck'];

  Widget app(Widget child) => ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      diveTypesProvider.overrideWith((ref) async => diverOrder),
      detailedCardConfigProvider.overrideWith(
        (ref) => _TestCardConfigNotifier(),
      ),
    ].cast(),
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );

  DiveSummary summary() => DiveSummary(
    id: 'd1',
    diveNumber: 7,
    dateTime: DateTime(2026, 3, 15),
    siteName: 'Blue Hole',
    maxDepth: 20.0,
    bottomTime: const Duration(minutes: 30),
    diveTypeIds: stored,
    sortTimestamp: 0,
  );

  List<String> badgeLabels(WidgetTester tester) =>
      tester.widget<DiveTypeBadgeRow>(find.byType(DiveTypeBadgeRow)).labels;

  Widget listTile({required bool compact, required bool threadOrder}) =>
      Consumer(
        builder: (context, ref, _) {
          final resolve = watchDiveTypeShortLabelResolver(ref, context.l10n);
          final isVisible = watchDiveTypeListVisibilityPredicate(ref);
          final order = threadOrder ? watchDiveTypeIdOrder(ref) : null;
          return compact
              ? CompactDiveListTile(
                  diveId: 'd1',
                  diveNumber: 7,
                  dateTime: DateTime(2026, 3, 15),
                  siteName: 'Blue Hole',
                  maxDepth: 20.0,
                  duration: const Duration(minutes: 30),
                  summary: summary(),
                  onTap: () {},
                  diveTypeShortLabelResolver: resolve,
                  diveTypeListVisibilityPredicate: isVisible,
                  diveTypeIdOrder: order,
                )
              : DiveListTile(
                  diveId: 'd1',
                  diveNumber: 7,
                  dateTime: DateTime(2026, 3, 15),
                  siteName: 'Blue Hole',
                  maxDepth: 20.0,
                  duration: const Duration(minutes: 30),
                  summary: summary(),
                  onTap: () {},
                  diveTypeShortLabelResolver: resolve,
                  diveTypeListVisibilityPredicate: isVisible,
                  diveTypeIdOrder: order,
                );
        },
      );

  testWidgets("CompactDiveListTile badges follow the diver's order", (
    tester,
  ) async {
    await tester.pumpWidget(app(listTile(compact: true, threadOrder: true)));
    await tester.pumpAndSettle();
    expect(badgeLabels(tester), expectedLabels);
  });

  testWidgets("DiveListTile badges follow the diver's order", (tester) async {
    await tester.pumpWidget(app(listTile(compact: false, threadOrder: true)));
    await tester.pumpAndSettle();
    expect(badgeLabels(tester), expectedLabels);
  });

  testWidgets('with no order threaded in, the stored order is kept', (
    tester,
  ) async {
    await tester.pumpWidget(app(listTile(compact: true, threadOrder: false)));
    await tester.pumpAndSettle();
    expect(badgeLabels(tester), ['Muck', 'Night', 'Wreck']);
  });

  testWidgets("the hero header badges follow the diver's order", (
    tester,
  ) async {
    final dive = Dive(
      id: 'd1',
      diveNumber: 7,
      dateTime: DateTime.utc(2026, 5, 1, 9),
      diveTypeIds: stored,
    );
    await tester.pumpWidget(
      app(
        DiveHeroHeader(dive: dive, units: const UnitFormatter(AppSettings())),
      ),
    );
    await tester.pumpAndSettle();
    expect(badgeLabels(tester), expectedLabels);
  });

  testWidgets("the detail Dive type row lists types in the diver's order", (
    tester,
  ) async {
    final dive = Dive(
      id: 'd1',
      diveNumber: 7,
      dateTime: DateTime.utc(2026, 5, 1, 9),
      diveTypeIds: stored,
    );
    await tester.pumpWidget(
      app(SingleChildScrollView(child: DiveDetailsSection(dive: dive))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Wreck, Night, Muck'), findsOneWidget);
  });

  testWidgets(
    "the multi-select chips follow the diver's order, and a change keeps "
    'the stored order',
    (tester) async {
      List<String>? changed;
      await tester.pumpWidget(
        app(
          DiveTypeMultiSelectField(
            selectedTypeIds: stored,
            onChanged: (ids) => changed = ids,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chips = [
        for (final chip in tester.widgetList<Chip>(find.byType(Chip)))
          (chip.label as Text).data,
      ];
      expect(chips, expectedLabels);

      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Boat'));
      await tester.pumpAndSettle();

      expect(changed, [...stored, 'boat']);
    },
  );
}
