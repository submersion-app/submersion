import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/species_id/domain/entities/diver_check.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';

/// The most divers kept from one photo's check: the pack's `maxBoxes`
/// (slice 2 found at most 10 real divers in one image).
const int maxDiverMarks = 12;

/// Whether a photo needs checking for divers (issue #5887): it has no
/// check made with the installed diver model, whose id is
/// [peopleDetectorId]. With no diver model installed ([peopleDetectorId]
/// null) nothing is checked.
bool needsDiverCheck({
  required DiverCheck? check,
  required String? peopleDetectorId,
}) {
  if (peopleDetectorId == null) return false;
  return check?.peopleDetectorId != peopleDetectorId;
}

/// The overlap at which a dismissal matches a mark, and a mark hides an
/// unnamed fish dot (issue #5887). Two devices' boxes for one diver overlap
/// by 0.95 or more (slice 2), so this is loose enough for that and tight
/// enough to keep a diver beside a dismissed one asked about.
const double diverMatchOverlap = 0.5;

/// Room for a box computed to exactly [diverMatchOverlap] landing a hair
/// under it in floating point.
const double _slack = 1e-9;

/// The marks still to be asked about: those no people tag covers and no
/// dismissal matches. A tag covers one mark at most ([_namedMarks]), and a
/// dismissal matches one at most ([_dismissedMarks]).
List<DetectedBox> visibleDiverMarks(
  List<DetectedBox> marks, {
  required List<FaceBox> tags,
  required List<IdentificationBox> dismissals,
}) {
  final named = _namedMarks(marks, tags);
  final dismissed = _dismissedMarks(marks, dismissals);
  return [
    for (final (i, mark) in marks.indexed)
      if (!named.contains(i) && !dismissed.contains(i)) mark,
  ];
}

/// The marks an unnamed fish dot gives way to: every mark but one only
/// dismissed. A named mark is a person the diver confirmed, so a fish dot
/// on them stays hidden after the person dot goes; a dismissed mark may be
/// no diver at all (about one mark in ten), so the fish dot comes back.
List<DetectedBox> fishHidingDiverMarks(
  List<DetectedBox> marks, {
  required List<FaceBox> tags,
  required List<IdentificationBox> dismissals,
}) {
  final named = _namedMarks(marks, tags);
  final dismissed = _dismissedMarks(marks, dismissals);
  return [
    for (final (i, mark) in marks.indexed)
      if (named.contains(i) || !dismissed.contains(i)) mark,
  ];
}

/// The indexes of the marks [tags] name. A tag names the one mark it
/// covers (a box sharing more than half of the smaller of the two, so a
/// face tag inside a diver's box counts) that it overlaps most by IoU: a
/// tag on a near diver's whole box leaves a far diver inside it to be
/// asked about, and a face inside both goes to the box that fits it.
Set<int> _namedMarks(List<DetectedBox> marks, List<FaceBox> tags) =>
    diverMarkNames(marks, tags).values.toSet();

/// Which found diver each of [tags] names, by index: tag index to mark
/// index (issue #5887). A tag names the one mark it covers that it overlaps
/// most by IoU, as [visibleDiverMarks] reads it; a tag on nobody found is
/// left out.
Map<int, int> diverMarkNames(List<DetectedBox> marks, List<FaceBox> tags) {
  final named = <int, int>{};
  for (final (t, tag) in tags.indexed) {
    final box = _boxOf(tag);
    int? best;
    var bestOverlap = -1.0;
    for (final (i, mark) in marks.indexed) {
      if (!_covers(box, mark.box)) continue;
      final overlap = box.iou(mark.box);
      if (overlap > bestOverlap) {
        best = i;
        bestOverlap = overlap;
      }
    }
    if (best != null) named[t] = best;
  }
  return named;
}

/// The indexes of the marks [dismissals] hide: each dismissal hides the
/// one mark it overlaps most, at an IoU of [diverMatchOverlap] or more, as
/// a tag names one. A diver beside the dismissed one, close enough to pass
/// the threshold too, is still asked about.
Set<int> _dismissedMarks(
  List<DetectedBox> marks,
  List<IdentificationBox> dismissals,
) {
  final hidden = <int>{};
  for (final d in dismissals) {
    int? best;
    var bestOverlap = -1.0;
    for (final (i, mark) in marks.indexed) {
      final overlap = d.iou(mark.box);
      if (overlap < diverMatchOverlap - _slack) continue;
      if (overlap > bestOverlap) {
        best = i;
        bestOverlap = overlap;
      }
    }
    if (best != null) hidden.add(best);
  }
  return hidden;
}

/// Whether an unnamed fish's dot at [fish] gives way to a diver mark:
/// the animal detectors sometimes box a diver, and two dots on one diver
/// would fight for the tap. Display only; the fish's rows stay.
bool fishDotHiddenBy(IdentificationBox fish, List<DetectedBox> marks) =>
    marks.any((m) => m.box.iou(fish) >= diverMatchOverlap - _slack);

/// Which tag is each found diver's name pill, by index: mark index to tag
/// index (issue #5887). Stricter than naming a mark ([diverMarkNames]): a
/// tag must overlap the diver's box at an IoU of [diverMatchOverlap] or
/// more, and of several such tags on one diver only the best matching one
/// counts. A tag made from the diver's dot always qualifies; a face box
/// inside a diver, which may be someone the detector missed behind them,
/// does not, and keeps its own box.
Map<int, int> diverPillTags(List<DetectedBox> marks, List<FaceBox> tags) {
  final best = <int, ({int tag, double overlap})>{};
  for (final (t, tag) in tags.indexed) {
    final box = _boxOf(tag);
    int? mark;
    var overlap = -1.0;
    for (final (m, found) in marks.indexed) {
      final o = box.iou(found.box);
      if (o > overlap) {
        mark = m;
        overlap = o;
      }
    }
    if (mark == null || overlap < diverMatchOverlap - _slack) continue;
    final held = best[mark];
    if (held == null || overlap > held.overlap) {
      best[mark] = (tag: t, overlap: overlap);
    }
  }
  return {for (final e in best.entries) e.key: e.value.tag};
}

bool _covers(IdentificationBox tag, IdentificationBox mark) {
  final smaller = tag.area < mark.area ? tag.area : mark.area;
  return smaller > 0 && tag.intersection(mark) > smaller * 0.5;
}

IdentificationBox _boxOf(FaceBox b) =>
    IdentificationBox(x: b.x, y: b.y, width: b.width, height: b.height);
