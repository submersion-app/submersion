/// What the Dive day page shows (issue #6052). One at a time.
enum DiveDayStep {
  /// A dive is open on this device: the next thing to do is surface.
  inWater,

  /// The few questions about a dive just made.
  debrief,

  /// Recording, nobody in the water: the next thing to do is go in.
  betweenDives,

  /// Nothing recording: the day has not started, or it has ended.
  ready,
}

/// The step for the state the app already keeps. Nothing of the day is
/// stored, so the page cannot disagree with the lock screen, the Tracks page
/// or another device: whatever marked the dive, the open draft decides.
///
/// The open draft wins over everything, so a dive entered from the lock
/// screen while a debrief is showing takes the page to In the water.
DiveDayStep diveDayStep({
  required bool draftOpen,
  required bool debriefOpen,
  required bool recording,
}) {
  if (draftOpen) return DiveDayStep.inWater;
  if (debriefOpen) return DiveDayStep.debrief;
  if (recording) return DiveDayStep.betweenDives;
  return DiveDayStep.ready;
}
