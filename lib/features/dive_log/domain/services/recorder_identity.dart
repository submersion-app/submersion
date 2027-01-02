import 'package:submersion/core/database/computer_serial_identity.dart';

/// What a recording says about the computer that made it. Any part can be
/// missing: a file import often names the model alone.
class RecorderIdentity {
  const RecorderIdentity({this.computerId, this.model, this.serial});

  /// The registered computer, when the recording is linked to one.
  final String? computerId;
  final String? model;
  final String? serial;

  static bool _blank(String? value) => value == null || value.trim().isEmpty;

  bool get isBlank => _blank(computerId) && _blank(model) && _blank(serial);
}

enum RecorderRelation { same, different, unknown }

/// Whether any of [a] and any of [b] are one physical computer.
///
/// `same` also when only the model speaks for it and it agrees: two units of
/// one model are common, but merging a dive with its own re-import as if a
/// second computer had recorded it is the worse mistake, and the diver can
/// still merge the two by hand (issue #6392).
RecorderRelation relateRecorders(
  Iterable<RecorderIdentity> a,
  Iterable<RecorderIdentity> b,
) {
  var unknown = a.isEmpty || b.isEmpty;
  for (final x in a) {
    for (final y in b) {
      switch (_relate(x, y)) {
        case RecorderRelation.same:
          return RecorderRelation.same;
        case RecorderRelation.unknown:
          unknown = true;
        case RecorderRelation.different:
      }
    }
  }
  return unknown ? RecorderRelation.unknown : RecorderRelation.different;
}

RecorderRelation _relate(RecorderIdentity a, RecorderIdentity b) {
  bool blank(String? value) => value == null || value.trim().isEmpty;
  final bothIds = !blank(a.computerId) && !blank(b.computerId);
  if (bothIds && a.computerId == b.computerId) return RecorderRelation.same;
  if (!blank(a.serial) && !blank(b.serial)) {
    return computerSerialsMatch(
          a.serial,
          b.serial,
          shearwater: shearwaterPair(modelA: a.model, modelB: b.model),
        )
        ? RecorderRelation.same
        : RecorderRelation.different;
  }
  // Before the ids: a file import and a download register one computer twice
  // when the file names no serial.
  if (sameComputerModel(a.model, b.model)) return RecorderRelation.same;
  if (bothIds) return RecorderRelation.different;
  return blank(a.model) || blank(b.model)
      ? RecorderRelation.unknown
      : RecorderRelation.different;
}
