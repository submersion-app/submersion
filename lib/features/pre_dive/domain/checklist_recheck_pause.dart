/// How long a strict-order checklist run may sit before the diver is asked
/// whether the last ticked step was really done (issue #6075). Stored as
/// [minutes] in `diver_settings.checklist_recheck_minutes`.
enum ChecklistRecheckPause {
  off(0),
  min5(5),
  min10(10),
  min15(15),
  min30(30);

  const ChecklistRecheckPause(this.minutes);

  /// Minutes a pause must exceed; 0 for [off].
  final int minutes;

  static const defaultValue = ChecklistRecheckPause.min10;

  /// The choice stored as [minutes]. Anything else, from an older or newer
  /// peer or a hand-edited database, reads as [defaultValue].
  static ChecklistRecheckPause fromMinutes(int? minutes) {
    for (final pause in values) {
      if (pause.minutes == minutes) return pause;
    }
    return defaultValue;
  }

  /// The pause itself, or null when the re-check is off.
  Duration? get duration => this == off ? null : Duration(minutes: minutes);
}
