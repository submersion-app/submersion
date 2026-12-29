import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/data/services/plan_slate_pdf_service.dart';
import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_annotation_editing.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_annotation_sheet.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_annotations_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/planner_results.dart';
import '../../helpers/test_app.dart';

/// The editor, the Plan Setup list and the slate rows of plan notes
/// (issue #3533).
class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _units = UnitFormatter(AppSettings());

const _junction = PlanAnnotation(
  id: 'n-junction',
  runtimeSeconds: 125,
  depthMeters: 21.37,
  tag: 'First T',
  icon: PlanAnnotationIcon.junction,
  description: 'Jump left',
);

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('the note sheet', () {
    late PlanAnnotationSheetResult? result;

    Future<void> open(WidgetTester tester, {PlanAnnotation? existing}) async {
      result = null;
      await tester.pumpWidget(
        testApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showPlanAnnotationSheet(
                context,
                existing: existing,
                seconds: 600,
                depthMeters: 21,
                units: _units,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('a new note needs a tag, then keeps what was entered', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('New note'), findsOneWidget);
      expect(find.byKey(const ValueKey('planAnnotation_delete')), findsNothing);

      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_save')),
      );
      expect(find.text('Enter a tag'), findsOneWidget);
      expect(result, isNull);

      await tester.enterText(
        find.byKey(const ValueKey('planAnnotation_tag')),
        '  Drop stage  ',
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_icon_stageDrop')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('planAnnotation_time')),
        '12.5',
      );
      await tester.enterText(
        find.byKey(const ValueKey('planAnnotation_description')),
        'Clip to the line',
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_save')),
      );

      final saved = (result! as PlanAnnotationSaved).annotation;
      expect(saved.tag, 'Drop stage');
      expect(saved.icon, PlanAnnotationIcon.stageDrop);
      expect(saved.runtimeSeconds, 750);
      expect(saved.depthMeters, 21);
      expect(saved.description, 'Clip to the line');
      expect(saved.id, isNotEmpty);
    });

    testWidgets('a time or depth that is not a number is refused', (
      tester,
    ) async {
      await open(tester);
      await tester.enterText(
        find.byKey(const ValueKey('planAnnotation_tag')),
        'T',
      );
      await tester.enterText(
        find.byKey(const ValueKey('planAnnotation_depth')),
        '',
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_save')),
      );
      expect(result, isNull);
      expect(find.text('New note'), findsOneWidget);
    });

    testWidgets('editing keeps untouched values exact and can clear the icon', (
      tester,
    ) async {
      await open(tester, existing: _junction);
      expect(find.text('Edit note'), findsOneWidget);
      expect(find.text('First T'), findsOneWidget);

      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_icon_none')),
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_save')),
      );

      final saved = (result! as PlanAnnotationSaved).annotation;
      expect(saved.id, _junction.id);
      // Shown as 2.1 min and 21.4 m, saved as they were.
      expect(saved.runtimeSeconds, 125);
      expect(saved.depthMeters, 21.37);
      expect(saved.icon, isNull);
      expect(saved.description, 'Jump left');
    });

    testWidgets('editing offers Delete', (tester) async {
      await open(tester, existing: _junction);
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_delete')),
      );
      expect(result, isA<PlanAnnotationDeleted>());
    });

    testWidgets('the tag stops at its maximum length', (tester) async {
      await open(tester);
      await tester.enterText(
        find.byKey(const ValueKey('planAnnotation_tag')),
        'x' * 40,
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_save')),
      );
      final saved = (result! as PlanAnnotationSaved).annotation;
      expect(saved.tag.length, PlanAnnotation.maxTagLength);
    });
  });

  group('the Notes section', () {
    Future<ProviderContainer> pump(
      WidgetTester tester, {
      bool locked = false,
    }) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...plannerResultsInline(),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            if (locked) planLockedProvider.overrideWithValue(true),
          ],
          child: const SingleChildScrollView(child: PlanAnnotationsSection()),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlanAnnotationsSection)),
      );
      container
          .read(divePlanNotifierProvider.notifier)
          .addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('an empty plan says how to add a note', (tester) async {
      await pump(tester);
      expect(find.textContaining('No notes yet'), findsOneWidget);
    });

    testWidgets('Add note starts at the end of the plan and adds it', (
      tester,
    ) async {
      final container = await pump(tester);
      final (seconds, depth) = planAnnotationDefaultPoint(
        container.read(divePlanNotifierProvider),
      );
      expect(depth, 30);
      // The quick plan's one leg includes its descent (#5183).
      expect(seconds, 20 * 60);

      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_add')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('planAnnotation_tag')),
        'Turn here',
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_save')),
      );

      final notes = container.read(divePlanNotifierProvider).annotations;
      expect(notes.single.tag, 'Turn here');
      expect(notes.single.runtimeSeconds, seconds);
      expect(notes.single.depthMeters, 30);
      expect(find.text('Turn here'), findsOneWidget);
      expect(find.textContaining('No notes yet'), findsNothing);
    });

    testWidgets('a row opens its note, whose Delete removes it', (
      tester,
    ) async {
      final container = await pump(tester);
      container
          .read(divePlanNotifierProvider.notifier)
          .addAnnotation(_junction);
      await tester.pumpAndSettle();
      expect(find.textContaining('2:05'), findsOneWidget);
      expect(find.textContaining('Jump left'), findsOneWidget);

      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_row_n-junction')),
      );
      expect(find.text('Edit note'), findsOneWidget);
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_delete')),
      );
      expect(container.read(divePlanNotifierProvider).annotations, isEmpty);
    });

    testWidgets('a note is still added when the list is gone by the time the '
        'sheet closes', (tester) async {
      // A layout switch (rotation, resize) can dispose the widget that
      // opened the sheet while it is open.
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...plannerResultsInline(),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: ValueListenableBuilder<bool>(
            valueListenable: shown,
            builder: (context, value, _) => value
                ? const SingleChildScrollView(child: PlanAnnotationsSection())
                : const SizedBox.shrink(),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlanAnnotationsSection)),
      );
      container
          .read(divePlanNotifierProvider.notifier)
          .addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
      await tester.pumpAndSettle();

      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_add')),
      );
      shown.value = false;
      await tester.pumpAndSettle();
      expect(find.byType(PlanAnnotationsSection), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('planAnnotation_tag')),
        'Kept',
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('planAnnotation_save')),
      );
      expect(tester.takeException(), isNull);
      expect(
        container.read(divePlanNotifierProvider).annotations.single.tag,
        'Kept',
      );
    });

    testWidgets('a locked plan lists its notes and edits none', (tester) async {
      final container = await pump(tester, locked: true);
      container
          .read(divePlanNotifierProvider.notifier)
          .addAnnotation(_junction);
      await tester.pumpAndSettle();

      expect(find.text('First T'), findsOneWidget);
      expect(find.byKey(const ValueKey('planAnnotation_add')), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('planAnnotation_row_n-junction')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit note'), findsNothing);
    });
  });

  group('pure helpers', () {
    test('a runtime reads as minutes and seconds', () {
      expect(formatPlanRuntime(0), '0:00');
      expect(formatPlanRuntime(125), '2:05');
      expect(formatPlanRuntime(5700), '95:00');
      expect(formatPlanRuntime(-5), '0:00');
    });

    test('a slate row prints the tag, with the description after it', () {
      expect(planSlateAnnotationCells(_junction, _units), [
        '2:05',
        '21m',
        'First T: Jump left',
      ]);
      expect(
        planSlateAnnotationCells(
          _junction.copyWith(description: ''),
          _units,
        ).last,
        'First T',
      );
    });
  });
}
