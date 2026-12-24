import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/plan_setpoint_changes.dart';

/// 0.7 bar at 10 m and above, 1.3 bar deeper.
double? _switchAt10(double depth) => depth > 10 ? 1.3 : 0.7;

SetpointPiece _piece(
  double startSeconds,
  double endSeconds,
  double startDepth,
  double endDepth, [
  double? Function(double depth) setpointAt = _switchAt10,
]) => (
  startSeconds: startSeconds,
  endSeconds: endSeconds,
  startDepth: startDepth,
  endDepth: endDepth,
  setpointAt: setpointAt,
);

PlanScheduleRow _row(
  int runtimeSeconds,
  int durationSeconds, {
  PlanScheduleRowKind kind = PlanScheduleRowKind.stop,
}) => PlanScheduleRow(
  kind: kind,
  depthMeters: 6,
  durationSeconds: durationSeconds,
  runtimeSeconds: runtimeSeconds,
  gasFO2: 0.21,
  gasFHe: 0,
  ppO2: 1,
  endMeters: 6,
);

void main() {
  group('setpointChangesAlong', () {
    test('the setpoint the dive starts on is not a change', () {
      expect(setpointChangesAlong([_piece(0, 60, 0, 6)], cutDepths: [10]), []);
    });

    test('crossing the switch depth changes it where the line crosses', () {
      final changes = setpointChangesAlong(
        [
          _piece(0, 100, 0, 40),
          _piece(100, 1300, 40, 40),
          _piece(1300, 1400, 40, 0),
        ],
        cutDepths: [10],
      );
      expect(changes, [
        (seconds: 25.0, depthMeters: 10.0, setpointBar: 1.3),
        (seconds: 1375.0, depthMeters: 10.0, setpointBar: 0.7),
      ]);
    });

    test('a leg on its own setpoint changes it where the leg starts', () {
      final changes = setpointChangesAlong([
        _piece(0, 100, 20, 20),
        _piece(100, 200, 20, 20, (_) => 1.0),
        _piece(200, 300, 20, 20),
      ]);
      expect(changes, [
        (seconds: 100.0, depthMeters: 20.0, setpointBar: 1.0),
        (seconds: 200.0, depthMeters: 20.0, setpointBar: 1.3),
      ]);
    });

    test('a stretch off the loop shows none and keeps the one before', () {
      final changes = setpointChangesAlong(
        [
          _piece(0, 100, 20, 20),
          _piece(100, 200, 20, 6, (_) => null),
          _piece(200, 300, 6, 6),
        ],
        cutDepths: [10],
      );
      expect(changes, [(seconds: 200.0, depthMeters: 6.0, setpointBar: 0.7)]);
    });

    test('several cuts on one leg follow the direction of travel', () {
      double? staged(double depth) => depth > 21
          ? 1.2
          : depth > 6
          ? 1.4
          : 1.5;
      final changes = setpointChangesAlong(
        [_piece(0, 300, 30, 0, staged)],
        cutDepths: [6, 21],
      );
      expect(changes, [
        (seconds: 90.0, depthMeters: 21.0, setpointBar: 1.4),
        (seconds: 240.0, depthMeters: 6.0, setpointBar: 1.5),
      ]);
    });

    test('no loop, no changes', () {
      expect(
        setpointChangesAlong(
          [_piece(0, 100, 0, 40, (_) => null)],
          cutDepths: [10],
        ),
        [],
      );
    });
  });

  group('setpointChangesByRow', () {
    test('a change goes to the line whose run time it falls in', () {
      final rows = [_row(100, 100), _row(200, 100), _row(300, 100)];
      expect(
        setpointChangesByRow(rows, [
          (seconds: 50, depthMeters: 10, setpointBar: 1.3),
          (seconds: 200, depthMeters: 10, setpointBar: 0.7),
        ]),
        {0: 1.3, 2: 0.7},
      );
    });

    test('an ascent line keeps its change, the last line included', () {
      // The table says so on the line itself when its ppO2, read at the
      // deeper end, still shows the setpoint before (#6021 review).
      final rows = [
        _row(100, 100, kind: PlanScheduleRowKind.ascent),
        _row(200, 100),
        _row(300, 100, kind: PlanScheduleRowKind.ascent),
      ];
      expect(
        setpointChangesByRow(rows, [
          (seconds: 50, depthMeters: 12, setpointBar: 0.7),
          (seconds: 250, depthMeters: 10, setpointBar: 0.5),
        ]),
        {0: 0.7, 2: 0.5},
      );
    });

    test('of two changes on one line the later wins', () {
      final rows = [_row(100, 100)];
      expect(
        setpointChangesByRow(rows, [
          (seconds: 20, depthMeters: 21, setpointBar: 1.4),
          (seconds: 80, depthMeters: 6, setpointBar: 1.5),
        ]),
        {0: 1.5},
      );
    });
  });
}
