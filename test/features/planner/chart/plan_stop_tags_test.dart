import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/planner/presentation/chart/plan_stop_tags.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';

/// Stops at (depth, the minutes the runtime table prints for them).
PlanCanvasSeries _series(
  List<(double depth, int minutes)> stops, {
  Set<int> switchOnly = const {},
}) {
  var t = 1800.0;
  var i = 0;
  return PlanCanvasSeries(
    profile: const [],
    ceiling: const [],
    gasSwitches: const [],
    stopLabels: [
      for (final (depth, minutes) in stops)
        CanvasMarker(
          t += 120,
          depth,
          '',
          durationSeconds: minutes * 60,
          isGasSwitchOnly: switchOnly.contains(i++),
          minutes: minutes,
        ),
    ],
    maxTimeSeconds: 3000,
    maxDepth: 45,
  );
}

String _metres(double m) => '${m.round()}m';

void main() {
  final base = _series([(9, 2), (6, 1), (3, 3)]);

  test('without a preview the base stops are tagged as they are', () {
    final tags = planStopTags(series: base, formatDepth: _metres);

    expect(tags.map((t) => t.label), ['9m 2′', '6m 1′', '3m 3′']);
    expect(tags.every((t) => t.change == null && !t.isNew), isTrue);
    expect(tags.first.marker, same(base.stopLabels.first));
  });

  test('a preview tags its own stops with the change against the base', () {
    final preview = _series([(12, 2), (9, 2), (6, 4), (3, 5)]);

    final tags = planStopTags(
      series: base,
      preview: preview,
      formatDepth: _metres,
    );

    expect(tags.map((t) => t.label), ['12m 2′', '9m 2′', '6m 4′', '3m 5′']);
    expect(tags.map((t) => t.change), [null, null, '+3', '+2']);
    expect(tags.map((t) => t.isNew), [true, false, false, false]);
    expect(tags.first.marker, same(preview.stopLabels.first));
  });

  test('a stop the preview no longer has gets no tag', () {
    final preview = _series([(6, 1), (3, 3)]);

    final tags = planStopTags(
      series: base,
      preview: preview,
      formatDepth: _metres,
    );

    expect(tags.map((t) => t.label), ['6m 1′', '3m 3′']);
  });

  test('the change is taken from the whole minutes the tags show', () {
    // The printed minutes, not the stop's own seconds: 1′ and 4′ read +3.
    final before = _series([(6, 1)]);
    final after = _series([(6, 4)]);

    final tags = planStopTags(
      series: before,
      preview: after,
      formatDepth: _metres,
    );

    expect(tags.single.label, '6m 4′');
    expect(tags.single.change, '+3');
  });

  test('a shorter stop shows a negative change', () {
    final tags = planStopTags(
      series: _series([(3, 5)]),
      preview: _series([(3, 3)]),
      formatDepth: _metres,
    );

    expect(tags.single.change, '−2');
  });

  test('stops sharing a depth are compared in order', () {
    // A gas-switch-only stop and the stop after it can share a depth.
    final tags = planStopTags(
      series: _series([(21, 1), (21, 2)]),
      preview: _series([(21, 1), (21, 5), (21, 1)]),
      formatDepth: _metres,
    );

    expect(tags.map((t) => t.change), [null, '+3', null]);
    expect(tags.map((t) => t.isNew), [false, false, true]);
  });

  test('a switch stop is compared with the switch stop, not the deco stop', () {
    // The base holds 21 m for a 1' switch, then 2' of deco; with that gas
    // lost the preview holds 21 m once, 3' of deco. Matched in order it would
    // read +2 against the switch stop; against the deco stop it is +1.
    final tags = planStopTags(
      series: _series([(21, 1), (21, 2)], switchOnly: {0}),
      preview: _series([(21, 3)]),
      formatDepth: _metres,
    );

    expect(tags.single.change, '+1');
    expect(tags.single.isNew, isFalse);
  });

  test('a switch stop only the preview holds is new', () {
    final tags = planStopTags(
      series: _series([(21, 2)]),
      preview: _series([(21, 1), (21, 2)], switchOnly: {0}),
      formatDepth: _metres,
    );

    expect(tags.map((t) => t.isNew), [true, false]);
    expect(tags.map((t) => t.change), [null, null]);
  });

  test("a tag prints its stop's table minutes", () {
    final tags = planStopTags(
      series: _series([(21, 1), (6, 12)]),
      formatDepth: _metres,
    );

    expect(tags.map((t) => t.label), ['21m 1′', '6m 12′']);
  });

  test('depths are formatted with the given unit', () {
    final tags = planStopTags(
      series: base,
      formatDepth: (m) => '${(m * 3.28084).round()}ft',
    );

    expect(tags.first.label, '30ft 2′');
  });

  test('a stop held for any time cannot leave out its table minutes', () {
    // Not const: a const marker breaking the rule would not compile.
    final heldSeconds = [120].first;
    expect(
      () => CanvasMarker(1800, 6, '', durationSeconds: heldSeconds),
      throwsA(isA<AssertionError>()),
    );
    expect(const CanvasMarker(1800, 21, 'EAN50').minutes, 0);
  });
}
