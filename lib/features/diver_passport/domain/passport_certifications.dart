import 'dart:math' as math;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certifications/domain/certification_title.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/domain/services/certification_supersession.dart';

/// The cards a diver passport shows, split the way an agency splits them.
class PassportCertifications {
  /// Cards on an agency's progression ladder, grouped by agency and highest
  /// first within each, followed by cards whose level says nothing (none, or
  /// Other). The agency with the newest card comes first.
  final List<Certification> levels;

  /// Cards for a known level off the ladder, such as nitrox, newest first.
  final List<Certification> specialties;

  /// The highest level held with each agency, further credentials included.
  /// One per agency, because rungs on different ladders do not compare: a
  /// ladder may start with youth levels that another one lacks. Empty when no
  /// card is on a ladder.
  final List<CertificationCredential> highestLevels;

  /// How many active cards the diver left out of the passport.
  final int hidden;

  const PassportCertifications({
    required this.levels,
    required this.specialties,
    this.highestLevels = const [],
    this.hidden = 0,
  });

  bool get isEmpty => levels.isEmpty && specialties.isEmpty;

  /// Splits [certifications], leaving out archived and superseded cards, and
  /// those the diver switched off for the passport.
  /// Expired cards stay: the passport marks them instead.
  ///
  /// A card that grants several credentials is a level when any of them is on
  /// its agency's ladder, and is listed under the first agency that is.
  factory PassportCertifications.from(
    List<Certification> certifications, {
    required CertificationCatalog catalog,
  }) {
    int rankOf(CertificationCredential c) => catalog.rankOf(c.agency, c.level);

    /// The agency whose ladder places [c]: the first it has a rung on. Null
    /// when it is on none.
    String? ladderOf(Certification c) =>
        c.credentials.where((x) => rankOf(x) >= 0).firstOrNull?.agency;

    /// The best rung [c] reaches on [agency]'s ladder, -1 for none.
    int rankOn(String? agency, Certification c) => c.credentials
        .where((x) => x.agency == agency)
        .fold(-1, (best, x) => math.max(best, rankOf(x)));
    bool isUnnamedLevel(Certification c) =>
        c.level == null || c.level == CertificationLevel.other.name;

    int byDateThenTitle(Certification a, Certification b) {
      final aIssued = a.issueDate;
      final bIssued = b.issueDate;
      if (aIssued != null && bIssued != null && aIssued != bIssued) {
        return bIssued.compareTo(aIssued);
      }
      if ((aIssued == null) != (bIssued == null)) {
        return aIssued == null ? 1 : -1;
      }
      return compareTextForSort(
        certificationTitle(a, catalog: catalog),
        certificationTitle(b, catalog: catalog),
      );
    }

    // Superseded first: hiding a renewal must not bring back the card it
    // replaced.
    final current = activeCertifications(certifications);
    final active = [
      for (final c in current)
        if (c.showInPassport) c,
    ];
    final levels = [
      for (final c in active)
        if (ladderOf(c) != null || isUnnamedLevel(c)) c,
    ];
    final specialties = [
      for (final c in active)
        if (ladderOf(c) == null && !isUnnamedLevel(c)) c,
    ];

    // Rungs compare only within one agency, so the ladders follow each other:
    // the one with the newest card first.
    final byDate = levels.where((c) => ladderOf(c) != null).toList()
      ..sort(byDateThenTitle);
    final ladders = {for (final c in byDate) ladderOf(c)!}.toList();
    int place(Certification c) {
      final ladder = ladderOf(c);
      return ladder == null ? ladders.length : ladders.indexOf(ladder);
    }

    levels.sort((a, b) {
      final byLadder = place(a).compareTo(place(b));
      if (byLadder != 0) return byLadder;
      final ladder = ladderOf(a);
      final byRank = rankOn(ladder, b).compareTo(rankOn(ladder, a));
      return byRank != 0 ? byRank : byDateThenTitle(a, b);
    });

    final highest = <String, CertificationCredential>{};
    for (final credential in levels.expand((c) => c.credentials)) {
      final rank = rankOf(credential);
      if (rank < 0) continue;
      final best = highest[credential.agency];
      if (best == null || rank > rankOf(best)) {
        highest[credential.agency] = credential;
      }
    }
    return PassportCertifications(
      highestLevels: List.unmodifiable(highest.values),
      levels: List.unmodifiable(levels),
      hidden: current.length - active.length,
      specialties: List.unmodifiable(specialties..sort(byDateThenTitle)),
    );
  }
}
