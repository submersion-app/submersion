import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/setpoint_stage.dart';

void main() {
  group('SetpointStage.normalize', () {
    test('sorts deepest first, whatever order they were entered in', () {
      final stages = SetpointStage.normalize(const [
        SetpointStage(depthMeters: 6, setpointBar: 1.5),
        SetpointStage(depthMeters: 21, setpointBar: 1.4),
      ]);
      expect(stages, const [
        SetpointStage(depthMeters: 21, setpointBar: 1.4),
        SetpointStage(depthMeters: 6, setpointBar: 1.5),
      ]);
    });

    test('keeps the later of two stages at the same depth', () {
      final stages = SetpointStage.normalize(const [
        SetpointStage(depthMeters: 6, setpointBar: 1.4),
        SetpointStage(depthMeters: 6, setpointBar: 1.6),
      ]);
      expect(stages, const [SetpointStage(depthMeters: 6, setpointBar: 1.6)]);
    });

    test('drops a stage that could never apply', () {
      final stages = SetpointStage.normalize(const [
        SetpointStage(depthMeters: 0, setpointBar: 1.4),
        SetpointStage(depthMeters: 9, setpointBar: 0),
        SetpointStage(depthMeters: double.nan, setpointBar: 1.4),
        SetpointStage(depthMeters: 9, setpointBar: double.infinity),
        SetpointStage(depthMeters: 12, setpointBar: 1.4),
      ]);
      expect(stages, const [SetpointStage(depthMeters: 12, setpointBar: 1.4)]);
    });
  });

  group('SetpointStage.inForceAt', () {
    const stages = [
      SetpointStage(depthMeters: 21, setpointBar: 1.4),
      SetpointStage(depthMeters: 6, setpointBar: 1.5),
    ];

    test('is null deeper than the first stage', () {
      expect(SetpointStage.inForceAt(stages, 30), isNull);
      expect(SetpointStage.inForceAt(stages, 21.5), isNull);
    });

    test('takes the stage from its own depth up to the next one', () {
      expect(SetpointStage.inForceAt(stages, 21), 1.4);
      expect(SetpointStage.inForceAt(stages, 9), 1.4);
      expect(SetpointStage.inForceAt(stages, 6), 1.5);
      expect(SetpointStage.inForceAt(stages, 0), 1.5);
    });

    test('is null with no stages', () {
      expect(SetpointStage.inForceAt(const [], 3), isNull);
    });
  });

  group('JSON', () {
    test('round-trips a list', () {
      const stages = [
        SetpointStage(depthMeters: 21, setpointBar: 1.4),
        SetpointStage(depthMeters: 6, setpointBar: 1.5),
      ];
      expect(
        SetpointStage.listFromJson(SetpointStage.listToJson(stages)),
        stages,
      );
    });

    test('reads null and malformed text as no list', () {
      expect(SetpointStage.listFromJson(null), isNull);
      expect(SetpointStage.listFromJson('not json'), isNull);
      expect(SetpointStage.listFromJson('{"a": 1}'), isNull);
    });

    test('skips malformed entries', () {
      expect(
        SetpointStage.listFromJson(
          '[{"depthM": 6, "setpointBar": 1.5}, {"depthM": "x"}, 3]',
        ),
        const [SetpointStage(depthMeters: 6, setpointBar: 1.5)],
      );
    });

    test('reads an empty list as an empty list, not null', () {
      expect(SetpointStage.listFromJson('[]'), isEmpty);
    });
  });
}
