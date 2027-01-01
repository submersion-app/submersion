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

    test('takes a typed and a stored depth in feet as one', () {
      // Settings store a depth to the millimeter; the editor's own
      // conversion from feet lands a hair off it, on either side.
      for (final feet in [10, 20, 33, 70]) {
        final typed = feet / 3.28084;
        final stored = (typed * 1000).round() / 1000;
        for (final (first, second) in [(stored, typed), (typed, stored)]) {
          expect(
            SetpointStage.normalize([
              SetpointStage(depthMeters: first, setpointBar: 1.4),
              SetpointStage(depthMeters: second, setpointBar: 1.6),
            ]),
            [SetpointStage(depthMeters: second, setpointBar: 1.6)],
            reason: '$feet ft',
          );
        }
      }
    });

    test('takes a depth no water has without failing', () {
      expect(
        SetpointStage.normalize(const [
          SetpointStage(depthMeters: 1e306, setpointBar: 1.4),
        ]),
        hasLength(1),
      );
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

    test('a stop in feet takes a stage stored on the millimeter grid', () {
      // Settings store a stage's depth to the millimeter, a plan holds its
      // stop's exactly: 33 ft is 10.058 m in the one, 10.0584 m in the other.
      for (var feet = 4; feet <= 328; feet++) {
        final exact = feet * 0.3048;
        final stored = (exact * 1000).round() / 1000;
        expect(
          SetpointStage.inForceAt([
            SetpointStage(depthMeters: stored, setpointBar: 1.5),
          ], exact),
          1.5,
          reason: '$feet ft',
        );
      }
      // The slack covers rounding only, not a depth a diver would tell apart.
      expect(SetpointStage.inForceAt(stages, 21.01), isNull);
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

    test('skips an entry no loop could run', () {
      // 1e999 decodes as infinity, which could not be saved again.
      final stages = SetpointStage.listFromJson(
        '[{"depthM": 1e999, "setpointBar": 1.4},'
        ' {"depthM": 6, "setpointBar": 1e999},'
        ' {"depthM": 0, "setpointBar": 1.4},'
        ' {"depthM": -3, "setpointBar": 1.4},'
        ' {"depthM": 9, "setpointBar": -1},'
        ' {"depthM": 6, "setpointBar": 1.5}]',
      );
      expect(stages, const [SetpointStage(depthMeters: 6, setpointBar: 1.5)]);
      expect(SetpointStage.listToJson(stages!), isNotEmpty);
    });

    test('reads an empty list as an empty list, not null', () {
      expect(SetpointStage.listFromJson('[]'), isEmpty);
    });
  });
}
