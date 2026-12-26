import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/planner/presentation/widgets/ccr_ascent_stages_control.dart';
import 'package:submersion/features/planner/presentation/widgets/ccr_ascent_stages_editor.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_app.dart';

const _metric = UnitFormatter(AppSettings());
const _imperial = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));

const _stages = [
  SetpointStage(depthMeters: 21, setpointBar: 1.4),
  SetpointStage(depthMeters: 6, setpointBar: 1.5),
];

/// Hosts the control and keeps the stages it reports, as the planner's
/// notifier does.
class _Host extends StatefulWidget {
  const _Host({required this.initial, required this.defaults, this.units});

  final List<SetpointStage>? initial;
  final List<SetpointStage> defaults;
  final UnitFormatter? units;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late List<SetpointStage>? stages = widget.initial;

  /// Another plan's stages, as when the diver opens one.
  void load(List<SetpointStage> other) => setState(() => stages = other);

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      children: [
        CcrAscentStagesControl(
          stages: stages,
          defaultStages: widget.defaults,
          units: widget.units ?? _metric,
          onChanged: (s) => setState(() => stages = s),
        ),
        // Somewhere for focus to go when a test leaves the editor.
        const TextField(key: Key('elsewhere')),
      ],
    ),
  );
}

Future<_HostState> _pump(
  WidgetTester tester, {
  List<SetpointStage>? initial,
  List<SetpointStage> defaults = const [],
  UnitFormatter? units,
  double width = 800,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      child: _Host(initial: initial, defaults: defaults, units: units),
    ),
  );
  await tester.pumpAndSettle();
  return tester.state<_HostState>(find.byType(_Host));
}

Finder _field(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(PlanNumberField));

void main() {
  group('formatAscentStages', () {
    testWidgets('lists the stages deepest first, in the depth unit', (
      tester,
    ) async {
      await _pump(tester, defaults: _stages.reversed.toList());
      expect(find.text('1.4 bar from 21m, 1.5 bar from 6m'), findsOneWidget);
    });

    testWidgets('says none when there are none', (tester) async {
      await _pump(tester);
      expect(
        find.text('None: the ascent keeps the setpoints above'),
        findsOneWidget,
      );
    });
  });

  group('CcrAscentStagesControl', () {
    testWidgets('Default follows Settings with no rows to edit', (
      tester,
    ) async {
      await _pump(tester, defaults: _stages);
      expect(find.byType(CcrAscentStagesEditor), findsNothing);
    });

    testWidgets('Off gives the plan an empty list', (tester) async {
      final host = await _pump(tester, defaults: _stages);
      await tester.tap(find.text('Off'));
      await tester.pumpAndSettle();
      expect(host.stages, isEmpty);
      expect(
        find.text('No setpoint switches on this plan\'s ascent'),
        findsOneWidget,
      );
    });

    testWidgets('Custom starts from the Settings stages', (tester) async {
      final host = await _pump(tester, defaults: _stages);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      expect(host.stages, _stages);
      expect(_field('Setpoint'), findsNWidgets(2));
      expect(_field('Depth'), findsNWidgets(2));
    });

    testWidgets('Custom with no Settings stages starts with one row', (
      tester,
    ) async {
      final host = await _pump(tester);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      expect(host.stages, hasLength(1));
      expect(_field('Setpoint'), findsOneWidget);
    });

    testWidgets('Default clears the plan\'s own stages', (tester) async {
      final host = await _pump(tester, initial: _stages);
      await tester.tap(find.text('Default'));
      await tester.pumpAndSettle();
      expect(host.stages, isNull);
    });
  });

  group('CcrAscentStagesEditor', () {
    testWidgets('Add switch adds a shallower, richer row', (tester) async {
      final host = await _pump(tester, initial: _stages);
      await tester.tap(find.text('Add switch'));
      await tester.pumpAndSettle();
      expect(host.stages, [
        ..._stages,
        const SetpointStage(depthMeters: 3, setpointBar: 1.6),
      ]);
    });

    testWidgets('removing the last row leaves the plan Off', (tester) async {
      final host = await _pump(
        tester,
        initial: const [SetpointStage(depthMeters: 6, setpointBar: 1.5)],
      );
      await tester.tap(find.byTooltip('Remove switch'));
      await tester.pumpAndSettle();
      expect(host.stages, isEmpty);
      expect(find.byType(CcrAscentStagesEditor), findsNothing);
    });

    testWidgets('rows sort deepest first once focus leaves the editor', (
      tester,
    ) async {
      final host = await _pump(tester, initial: _stages);
      // Make the 6 m row the deepest.
      final depthBoxes = find.descendant(
        of: _field('Depth'),
        matching: find.byType(TextField),
      );
      await tester.enterText(depthBoxes.last, '30');
      await tester.pump();
      // Still in entry order while the box has focus.
      expect(host.stages, const [
        SetpointStage(depthMeters: 21, setpointBar: 1.4),
        SetpointStage(depthMeters: 30, setpointBar: 1.5),
      ]);
      await tester.tap(find.byKey(const Key('elsewhere')));
      await tester.pumpAndSettle();
      expect(host.stages, const [
        SetpointStage(depthMeters: 30, setpointBar: 1.5),
        SetpointStage(depthMeters: 21, setpointBar: 1.4),
      ]);
    });

    testWidgets('stages changed from outside replace the rows', (tester) async {
      final host = await _pump(tester, initial: _stages);
      host.load(const [
        SetpointStage(depthMeters: 9, setpointBar: 1.6),
        SetpointStage(depthMeters: 40, setpointBar: 1.3),
      ]);
      await tester.pumpAndSettle();

      List<double?> values(String label) => [
        for (final field in tester.widgetList<PlanNumberField>(_field(label)))
          field.value,
      ];
      expect(values('Depth'), [40, 9]);
      expect(values('Setpoint'), [1.3, 1.6]);
    });

    testWidgets('two rows at one depth mark the one not used', (tester) async {
      final host = await _pump(
        tester,
        initial: const [
          SetpointStage(depthMeters: 6, setpointBar: 1.4),
          SetpointStage(depthMeters: 21, setpointBar: 1.3),
          SetpointStage(depthMeters: 6, setpointBar: 1.6),
        ],
      );
      expect(
        find.text('Not used: another switch has the same depth'),
        findsOneWidget,
      );
      // The deepest first; the 6 m rows keep their order, so the 1.6 bar
      // row the engine uses stays last.
      final setpointBoxes = find.descendant(
        of: _field('Setpoint'),
        matching: find.byType(TextField),
      );
      final shown = [
        for (final box in setpointBoxes.evaluate())
          (box.widget as TextField).controller!.text,
      ];
      expect(shown, ['1.3', '1.4', '1.6']);
      final note = tester.getTopLeft(
        find.text('Not used: another switch has the same depth'),
      );
      expect(note.dy, greaterThan(tester.getTopLeft(setpointBoxes.at(1)).dy));
      expect(note.dy, lessThan(tester.getTopLeft(setpointBoxes.at(2)).dy));
      expect(
        SetpointStage.normalize(host.stages!).last,
        const SetpointStage(depthMeters: 6, setpointBar: 1.6),
      );
    });

    testWidgets('sorting keeps rows at one depth in their order', (
      tester,
    ) async {
      final host = await _pump(tester, initial: _stages);
      final depthBoxes = find.descendant(
        of: _field('Depth'),
        matching: find.byType(TextField),
      );
      await tester.enterText(depthBoxes.last, '21');
      await tester.pump();
      await tester.tap(find.byKey(const Key('elsewhere')));
      await tester.pumpAndSettle();
      expect(host.stages, const [
        SetpointStage(depthMeters: 21, setpointBar: 1.4),
        SetpointStage(depthMeters: 21, setpointBar: 1.5),
      ]);
      expect(
        find.text('Not used: another switch has the same depth'),
        findsOneWidget,
      );
    });

    testWidgets('a typed depth matches a stored one in feet', (tester) async {
      // 20 ft as Settings store it, to the millimeter; typing it lands a
      // fraction of a millimeter away.
      final host = await _pump(
        tester,
        initial: const [
          SetpointStage(depthMeters: 6.096, setpointBar: 1.4),
          SetpointStage(depthMeters: 3.048, setpointBar: 1.6),
        ],
        units: _imperial,
      );
      const note = 'Not used: another switch has the same depth';
      expect(find.text(note), findsNothing);
      await tester.enterText(
        find
            .descendant(of: _field('Depth'), matching: find.byType(TextField))
            .last,
        '20',
      );
      await tester.pump();
      expect(find.text(note), findsOneWidget);
      await tester.tap(find.byKey(const Key('elsewhere')));
      await tester.pumpAndSettle();
      expect(find.text(note), findsOneWidget);
      // The row typed last is still the one the engine uses.
      expect(SetpointStage.normalize(host.stages!).single.setpointBar, 1.6);
    });

    testWidgets('a typed setpoint is the one the plan gets', (tester) async {
      final host = await _pump(
        tester,
        initial: const [SetpointStage(depthMeters: 6, setpointBar: 1.5)],
      );
      final box = find.descendant(
        of: _field('Setpoint'),
        matching: find.byType(TextField),
      );
      // 1.24 rounds to what the plan already holds by then, 1.2 bar.
      for (final (typed, held) in [
        ('1.25', 1.3),
        ('1.2', 1.2),
        ('1.24', 1.2),
      ]) {
        await tester.enterText(box, typed);
        await tester.pump();
        expect(
          tester.widget<TextField>(box).controller!.text,
          '$held',
          reason: typed,
        );
        expect(host.stages!.single.setpointBar, held, reason: typed);
      }
    });

    testWidgets('a depth is entered in the diver\'s depth unit', (
      tester,
    ) async {
      final host = await _pump(
        tester,
        initial: const [SetpointStage(depthMeters: 6, setpointBar: 1.5)],
        units: _imperial,
      );
      expect(find.text('ft'), findsOneWidget);
      await tester.enterText(
        find.descendant(of: _field('Depth'), matching: find.byType(TextField)),
        '20',
      );
      await tester.pump();
      expect(host.stages!.single.depthMeters, closeTo(6.096, 1e-6));
    });

    for (final width in [360.0, 1200.0]) {
      testWidgets('lays out several rows at ${width.toInt()} wide', (
        tester,
      ) async {
        await _pump(
          tester,
          width: width,
          initial: const [
            SetpointStage(depthMeters: 40, setpointBar: 1.2),
            SetpointStage(depthMeters: 21, setpointBar: 1.4),
            SetpointStage(depthMeters: 9, setpointBar: 1.5),
            SetpointStage(depthMeters: 6, setpointBar: 1.6),
          ],
        );
        expect(tester.takeException(), isNull);
        expect(_field('Setpoint'), findsNWidgets(4));
      });
    }
  });

  group('CcrAscentStagesEditor.nextStage', () {
    test('starts at 6 m and 1.4 bar', () {
      expect(
        CcrAscentStagesEditor.nextStage(const []),
        const SetpointStage(depthMeters: 6, setpointBar: 1.4),
      );
    });

    test('goes 3 m shallower and 0.1 bar richer', () {
      expect(
        CcrAscentStagesEditor.nextStage(_stages),
        const SetpointStage(depthMeters: 3, setpointBar: 1.6),
      );
    });

    test('never lands on a depth a row already has', () {
      const stages = [
        SetpointStage(depthMeters: 21, setpointBar: 1.4),
        SetpointStage(depthMeters: 3, setpointBar: 1.5),
      ];
      final next = CcrAscentStagesEditor.nextStage(stages);
      expect(
        stages.map((s) => s.depthMeters),
        isNot(contains(next.depthMeters)),
      );
    });

    test('finds a free depth when every step is taken', () {
      final stages = [
        for (var d = 1; d <= 100; d += 3)
          SetpointStage(depthMeters: d.toDouble(), setpointBar: 1.3),
      ];
      final next = CcrAscentStagesEditor.nextStage(stages);
      expect(
        stages.map((s) => s.depthMeters),
        isNot(contains(next.depthMeters)),
      );
      expect(next.depthMeters, inInclusiveRange(1, 100));
    });

    test('repeats the shallowest row when no whole depth is free', () {
      final stages = [
        for (var d = 1; d <= 100; d++)
          SetpointStage(depthMeters: d.toDouble(), setpointBar: 1.3),
      ];
      expect(CcrAscentStagesEditor.nextStage(stages), stages.first);
    });
  });
}
