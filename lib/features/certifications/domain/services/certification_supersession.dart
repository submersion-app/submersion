import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';

/// Whether a certification still plays an active role (issue #5601).
enum CertificationActivity {
  /// Warns as it runs out and counts everywhere.
  active,

  /// A newer card of the same holder and credential replaces it: a renewal.
  superseded,

  /// The diver archived it by hand.
  archived,
}

/// Who holds a card: the diver's own, or a buddy's. A holder's cards
/// supersede only one another.
typedef _Holder = ({String? diverId, String? buddyId});

/// What a renewal shares with the card it replaces: the agency, the catalog
/// level (none and `other` count as the same) and the card's name, case
/// folded. The name takes part even with a level: first aid, oxygen
/// provider and the specialty levels each hold distinct courses, and two
/// first aid cards are two credentials, not a renewal. Additional
/// credentials take no part: one agency's renewal must not retire another
/// agency's card.
typedef _Key = ({_Holder holder, String agency, String level, String name});

_Key _keyOf(Certification c) {
  final level = c.level;
  final byLevel = level != null && level != CertificationLevel.other.name;
  return (
    holder: (diverId: c.diverId, buddyId: c.buddyId),
    agency: c.agency,
    level: byLevel ? level : '',
    name: _fold(c.name),
  );
}

String _fold(String name) => name.trim().toLowerCase();

/// Whether [b] is strictly later than [a]: by issue date when both have
/// one, otherwise by expiry date when both have one. Cards that cannot be
/// compared, and equal dates, are never later.
bool _isLater(Certification b, Certification a) {
  final bIssued = b.issueDate;
  final aIssued = a.issueDate;
  if (bIssued != null && aIssued != null) return bIssued.isAfter(aIssued);
  final bExpiry = b.expiryDate;
  final aExpiry = a.expiryDate;
  if (bExpiry != null && aExpiry != null) return bExpiry.isAfter(aExpiry);
  return false;
}

/// The newest of [a] and [b]: latest issue date, then expiry date, then id,
/// so exactly one is named whatever the input order.
Certification _newest(Certification a, Certification b) {
  int cmp(DateTime? x, DateTime? y) {
    if (x == null && y == null) return 0;
    if (x == null) return -1;
    if (y == null) return 1;
    return x.compareTo(y);
  }

  final byIssue = cmp(a.issueDate, b.issueDate);
  if (byIssue != 0) return byIssue > 0 ? a : b;
  final byExpiry = cmp(a.expiryDate, b.expiryDate);
  if (byExpiry != 0) return byExpiry > 0 ? a : b;
  return a.id.compareTo(b.id) >= 0 ? a : b;
}

/// `supersedes[b][a]`: whether `group[b]` supersedes `group[a]`.
///
/// [_isLater] compares some pairs by issue date and others by expiry date,
/// so across three or more cards it can form a cycle in which every card is
/// later than another and all of them would be retired. Between two cards
/// on such a cycle (each reaches the other through "later than"),
/// [_newest]'s total order decides instead; every other pair keeps
/// [_isLater]. The result has no cycle, so each credential keeps an active
/// card, and a renewal entered without an issue date still supersedes the
/// dated card it replaces.
List<List<bool>> _supersessionMatrix(List<Certification> group) {
  final n = group.length;
  final later = [
    for (var b = 0; b < n; b++)
      [for (var a = 0; a < n; a++) a != b && _isLater(group[b], group[a])],
  ];
  // reach[x][y]: x is later than y through a chain of later cards.
  final reach = [
    for (final row in later) [...row],
  ];
  for (var k = 0; k < n; k++) {
    for (var i = 0; i < n; i++) {
      if (!reach[i][k]) continue;
      for (var j = 0; j < n; j++) {
        if (reach[k][j]) reach[i][j] = true;
      }
    }
  }
  return [
    for (var b = 0; b < n; b++)
      [
        for (var a = 0; a < n; a++)
          later[b][a] &&
              (!reach[a][b] ||
                  identical(_newest(group[a], group[b]), group[b])),
      ],
  ];
}

/// Each superseded certification's id mapped to the newest card that
/// supersedes it (issue #5601), the counterpart of the medical clearances'
/// supersession (#4541): a card is superseded when another card of the same
/// holder and credential is later. Archived cards take no part on either
/// side, so archiving the newest card makes the previous one current again.
Map<String, Certification> supersedingCertifications(
  Iterable<Certification> certifications,
) {
  final groups = <_Key, List<Certification>>{};
  for (final c in certifications) {
    if (c.isArchived) continue;
    groups.putIfAbsent(_keyOf(c), () => []).add(c);
  }
  final result = <String, Certification>{};
  for (final group in groups.values) {
    if (group.length < 2) continue;
    final supersedes = _supersessionMatrix(group);
    for (var a = 0; a < group.length; a++) {
      Certification? newest;
      for (var b = 0; b < group.length; b++) {
        if (!supersedes[b][a]) continue;
        newest = newest == null ? group[b] : _newest(newest, group[b]);
      }
      if (newest != null) result[group[a].id] = newest;
    }
  }
  return result;
}

/// [certification]'s activity, given [superseding] from
/// [supersedingCertifications]. Archived wins over superseded.
CertificationActivity certificationActivity(
  Certification certification,
  Map<String, Certification> superseding,
) {
  if (certification.isArchived) return CertificationActivity.archived;
  if (superseding.containsKey(certification.id)) {
    return CertificationActivity.superseded;
  }
  return CertificationActivity.active;
}

/// [certifications] without the archived and superseded ones, in order.
List<Certification> activeCertifications(List<Certification> certifications) {
  final superseding = supersedingCertifications(certifications);
  return [
    for (final c in certifications)
      if (certificationActivity(c, superseding) == CertificationActivity.active)
        c,
  ];
}
