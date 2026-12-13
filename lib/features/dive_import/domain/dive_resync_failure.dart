/// Why a resync from the stored original file did not update the dive.
///
/// A closed set rather than a message: the services that detect these cases
/// have no locale, and the diver reads the result in one of eleven
/// languages, so the sentence is chosen in the presentation layer (see
/// `diveResyncFailureMessage`).
enum DiveResyncFailure {
  /// The dive was deleted between offering the action and running it.
  diveMissing,

  /// The dive's primary source names no stored file.
  noStoredFile,

  /// The stored file's format has no parser a resync can replay.
  unsupportedFormat,

  /// The pointer resolves to nothing on this device's disk.
  storedFileMissing,

  /// The file parsed, but none of its dives still matches this one.
  noMatchingDive,

  /// The file is shared by several divers, more than one of them logged a
  /// matching dive, and the dive does not record whose copy it is (it was
  /// imported before that was stored), so any pick could replay a buddy's
  /// samples (issue #1921).
  ambiguousDiver,

  /// The file holds this dive more than once (duplicate rows, or the same
  /// dive from two computers), the copies match it equally well, and neither
  /// the source UUID nor the computer serial the dive recorded tells them
  /// apart, so any pick could replay the wrong copy (issue #5517).
  ambiguousCopy,

  /// The dive's start or primary source changed while its file was read,
  /// again after one fresh look: nothing was written, and a resync once the
  /// dive settles (a sync landing, an edit on another screen) can succeed.
  diveChanged,

  /// Reading or parsing the stored file threw.
  unexpectedError,
}
