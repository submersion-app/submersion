import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certifications/domain/certification_title.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/domain/services/certification_supersession.dart';

/// The cards a diver passport shows, split the way an agency splits them.
class PassportCertifications {
  /// Cards on an agency's progression ladder, highest first, followed by
  /// cards whose level says nothing (none, or Other).
  final List<Certification> levels;

  /// Cards for a known level off the ladder, such as nitrox, newest first.
  final List<Certification> specialties;

  /// The level id that ranks first among [levels], which on a card with
  /// several credentials need not be its primary one. Null when no card is
  /// on a ladder.
  final String? highestLevel;

  /// How many active cards the diver left out of the passport.
  final int hidden;

  const PassportCertifications({
    required this.levels,
    required this.specialties,
    this.highestLevel,
    this.hidden = 0,
  });

  bool get isEmpty => levels.isEmpty && specialties.isEmpty;

  /// Splits [certifications], leaving out archived and superseded cards, and
  /// those the diver switched off for the passport.
  /// Expired cards stay: the passport marks them instead.
  ///
  /// A card that grants several credentials is ranked by its best one, so it
  /// is a level when any of them is on its agency's ladder.
  factory PassportCertifications.from(
    List<Certification> certifications, {
    required CertificationCatalog catalog,
  }) {
    int rank(Certification c) => c.credentials
        .map(
          (credential) => catalog.rankOf(credential.agency, credential.level),
        )
        .reduce((a, b) => a > b ? a : b);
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
        if (rank(c) >= 0 || isUnnamedLevel(c)) c,
    ];
    final specialties = [
      for (final c in active)
        if (rank(c) < 0 && !isUnnamedLevel(c)) c,
    ];
    levels.sort((a, b) {
      final byRank = rank(b).compareTo(rank(a));
      return byRank != 0 ? byRank : byDateThenTitle(a, b);
    });
    final top = levels.where((c) => rank(c) >= 0).firstOrNull;
    return PassportCertifications(
      highestLevel: top?.credentials
          .firstWhere(
            (credential) =>
                catalog.rankOf(credential.agency, credential.level) ==
                rank(top),
          )
          .level,
      levels: List.unmodifiable(levels),
      hidden: current.length - active.length,
      specialties: List.unmodifiable(specialties..sort(byDateThenTitle)),
    );
  }
}
