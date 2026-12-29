import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_exit_times.dart';

/// When the schedule reaches a depth on its way up (issue #5534): the
/// exit's final climb is timed by it, and the travel between stops folds
/// into the stop it leads to.
PlanScheduleRow _row(
  PlanScheduleRowKind kind,
  double depth,
  int duration,
  int runtime, {
  List<PlanFoldedTravel> folded = const [],
}) => PlanScheduleRow(
  kind: kind,
  depthMeters: depth,
  durationSeconds: duration,
  runtimeSeconds: runtime,
  gasFO2: 0.21,
  gasFHe: 0,
  foldedTravel: folded,
);

PlanFoldedTravel _travel(double from, double to, int seconds) =>
    PlanFoldedTravel(
      fromDepthMeters: from,
      toDepthMeters: to,
      seconds: seconds,
      tankId: 'back',
    );

void main() {
  // At 30 m until 1000 s, then 240 s of folded travel (30 to 21 m in 90 s,
  // 21 to 6 m in 150 s) before a 60 s stop at 6 m that ends at 1300 s.
  final schedule = [
    _row(PlanScheduleRowKind.level, 30, 1000, 1000),
    _row(
      PlanScheduleRowKind.stop,
      6,
      60,
      1300,
      folded: [_travel(30, 21, 90), _travel(21, 6, 150)],
    ),
  ];

  test('a depth crossed in folded travel is reached partway up it', () {
    // 15 m is 6 of the 15 m from 21 to 6 m: 60 s into the second stretch.
    expect(scheduleArrival(schedule, after: 1000, depth: 15), 1150);
  });

  test('the end of a folded stretch is reached when it ends', () {
    expect(scheduleArrival(schedule, after: 1000, depth: 21), 1090);
  });

  test('the stop depth is reached when the travel arrives', () {
    expect(scheduleArrival(schedule, after: 1000, depth: 6), 1240);
  });

  test('never before the segments end', () {
    expect(scheduleArrival(schedule, after: 1200, depth: 15), 1200);
  });
}
