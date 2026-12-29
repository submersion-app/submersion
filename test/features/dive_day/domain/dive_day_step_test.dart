import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_day/domain/dive_day_step.dart';

/// The step the Dive day page shows (#6052), from state the app already
/// keeps.
void main() {
  DiveDayStep step({
    bool draftOpen = false,
    bool debriefOpen = false,
    bool recording = false,
  }) => diveDayStep(
    draftOpen: draftOpen,
    debriefOpen: debriefOpen,
    recording: recording,
  );

  test('nothing going on is Ready', () {
    expect(step(), DiveDayStep.ready);
  });

  test('a running recording is Between dives', () {
    expect(step(recording: true), DiveDayStep.betweenDives);
  });

  test('an open debrief shows whether or not a recording runs', () {
    expect(step(debriefOpen: true), DiveDayStep.debrief);
    expect(step(debriefOpen: true, recording: true), DiveDayStep.debrief);
  });

  test('an open draft is In the water, whatever else is true', () {
    for (final debriefOpen in [false, true]) {
      for (final recording in [false, true]) {
        expect(
          step(draftOpen: true, debriefOpen: debriefOpen, recording: recording),
          DiveDayStep.inWater,
          reason: 'debriefOpen=$debriefOpen recording=$recording',
        );
      }
    }
  });
}
