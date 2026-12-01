import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_editor.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_list.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Widget harness() => testApp(
    overrides: [
      settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
    ],
    child: const SingleChildScrollView(child: SegmentList()),
  );

  /// A descent to 30 m in 1:40, then 20 min at 30 m.
  void addDescentAndBottom(ProviderContainer container) {
    final notifier = container.read(divePlanNotifierProvider.notifier);
    final tank = container.read(divePlanNotifierProvider).tanks.first;
    for (final (id, seconds) in [('down', 100), ('bottom', 1200)]) {
      notifier.addSegment(
        PlanSegment(
          id: id,
          targetDepth: 30,
          durationSeconds: seconds,
          tankId: tank.id,
          gasMix: tank.gasMix,
        ),
      );
    }
  }

  ListTile tileAt(WidgetTester tester, int index) =>
      tester.widgetList<ListTile>(find.byType(ListTile)).elementAt(index);

  testWidgets('each row shows the cumulative runtime at the end of the leg', (
    tester,
  ) async {
    await tester.pumpWidget(harness());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SegmentList)),
    );
    // Descend to 30 m in 1:40 (ceils to 2') then 20 min on the bottom, so
    // the rows read RT 2' and RT 22'.
    addDescentAndBottom(container);
    await tester.pumpAndSettle();

    expect(find.textContaining('RT 2\u2032'), findsOneWidget);
    expect(find.textContaining('RT 22\u2032'), findsOneWidget);
  });

  testWidgets('provider selection highlights the matching tile', (
    tester,
  ) async {
    await tester.pumpWidget(harness());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SegmentList)),
    );
    addDescentAndBottom(container);
    await tester.pumpAndSettle();

    final segments = container.read(divePlanNotifierProvider).segments;
    expect(segments.length, greaterThanOrEqualTo(2));

    container.read(selectedSegmentIdProvider.notifier).state = segments[1].id;
    await tester.pumpAndSettle();

    expect(tileAt(tester, 0).selected, isFalse);
    expect(tileAt(tester, 1).selected, isTrue);
  });

  testWidgets('tapping a tile drives the selection provider', (tester) async {
    await tester.pumpWidget(harness());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SegmentList)),
    );
    container
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
    await tester.pumpAndSettle();
    final segments = container.read(divePlanNotifierProvider).segments;

    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();

    expect(container.read(selectedSegmentIdProvider), segments.first.id);
  });

  testWidgets(
    'add-segment dialog seeds start depth from the previous segment end depth',
    (tester) async {
      await tester.pumpWidget(harness());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SegmentList)),
      );
      container
          .read(divePlanNotifierProvider.notifier)
          .addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
      await tester.pumpAndSettle();
      final expectedDepth = container
          .read(divePlanNotifierProvider)
          .segments
          .last
          .targetDepth;

      await tester.tap(find.byTooltip('Add Segment'));
      await tester.pumpAndSettle();

      final editor = tester.widget<SegmentEditor>(find.byType(SegmentEditor));
      expect(editor.startDepth, expectedDepth);
    },
  );

  testWidgets('add-segment dialog seeds start depth at 0 for an empty plan', (
    tester,
  ) async {
    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Add Segment'));
    await tester.pumpAndSettle();

    final editor = tester.widget<SegmentEditor>(find.byType(SegmentEditor));
    expect(editor.startDepth, 0.0);
  });
}
