import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/features/dive_day/domain/dive_day_dives.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_details_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_edit_cards.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_environment_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/swell_input/swell_entry.dart';
import 'package:submersion/features/dive_log/presentation/widgets/visibility_input/visibility_entry.dart';

/// The after-dive debrief's questions (issue #6052), in the order asked.
/// The first four are answered with one tap; the note is optional.
enum DebriefQuestion { visibility, current, swell, rating, note }

/// The questions answered by a tap: every one but the note.
const _tapQuestions = [
  DebriefQuestion.visibility,
  DebriefQuestion.current,
  DebriefQuestion.swell,
  DebriefQuestion.rating,
];

/// Whether [dive] already holds an answer to [question], however it got
/// there: a tile here, the dive editor, an import.
bool debriefAnswered(Dive dive, DebriefQuestion question) => switch (question) {
  DebriefQuestion.visibility => !StoredVisibility.of(dive).isEmpty,
  DebriefQuestion.current => dive.currentStrength != null,
  DebriefQuestion.swell => !StoredSwell.of(dive).isEmpty,
  DebriefQuestion.rating => diveRatingField.read(dive) != null,
  DebriefQuestion.note => dive.notes.trim().isNotEmpty,
};

/// How many of the five questions [dive] has an answer to.
int debriefAnsweredCount(Dive dive) =>
    DebriefQuestion.values.where((q) => debriefAnswered(dive, q)).length;

/// Whether any tap question is answered. The note is left out: a plan that
/// became the draft keeps its notes, and that says nothing about the dive.
bool debriefHasTapAnswer(Dive dive) =>
    _tapQuestions.any((q) => debriefAnswered(dive, q));

/// The editor card [question]'s answer is filed under in History.
String debriefCardId(DebriefQuestion question) => switch (question) {
  DebriefQuestion.visibility => diveVisibilityField.cardId,
  DebriefQuestion.current => diveCurrentStrengthField.cardId,
  DebriefQuestion.swell => diveSwellField.cardId,
  DebriefQuestion.rating => diveRatingField.cardId,
  DebriefQuestion.note => diveNotesField.cardId,
};

/// The visibility tile to show selected for [dive] on [scale]: the band its
/// stored range is, or lies wholly within; the band a measured distance
/// falls in; the band a pre-v144 bucket is named for. Null for no
/// visibility, and for a range that crosses one of [scale]'s edges.
VisibilityBand? shownVisibilityBand(Dive dive, VisibilityScale scale) {
  final stored = StoredVisibility.of(dive);
  if (stored.meters case final meters?) return scale.bandFor(meters);
  if (stored.range case final range?) {
    return scale.bandMatching(range) ?? scale.bandForRange(range);
  }
  return switch (stored.legacy) {
    Visibility.poor => VisibilityBand.poor,
    Visibility.moderate => VisibilityBand.moderate,
    Visibility.good => VisibilityBand.good,
    Visibility.excellent => VisibilityBand.excellent,
    Visibility.unknown || null => null,
  };
}

/// [dive] with [band]'s metres on [scale] as its visibility, written as the
/// dive editor's chip writes them. Tapping the band already shown returns
/// [dive] itself, so a distance measured to the metre, or a range saved
/// under another scale, is never flattened to a band by a tap that agrees
/// with it.
Dive withVisibilityBand(Dive dive, VisibilityScale scale, VisibilityBand band) {
  if (shownVisibilityBand(dive, scale) == band) return dive;
  return diveVisibilityField.write(
    dive,
    StoredVisibility(range: scale.rangeFor(band)),
  );
}

/// The swell tile to show selected for [dive]: the band its stored range
/// is, or lies wholly within, or the band a height reads as in [unit].
SwellBand? shownSwellBand(Dive dive, DepthUnit unit) {
  final stored = StoredSwell.of(dive);
  if (stored.meters case final meters?) return swellBandForShown(meters, unit);
  if (stored.range case final range?) {
    return swellBandMatching(range) ?? swellBandForRange(range);
  }
  return null;
}

/// [dive] with [band]'s metres as its swell. Tapping the band already shown
/// (as read in [unit]) returns [dive] itself, keeping a measured height.
Dive withSwellBand(Dive dive, SwellBand band, DepthUnit unit) {
  if (shownSwellBand(dive, unit) == band) return dive;
  return diveSwellField.write(dive, StoredSwell(range: band.range));
}

/// [dive] with [strength] as its current, or [dive] itself when it already
/// is.
Dive withCurrent(Dive dive, CurrentStrength strength) =>
    dive.currentStrength == strength
    ? dive
    : diveCurrentStrengthField.write(dive, strength);

/// [dive] rated [stars] (1 to 5), or [dive] itself when it already is.
Dive withRating(Dive dive, int stars) => diveRatingField.read(dive) == stars
    ? dive
    : diveRatingField.write(dive, stars);

/// [dive] with [text] added to its notes as a new paragraph. The notes
/// already there are never edited: they are Markdown and may hold
/// annotation links, which adding at the end cannot break. Blank [text]
/// returns [dive] itself.
Dive withNoteAdded(Dive dive, String text) {
  final added = text.trim();
  if (added.isEmpty) return dive;
  final existing = dive.notes.trimRight();
  return diveNotesField.write(
    dive,
    existing.isEmpty ? added : '$existing\n\n$added',
  );
}

/// The dive whose debrief opens by itself, or null: the last of [dayDives]
/// to surface, when it is still a draft (made by the marks, not yet filled
/// by a download), has no tap answer and was not [offered] this session.
/// Earlier dives of the day are reached from the list, never opened.
///
/// Nothing is owed while a dive of [dayDives] is still in the water. The
/// caller asks only once no dive is open on the device, so a day that shows
/// one has not caught up with its Surfaced yet (the day is re-read on the
/// dives table's delayed tick, the open dive at once after a tap on the
/// recording strip). Its last surfaced dive is then the one before the dive
/// just made, and the answers would go to the wrong dive.
Dive? diveOwedDebrief(List<Dive> dayDives, {required Set<String> offered}) {
  if (dayDives.any((dive) => dive.isDraft && dive.exitTime == null)) {
    return null;
  }
  final last = lastSurfaced(dayDives);
  if (last == null || !last.isDraft) return null;
  if (offered.contains(last.id) || debriefHasTapAnswer(last)) return null;
  return last;
}
