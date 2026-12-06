import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_editor.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/services/max_segment_duration.dart';
import 'package:submersion/features/planner/presentation/providers/max_segment_duration_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier([super.state = const AppSettings()]);

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const tank = DiveTank(id: 't1');

  Widget harness({
    PlanSegment? segment,
    double startDepth = 0,
    ValueChanged<PlanSegment>? onSave,
  }) => testApp(
    locale: const Locale('en'),
    overrides: [
      settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
    ],
    child: SegmentEditor(
      segment: segment,
      startDepth: startDepth,
      availableTanks: const [tank],
      onSave: onSave ?? (_) {},
    ),
  );

  /// The editor as a real dialog, so tapping Save can pop a route.
  Widget dialogHarness({
    PlanSegment? segment,
    double startDepth = 0,
    AppSettings settings = const AppSettings(),
    required ValueChanged<PlanSegment> onSave,
  }) => testApp(
    locale: const Locale('en'),
    overrides: [
      settingsProvider.overrideWith((ref) => _TestSettingsNotifier(settings)),
    ],
    child: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => SegmentEditor(
                segment: segment,
                startDepth: startDepth,
                availableTanks: const [tank],
                onSave: onSave,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );

  TextEditingController controllerAt(WidgetTester tester, int index) => tester
      .widgetList<TextField>(find.byType(TextField))
      .elementAt(index)
      .controller!;

  group('tank picker (#3220)', () {
    const dil = DiveTank(
      id: 'dil',
      name: 'Onboard dil',
      gasMix: GasMix(o2: 18, he: 45),
    );

    Widget lockedHarness({
      PlanSegment? segment,
      ValueChanged<PlanSegment>? onSave,
    }) => testApp(
      locale: const Locale('en'),
      overrides: [
        settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
      ],
      child: SegmentEditor(
        segment: segment,
        availableTanks: const [dil],
        tankLocked: true,
        onSave: onSave ?? (_) {},
      ),
    );

    testWidgets('a locked tank is shown by name with no picker, and the '
        'segment saves on it', (tester) async {
      PlanSegment? saved;
      await tester.pumpWidget(lockedHarness(onSave: (s) => saved = s));
      await tester.pumpAndSettle();

      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(find.text('Onboard dil'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved!.tankId, 'dil');
      expect(saved!.gasMix, dil.gasMix);
    });

    testWidgets('a segment on a tank the editor no longer offers opens on '
        'the first offered one', (tester) async {
      PlanSegment? saved;
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: SegmentEditor(
            segment: const PlanSegment(
              id: 's1',
              targetDepth: 30,
              durationSeconds: 600,
              tankId: 'bailout',
              gasMix: GasMix(o2: 50),
            ),
            availableTanks: const [dil],
            onSave: (s) => saved = s,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DropdownButton<String>), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved!.tankId, 'dil');
    });
  });

  testWidgets('asks for a depth and a duration, and nothing else', (
    tester,
  ) async {
    await tester.pumpWidget(harness(startDepth: 12));
    await tester.pumpAndSettle();

    // No segment-type picker: the phase is derived, never declared. Two text
    // fields (depth, duration) where there used to be four.
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Segment Type'), findsNothing);
    expect(find.text('Start Depth (m)'), findsNothing);
    expect(find.text('Depth (m)'), findsOneWidget);
  });

  testWidgets('a new segment seeds its depth from where it starts', (
    tester,
  ) async {
    await tester.pumpWidget(harness(startDepth: 12));
    await tester.pumpAndSettle();

    expect(controllerAt(tester, 0).text, '12');
    // Seeded at its own start depth, so it reads as a level leg until the
    // diver moves it.
    expect(find.text('Level at 12m'), findsOneWidget);
  });

  testWidgets('a new segment with no inherited depth defaults to 0', (
    tester,
  ) async {
    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    expect(controllerAt(tester, 0).text, '0');
  });

  testWidgets('a deeper target reads as a descent with the implied rate', (
    tester,
  ) async {
    await tester.pumpWidget(harness(startDepth: 12));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '30');
    await tester.pumpAndSettle();

    // 18 m over the default 20 min duration.
    expect(find.text('Descent 12m → 30m at 0.9m/min'), findsOneWidget);
  });

  testWidgets('a shallower target reads as an ascent', (tester) async {
    await tester.pumpWidget(harness(startDepth: 30));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '6');
    await tester.pumpAndSettle();

    expect(find.textContaining('Ascent 30m → 6m'), findsOneWidget);
  });

  testWidgets('a zero duration reads as a direction without a rate', (
    tester,
  ) async {
    await tester.pumpWidget(harness(startDepth: 12));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '30');
    await tester.enterText(find.byType(TextField).at(1), '0');
    await tester.pumpAndSettle();

    // No duration to divide by, so only the direction is known.
    expect(find.text('Descent 12m → 30m'), findsOneWidget);
  });

  testWidgets('a shallower target with zero duration reads as an ascent '
      'without a rate', (tester) async {
    await tester.pumpWidget(harness(startDepth: 30));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '6');
    await tester.enterText(find.byType(TextField).at(1), '0');
    await tester.pumpAndSettle();

    expect(find.text('Ascent 30m → 6m'), findsOneWidget);
    expect(find.textContaining('/min'), findsNothing);
  });

  testWidgets('a shallower target with an empty duration reads as an ascent '
      'without a rate', (tester) async {
    await tester.pumpWidget(harness(startDepth: 30));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '6');
    await tester.enterText(find.byType(TextField).at(1), '');
    await tester.pumpAndSettle();

    // An unparseable duration counts as 0, so the leg has no rate.
    expect(find.text('Ascent 30m → 6m'), findsOneWidget);
  });

  testWidgets('saving writes the target depth and duration', (tester) async {
    PlanSegment? saved;
    await tester.pumpWidget(dialogHarness(onSave: (s) => saved = s));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '30');
    await tester.enterText(find.byType(TextField).at(1), '25');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.targetDepth, 30);
    expect(saved!.durationSeconds, 25 * 60);
    expect(saved!.tankId, 't1');
  });

  testWidgets('unreadable depth blocks the segment and shows the error '
      '(#1900)', (tester) async {
    PlanSegment? saved;
    await tester.pumpWidget(dialogHarness(onSave: (s) => saved = s));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '3..0');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Enter a valid number'), findsOneWidget);
    expect(saved, isNull, reason: 'used to save a 0 m segment');
    expect(find.byType(SegmentEditor), findsOneWidget);
  });

  testWidgets('an emptied depth saves a surface leg, as it always has', (
    tester,
  ) async {
    PlanSegment? saved;
    await tester.pumpWidget(
      dialogHarness(startDepth: 12, onSave: (s) => saved = s),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(saved!.targetDepth, 0);
  });

  // The depth field shows the start depth rounded to the diver's unit; left
  // as seeded, the new segment holds that depth exactly rather than drifting
  // by the rounding into a slow ascent or descent.
  for (final (label, startDepth, settings) in [
    ('in feet', 30.48, const AppSettings(depthUnit: DepthUnit.feet)),
    ('at a fractional metre', 21.5, const AppSettings()),
  ]) {
    testWidgets('a new segment seeded $label stays level', (tester) async {
      PlanSegment? saved;
      await tester.pumpWidget(
        dialogHarness(
          startDepth: startDepth,
          settings: settings,
          onSave: (s) => saved = s,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Level: no travel to split.
      expect(find.byType(CheckboxListTile), findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(saved!.targetDepth, startDepth);
    });
  }

  testWidgets('editing preserves the setpoint and dive-mode override', (
    tester,
  ) async {
    // Regression: the old editor rebuilt the segment from its fields alone,
    // so both were silently dropped on every edit round-trip.
    const segment = PlanSegment(
      id: 's1',
      targetDepth: 20,
      durationSeconds: 600,
      tankId: 't1',
      gasMix: GasMix(),
      setpointBar: 1.3,
      diveModeOverride: PlanMode.oc,
      order: 3,
    );
    PlanSegment? saved;
    await tester.pumpWidget(
      dialogHarness(segment: segment, onSave: (s) => saved = s),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '24');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.targetDepth, 24);
    expect(saved!.setpointBar, 1.3);
    expect(saved!.diveModeOverride, PlanMode.oc);
    expect(saved!.id, 's1');
    expect(saved!.order, 3);
  });

  group('max duration hint (#5426)', () {
    Widget hintHarness({
      required PlanSegment? segment,
      double startDepth = 0,
      void Function(MaxDurationRequest)? onRequest,
    }) => testApp(
      locale: const Locale('en'),
      overrides: [
        settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        maxSegmentDurationProvider.overrideWith((ref, request) async {
          onRequest?.call(request);
          return const MaxSegmentDuration(
            status: MaxSegmentDurationStatus.found,
            maxMinutes: 42,
            limit: SegmentGasBreach(SegmentGasLimit.reserve, 't1'),
          );
        }),
      ],
      child: SegmentEditor(
        segment: segment,
        startDepth: startDepth,
        availableTanks: const [tank],
        onSave: (_) {},
      ),
    );

    const level = PlanSegment(
      id: 's1',
      targetDepth: 20,
      durationSeconds: 600,
      tankId: 't1',
      gasMix: GasMix(),
    );

    testWidgets('a level segment shows the maximum and Apply fills it in', (
      tester,
    ) async {
      MaxDurationRequest? asked;
      await tester.pumpWidget(
        hintHarness(
          segment: level,
          startDepth: 20,
          onRequest: (r) => asked = r,
        ),
      );
      await tester.pumpAndSettle();
      expect(asked!.segment.id, 's1');
      expect(asked!.isNew, isFalse);
      expect(find.textContaining('Max. 42 min'), findsOneWidget);

      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(controllerAt(tester, 1).text, '42');
    });

    testWidgets('a leg stretched across a depth change shows none', (
      tester,
    ) async {
      await tester.pumpWidget(hintHarness(segment: level));
      await tester.pumpAndSettle();
      expect(find.textContaining('Max.'), findsNothing);
    });

    testWidgets('a new segment at the surface shows none', (tester) async {
      await tester.pumpWidget(hintHarness(segment: null));
      await tester.pumpAndSettle();
      expect(find.textContaining('Max.'), findsNothing);
    });
  });
}
