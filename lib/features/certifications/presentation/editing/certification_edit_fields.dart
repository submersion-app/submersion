import 'package:flutter/foundation.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/vdst_cmas_equivalents.dart';
import 'package:submersion/features/buddies/presentation/editing/instructor_card_editor.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/editing/certification_card_ids.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';

/// The certification page's values a sitting edits, and the rules its form
/// keeps (issue #4527, phase 3).

final String _details = CertificationCardId.details.name;
final String _dates = CertificationCardId.dates.name;
final String _instructor = CertificationCardId.instructor.name;
final String _passport = CertificationCardId.passport.name;
final String _cardPhotos = CertificationCardId.cardPhotos.name;
final String _notes = CertificationCardId.notes.name;

const Object _keep = Object();

T? _or<T>(Object? value, T? kept) =>
    identical(value, _keep) ? kept : value as T?;

/// [c] with the given values, every other one kept. [Certification.copyWith]
/// cannot clear a value, so the fields build the certification whole, as
/// the old edit form's save did.
Certification _with(
  Certification c, {
  String? name,
  String? agency,
  Object? level = _keep,
  List<CertificationCredential>? additionalCredentials,
  Object? cardNumber = _keep,
  Map<String, String>? credentialCardNumbers,
  Object? issueDate = _keep,
  Object? expiryDate = _keep,
  Object? instructorName = _keep,
  Object? instructorNumber = _keep,
  Object? instructorId = _keep,
  Object? photoFront = _keep,
  Object? photoBack = _keep,
  String? notes,
  bool? showInPassport,
}) => Certification(
  id: c.id,
  diverId: c.diverId,
  buddyId: c.buddyId,
  name: name ?? c.name,
  agency: agency ?? c.agency,
  level: _or<String>(level, c.level),
  additionalCredentials: additionalCredentials ?? c.additionalCredentials,
  cardNumber: _or<String>(cardNumber, c.cardNumber),
  credentialCardNumbers: credentialCardNumbers ?? c.credentialCardNumbers,
  issueDate: _or<DateTime>(issueDate, c.issueDate),
  expiryDate: _or<DateTime>(expiryDate, c.expiryDate),
  instructorName: _or<String>(instructorName, c.instructorName),
  instructorNumber: _or<String>(instructorNumber, c.instructorNumber),
  instructorId: _or<String>(instructorId, c.instructorId),
  courseId: c.courseId,
  cardId: c.cardId,
  photoFront: _or<Uint8List>(photoFront, c.photoFront),
  photoBack: _or<Uint8List>(photoBack, c.photoBack),
  cardImagesLoaded: c.cardImagesLoaded,
  notes: notes ?? c.notes,
  isArchived: c.isArchived,
  showInPassport: showInPassport ?? c.showInPassport,
  createdAt: c.createdAt,
  updatedAt: c.updatedAt,
);

/// A blank optional value is stored as none, as the form stores it.
String? _orNone(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

bool _sameText(String? a, String? b) => _orNone(a) == _orNone(b);

/// Every (agency, level) the card grants, the first being the row's own
/// agency and level, as the form's rows show them. Never empty.
final certificationCredentialsField =
    EditField<Certification, List<CertificationCredential>>(
      id: 'credentials',
      cardId: _details,
      read: (c) => c.credentials,
      write: (c, rows) => _with(
        c,
        agency: rows.first.agency,
        level: rows.first.level,
        additionalCredentials: List.unmodifiable(rows.skip(1)),
      ),
      equals: listEquals,
    );

/// The title: blank derives one from the level, as the form stores it.
final certificationTitleField = EditField<Certification, String>(
  id: 'name',
  cardId: _details,
  read: (c) => c.name,
  write: (c, v) => _with(c, name: v.trim()),
  equals: (a, b) => a.trim() == b.trim(),
);

final certificationCardNumberField = EditField<Certification, String?>(
  id: 'cardNumber',
  cardId: _details,
  read: (c) => c.cardNumber,
  write: (c, v) => _with(c, cardNumber: _orNone(v)),
  equals: _sameText,
);

/// [numbers] without blank numbers, each trimmed: a blank number is none.
Map<String, String> _withoutBlankNumbers(Map<String, String> numbers) => {
  for (final e in numbers.entries)
    if (e.value.trim().isNotEmpty) e.key: e.value.trim(),
};

/// The card numbers of the extra credentials, keyed by agency id (issue
/// #5734). One value for the whole map, so a number-only edit is a change
/// of the Details card. Blank numbers are none. A number left behind by a
/// credential the card no longer lists is dropped when the card is saved.
final certificationCredentialCardNumbersField =
    EditField<Certification, Map<String, String>>(
      id: 'credentialCardNumbers',
      cardId: _details,
      read: (c) => c.credentialCardNumbers,
      write: (c, v) => _with(
        c,
        credentialCardNumbers: Map.unmodifiable(_withoutBlankNumbers(v)),
      ),
      equals: (a, b) =>
          mapEquals(_withoutBlankNumbers(a), _withoutBlankNumbers(b)),
    );

/// [numbers] with the number of [agency] set to [number]; a blank number
/// removes it.
Map<String, String> setCredentialCardNumber(
  Map<String, String> numbers,
  String agency,
  String? number,
) {
  final trimmed = number?.trim() ?? '';
  return {
    for (final e in numbers.entries)
      if (e.key != agency) e.key: e.value,
    if (trimmed.isNotEmpty) agency: trimmed,
  };
}

/// [numbers] with only the agencies an extra row of [rows] lists, the
/// primary agency left out (its number is [Certification.cardNumber]). A
/// number left behind by a removed row, or kept by an older build for an
/// agency the card no longer lists, is not one the editor can show or move,
/// so it must not take the place of a listed row's number.
Map<String, String> listedCredentialCardNumbers(
  Map<String, String> numbers,
  List<CertificationCredential> rows,
) {
  if (rows.isEmpty) return const {};
  final primary = rows.first.agency;
  final listed = {
    for (final row in rows.skip(1))
      if (row.agency != primary) row.agency,
  };
  return {
    for (final e in numbers.entries)
      if (listed.contains(e.key)) e.key: e.value,
  };
}

/// Whether row [index] of [rows] has its own card number field: an extra
/// credential whose agency is not the primary one and not on an earlier
/// extra row. Numbers are kept by agency, so rows that share one agency
/// share its number, which the first of them shows.
bool credentialRowHasOwnCardNumber(
  List<CertificationCredential> rows,
  int index,
) {
  if (index == 0) return false;
  final agency = rows[index].agency;
  if (agency == rows.first.agency) return false;
  for (var i = 1; i < index; i++) {
    if (rows[i].agency == agency) return false;
  }
  return true;
}

/// The extra numbers after row [index]'s agency moves to [agency]: its
/// number moves to the new agency, unless another extra row still holds
/// the old agency (which keeps it) or the new agency has a number already.
/// The primary row's number is [Certification.cardNumber], which stays.
Map<String, String> moveCredentialCardNumber(
  Map<String, String> numbers,
  List<CertificationCredential> rows,
  int index,
  String agency,
) {
  final old = rows[index].agency;
  if (index == 0 || old == agency) return numbers;
  final shared = [
    for (var i = 1; i < rows.length; i++)
      if (i != index && rows[i].agency == old) i,
  ].isNotEmpty;
  final number = numbers[old];
  if (shared || number == null) return numbers;
  return {
    for (final e in numbers.entries)
      if (e.key != old) e.key: e.value,
    if (!numbers.containsKey(agency) && agency != rows.first.agency)
      agency: number,
  };
}

/// The primary card number and the extra numbers after the primary row of
/// [rows] is removed and the next row becomes primary: the next row's
/// number becomes the primary one, and the removed row's number goes with
/// it. A next row of the same agency keeps [cardNumber], the number they
/// shared. A later row of the removed row's agency keeps [cardNumber] as
/// its own extra number, so the number is not lost.
({String? cardNumber, Map<String, String> numbers}) promoteCredentialCardNumber(
  List<CertificationCredential> rows,
  String? cardNumber,
  Map<String, String> numbers,
) {
  if (rows.length < 2) return (cardNumber: cardNumber, numbers: numbers);
  final removed = rows.first.agency;
  final next = rows[1].agency;
  if (next == removed) {
    return (cardNumber: cardNumber, numbers: numbers);
  }
  final kept = cardNumber?.trim() ?? '';
  final removedStillListed = rows.skip(2).any((r) => r.agency == removed);
  return (
    cardNumber: numbers[next],
    numbers: {
      for (final e in numbers.entries)
        if (e.key != next && e.key != removed) e.key: e.value,
      if (removedStillListed && kept.isNotEmpty) removed: kept,
    },
  );
}

/// The primary card number and the extra numbers after the primary row's
/// agency moves to [agency]. Numbers are kept by agency:
/// - When [agency] has an extra number, that number becomes the card's own
///   number, as it is the number of the new primary agency.
/// - When an extra row still lists the old agency, [cardNumber] moves to
///   that agency's extra number, so that row keeps it.
/// - When neither is true, the change corrects the agency and [cardNumber]
///   stays.
/// When [agency] has a number and no row lists the old agency, the card no
/// longer lists the agency of [cardNumber], so it is dropped, as a save
/// drops the number of any agency the card no longer lists.
({String? cardNumber, Map<String, String> numbers}) movePrimaryCardNumber(
  List<CertificationCredential> rows,
  String? cardNumber,
  Map<String, String> numbers,
  String agency,
) {
  final old = rows.first.agency;
  if (old == agency) return (cardNumber: cardNumber, numbers: numbers);
  final newNumber = numbers[agency]?.trim() ?? '';
  final oldStillListed = rows.skip(1).any((r) => r.agency == old);
  if (newNumber.isEmpty && !oldStillListed) {
    return (cardNumber: cardNumber, numbers: numbers);
  }
  final kept = cardNumber?.trim() ?? '';
  return (
    cardNumber: newNumber.isEmpty ? null : newNumber,
    numbers: {
      for (final e in numbers.entries)
        if (e.key != agency && e.key != old) e.key: e.value,
      if (oldStillListed && kept.isNotEmpty) old: kept,
    },
  );
}

final certificationIssueDateField = EditField<Certification, DateTime?>(
  id: 'issueDate',
  cardId: _dates,
  read: (c) => c.issueDate,
  write: (c, v) => _with(c, issueDate: v),
);

final certificationExpiryDateField = EditField<Certification, DateTime?>(
  id: 'expiryDate',
  cardId: _dates,
  read: (c) => c.expiryDate,
  write: (c, v) => _with(c, expiryDate: v),
);

/// Whether the diver passport shows the card.
final certificationShowInPassportField = EditField<Certification, bool>(
  id: 'showInPassport',
  cardId: _passport,
  read: (c) => c.showInPassport,
  write: (c, v) => _with(c, showInPassport: v),
);

/// The instructor: the buddy picked, and the name and number written on the
/// card. One value, so a pick that fills all three is one change.
typedef CertificationInstructor = InstructorValue;

final certificationInstructorField =
    EditField<Certification, CertificationInstructor>(
      id: 'instructor',
      cardId: _instructor,
      read: (c) => (
        id: c.instructorId,
        name: c.instructorName,
        number: c.instructorNumber,
      ),
      write: (c, v) => _with(
        c,
        instructorId: v.id,
        instructorName: _orNone(v.name),
        instructorNumber: _orNone(v.number),
      ),
      equals: (a, b) =>
          a.id == b.id &&
          _sameText(a.name, b.name) &&
          _sameText(a.number, b.number),
    );

bool _sameBytes(Uint8List? a, Uint8List? b) =>
    identical(a, b) || (a != null && b != null && listEquals(a, b));

final certificationPhotoFrontField = EditField<Certification, Uint8List?>(
  id: 'photoFront',
  cardId: _cardPhotos,
  read: (c) => c.photoFront,
  write: (c, v) => _with(c, photoFront: v),
  equals: _sameBytes,
);

final certificationPhotoBackField = EditField<Certification, Uint8List?>(
  id: 'photoBack',
  cardId: _cardPhotos,
  read: (c) => c.photoBack,
  write: (c, v) => _with(c, photoBack: v),
  equals: _sameBytes,
);

final certificationNotesField = EditField<Certification, String>(
  id: 'notes',
  cardId: _notes,
  read: (c) => c.notes,
  write: (c, v) => _with(c, notes: v.trim()),
  equals: (a, b) => a.trim() == b.trim(),
);

/// [rows] with the agency of row [index] set to [agency]. A level that is
/// not one of [agency]'s is dropped, a visible consequence of the diver's
/// own switch, as the form does. A custom agency has no built-in levels,
/// checked by id as well as by [catalog], since one just created is not in
/// the catalog until it reloads (issue #690).
List<CertificationCredential> setCredentialAgency(
  List<CertificationCredential> rows,
  int index,
  String agency, {
  required CertificationCatalog catalog,
}) {
  final level = rows[index].level;
  final customAgency = CertificationAgency.fromId(agency) == null;
  final resetLevel =
      level != null &&
      ((customAgency && CertificationLevel.fromId(level) != null) ||
          !catalog.levelsFor(agency).any((e) => e.id == level));
  return [
    for (var i = 0; i < rows.length; i++)
      i == index
          ? CertificationCredential(
              agency: agency,
              level: resetLevel ? null : level,
            )
          : rows[i],
  ];
}

/// [rows] with row [index] set to [level].
List<CertificationCredential> setCredentialLevel(
  List<CertificationCredential> rows,
  int index,
  String? level,
) => [
  for (var i = 0; i < rows.length; i++)
    i == index
        ? CertificationCredential(agency: rows[i].agency, level: level)
        : rows[i],
];

/// The row the add action appends to [rows]: the CMAS credential the
/// primary row's level includes ([impliedCredentialOf]), when the card has
/// no CMAS row yet, else a blank row in the primary row's agency (issue
/// #5735). The diver can change or remove it like any other row.
CertificationCredential newCredentialRow(List<CertificationCredential> rows) {
  final implied = impliedCredentialOf(rows.first);
  if (implied != null && !rows.any((r) => r.agency == implied.agency)) {
    return implied;
  }
  return CertificationCredential(agency: rows.first.agency);
}

/// [rows] without row [index]; the card always keeps one, so the last row
/// is not removed. Removing the first promotes the next, as the form does.
List<CertificationCredential> removeCredential(
  List<CertificationCredential> rows,
  int index,
) => rows.length <= 1 ? rows : [...rows.take(index), ...rows.skip(index + 1)];

/// Whether [c] has a title or a level: the form's rule, without which it
/// cannot be saved.
bool certificationHasTitleOrLevel(Certification c) =>
    c.name.trim().isNotEmpty || c.level != null;
