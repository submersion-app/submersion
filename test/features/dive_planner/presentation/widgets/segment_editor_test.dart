import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_editor.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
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
    double descentRate = 18,
    double ascentRate = 9,
    AppSettings settings = const AppSettings(),
    void Function(PlanSegment, SegmentRoute?)? onSave,
  }) => testApp(
    locale: const Locale('en'),
    overrides: [
      settingsProvider.overrideWith((ref) => _TestSettingsNotifier(settings)),
    ],
    child: SegmentEditor(
      segment: segment,
      startDepth: startDepth,
      descentRate: descentRate,
      ascentRate: ascentRate,
      availableTanks: const [tank],
      onSave: onSave ?? (_, _) {},
    ),
  );

  /// The editor as a real dialog, so tapping Save can pop a route.
  Widget dialogHarness({
    PlanSegment? segment,
    double startDepth = 0,
    AppSettings settings = const AppSettings(),
    required void Function(PlanSegment, SegmentRoute?) onSave,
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
                descentRate: 18,
                ascentRate: 9,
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
      void Function(PlanSegment, SegmentRoute?)? onSave,
    }) => testApp(
      locale: const Locale('en'),
      overrides: [
        settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
      ],
      child: SegmentEditor(
        segment: segment,
        descentRate: 18,
        ascentRate: 9,
        availableTanks: const [dil],
        tankLocked: true,
        onSave: onSave ?? (_, _) {},
      ),
    );

    testWidgets('the picker lists the tanks in gas order and still opens on '
        'the first offered (issue #5806)', (tester) async {
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: SegmentEditor(
            descentRate: 18,
            ascentRate: 9,
            availableTanks: const [
              DiveTank(id: 'rich', name: 'Rich', gasMix: GasMix(o2: 50)),
              DiveTank(
                id: 'lean',
                name: 'Lean',
                gasMix: GasMix(o2: 18, he: 45),
                order: 1,
              ),
            ],
            onSave: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final picker = tester.widget<DropdownButton<String>>(
        find.byType(DropdownButton<String>),
      );
      expect(picker.items!.map((i) => i.value), ['lean', 'rich']);
      expect(picker.value, 'rich');
    });

    testWidgets('a locked tank is shown by name with no picker, and the '
        'segment saves on it', (tester) async {
      PlanSegment? saved;
      await tester.pumpWidget(lockedHarness(onSave: (s, _) => saved = s));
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
            descentRate: 18,
            ascentRate: 9,
            availableTanks: const [dil],
            onSave: (s, _) => saved = s,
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
    // The summary names no rate; only the checkbox below names the
    // configured one (#5424).
    expect(find.textContaining('Ascent 30m → 6m at'), findsNothing);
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
    await tester.pumpWidget(dialogHarness(onSave: (s, _) => saved = s));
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
    await tester.pumpWidget(dialogHarness(onSave: (s, _) => saved = s));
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
      dialogHarness(startDepth: 12, onSave: (s, _) => saved = s),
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
          onSave: (s, _) => saved = s,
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
      dialogHarness(segment: segment, onSave: (s, _) => saved = s),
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
      void Function(PlanSegment, SegmentRoute?)? onSave,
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
        descentRate: 18,
        ascentRate: 9,
        availableTanks: const [tank],
        onSave: onSave ?? (_, _) {},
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

    testWidgets('an applied maximum is what the segment saves with', (
      tester,
    ) async {
      // Apply writes the field without typing in it; the save must still
      // take the applied minutes, not the segment's own duration (#5431).
      PlanSegment? saved;
      await tester.pumpWidget(
        hintHarness(
          segment: level,
          startDepth: 20,
          onSave: (s, _) => saved = s,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(saved!.durationSeconds, 42 * 60);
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

  group('rate split (#5424)', () {
    PlanSegment leg({
      required double depth,
      required int minutes,
      bool split = true,
    }) => PlanSegment(
      id: 's1',
      targetDepth: depth,
      durationSeconds: minutes * 60,
      tankId: 't1',
      gasMix: const GasMix(),
      splitAtConfiguredRate: split,
    );

    testWidgets('the checkbox names the descent rate and where the rest of '
        'the time goes', (tester) async {
      await tester.pumpWidget(
        harness(segment: leg(depth: 60, minutes: 29), descentRate: 22),
      );
      await tester.pumpAndSettle();

      expect(find.text('Descend at 22m/min'), findsOneWidget);
      expect(find.text('Remaining time at 60m'), findsOneWidget);
      expect(find.text('Use configured rate'), findsNothing);
    });

    testWidgets('a shallower target names the ascent rate', (tester) async {
      await tester.pumpWidget(
        harness(segment: leg(depth: 21, minutes: 10), startDepth: 40),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ascend at 9m/min'), findsOneWidget);
      expect(find.text('Remaining time at 21m'), findsOneWidget);
    });

    testWidgets('a fractional rate keeps its decimal', (tester) async {
      await tester.pumpWidget(
        harness(
          segment: leg(depth: 21, minutes: 10),
          startDepth: 40,
          ascentRate: 4.5,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ascend at 4.5m/min'), findsOneWidget);
    });

    testWidgets('checked, the summary shows the travel at the configured '
        'rate and the hold after it', (tester) async {
      await tester.pumpWidget(
        harness(segment: leg(depth: 60, minutes: 29), descentRate: 22),
      );
      await tester.pumpAndSettle();

      // 60 m at 22 m/min is 164 s of travel; 1740 - 164 = 1576 s of hold.
      expect(
        find.text(
          'Descent 0m → 60m at 22m/min (2:44 min), then 26:16 min at 60m',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('2.1m/min'), findsNothing);
    });

    testWidgets('checked, an ascent summary shows travel and hold', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(segment: leg(depth: 21, minutes: 10), startDepth: 30),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Ascent 30m → 21m at 9m/min (1:00 min), then 9:00 min at 21m',
        ),
        findsOneWidget,
      );
    });

    testWidgets('checked, a duration too short for the travel reads as the '
        'travel alone', (tester) async {
      await tester.pumpWidget(
        harness(segment: leg(depth: 60, minutes: 2), descentRate: 22),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Descent 0m → 60m at 22m/min takes 2:44 min'),
        findsOneWidget,
      );
    });

    testWidgets('unchecked, the summary is the average over the duration', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(
          segment: leg(depth: 60, minutes: 29, split: false),
          descentRate: 22,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Descent 0m → 60m at 2.1m/min'), findsOneWidget);
    });

    testWidgets('ticking the box keeps the dialog the same width', (
      tester,
    ) async {
      // Desktop width, so the dialog is not already at its maximum.
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        dialogHarness(
          segment: leg(depth: 60, minutes: 29, split: false),
          onSave: (_, _) {},
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // The dialog's visible card, not the full-screen box around it.
      final dialogSurface = find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Material),
          )
          .first;
      final before = tester.getSize(dialogSurface).width;

      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();

      // The longer split summary wraps instead of widening the dialog, so
      // the checkbox does not jump away from under the pointer.
      expect(tester.getSize(dialogSurface).width, before);
    });

    testWidgets('ticking the box switches the summary live', (tester) async {
      await tester.pumpWidget(
        harness(
          segment: leg(depth: 60, minutes: 29, split: false),
          descentRate: 22,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Descent 0m → 60m at 22m/min (2:44 min), then 26:16 min at 60m',
        ),
        findsOneWidget,
      );
    });
  });

  group('rounding on open (#5431)', () {
    const imperial = AppSettings(depthUnit: DepthUnit.feet);

    PlanSegment seg({
      required double depth,
      required int seconds,
      bool split = false,
    }) => PlanSegment(
      id: 's1',
      targetDepth: depth,
      durationSeconds: seconds,
      tankId: 't1',
      gasMix: const GasMix(),
      splitAtConfiguredRate: split,
    );

    testWidgets('a level leg after a metric depth stays level in feet', (
      tester,
    ) async {
      // 60 m shows as 197 ft, which reads back as 60.05 m.
      await tester.pumpWidget(
        harness(
          segment: seg(depth: 60, seconds: 600),
          startDepth: 60,
          settings: imperial,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Level at 197ft'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
    });

    testWidgets('a level leg at a fractional depth stays level', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(segment: seg(depth: 23.4, seconds: 600), startDepth: 23.4),
      );
      await tester.pumpAndSettle();

      expect(find.text('Level at 23m'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
    });

    testWidgets('saving untouched keeps the exact depth and duration', (
      tester,
    ) async {
      PlanSegment? saved;
      await tester.pumpWidget(
        dialogHarness(
          segment: seg(depth: 23.4, seconds: 150),
          startDepth: 12,
          onSave: (s, _) => saved = s,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(saved!.targetDepth, 23.4, reason: 'used to save 23');
      expect(saved!.durationSeconds, 150, reason: 'used to save 120');
    });

    testWidgets('an edited field is still written as typed', (tester) async {
      PlanSegment? saved;
      await tester.pumpWidget(
        dialogHarness(
          segment: seg(depth: 23.4, seconds: 150),
          startDepth: 12,
          onSave: (s, _) => saved = s,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '25');
      await tester.enterText(find.byType(TextField).at(1), '4');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(saved!.targetDepth, 25);
      expect(saved!.durationSeconds, 240);
    });

    testWidgets('the split summary uses the real duration in seconds', (
      tester,
    ) async {
      // 30 m at 18 m/min is 100 s of travel; 150 - 100 leaves a 50 s hold.
      await tester.pumpWidget(
        harness(segment: seg(depth: 30, seconds: 150, split: true)),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Descent 0m → 30m at 18m/min (1:40 min), then 0:50 min at 30m',
        ),
        findsOneWidget,
      );
    });

    testWidgets('typing the start depth as shown makes the leg level, and '
        'saves the exact start depth', (tester) async {
      PlanSegment? saved;
      await tester.pumpWidget(
        dialogHarness(
          segment: seg(depth: 30, seconds: 600),
          startDepth: 60,
          settings: imperial,
          onSave: (s, _) => saved = s,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '197');
      await tester.pumpAndSettle();
      expect(find.text('Level at 197ft'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved!.targetDepth, 60, reason: 'used to save 60.05 m');
    });

    testWidgets('a change smaller than one shown unit shows a decimal', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(segment: seg(depth: 23.4, seconds: 600), startDepth: 23),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Descent 23.0m → 23.4m'), findsOneWidget);
    });

    testWidgets('a cleared depth is the surface, even from a start depth '
        'that rounds to 0', (tester) async {
      PlanSegment? saved;
      await tester.pumpWidget(
        dialogHarness(
          segment: seg(depth: 6, seconds: 120),
          startDepth: 0.4,
          onSave: (s, _) => saved = s,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(saved!.targetDepth, 0);
    });

    testWidgets('typing the shown values back keeps the exact ones', (
      tester,
    ) async {
      PlanSegment? saved;
      await tester.pumpWidget(
        dialogHarness(
          segment: seg(depth: 23.4, seconds: 150),
          startDepth: 12,
          onSave: (s, _) => saved = s,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '24');
      await tester.enterText(find.byType(TextField).at(1), '3');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '23');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(saved!.targetDepth, 23.4);
      expect(saved!.durationSeconds, 150);
    });

    testWidgets('a typed decimal is taken as typed, not snapped to the '
        'start depth', (tester) async {
      PlanSegment? saved;
      await tester.pumpWidget(
        dialogHarness(
          segment: seg(depth: 30, seconds: 600),
          startDepth: 23.4,
          onSave: (s, _) => saved = s,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '23.0');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(saved!.targetDepth, 23);
    });
  });
}
