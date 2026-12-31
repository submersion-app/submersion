import 'package:submersion/core/constants/certification_levels.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';

/// The CMAS brevet a built-in level includes (issue #5735). One VDST course
/// gives two brevets, the GDL one and the CMAS one, so a card of a level
/// listed here also grants the CMAS level it maps to. Nothing adds that
/// brevet on its own: the diver adds it as a second recognition, and the
/// editor's "Add recognition" presets the new row to it (newCredentialRow).
///
/// A level not listed has no CMAS equivalent with a built-in level: the
/// pool and basic grades, the assistant instructor, TL4 (CMAS M4 is a
/// separate appointment), the courses CMAS does not issue, and the
/// instructor ratings of the Prüferordnung: most include a CMAS instructor
/// brevet, but CMAS's catalog has no specialty instructor level. Every value
/// is a level CMAS's own catalog lists, so the preset row reads as a CMAS
/// course, not as an off-catalog extra: Trimix 2 and Dive Safety and
/// Rescue stay out, because CMAS's catalog has no advanced trimix and no
/// rescue level.
///
/// The mechanism is generic: FFESSM and the other CMAS federations can add
/// their own equivalents here later.
const Map<CertificationLevel, CertificationLevel> kCmasEquivalents = {
  // DTSA grades
  CertificationLevel.vdstDtsa1: CertificationLevel.cmas1StarDiver,
  CertificationLevel.vdstDtsa2: CertificationLevel.cmas2StarDiver,
  CertificationLevel.vdstDtsa3: CertificationLevel.cmas3StarDiver,
  CertificationLevel.vdstDtsa4: CertificationLevel.cmas4StarDiver,
  // Teaching track
  CertificationLevel.vdstTl1: CertificationLevel.cmas1StarInstructor,
  CertificationLevel.vdstTl2: CertificationLevel.cmas2StarInstructor,
  CertificationLevel.vdstTl3: CertificationLevel.cmas3StarInstructor,
  // Gas and tec
  CertificationLevel.vdstNitrox1: CertificationLevel.nitrox,
  CertificationLevel.vdstNitrox2: CertificationLevel.advancedNitrox,
  CertificationLevel.vdstTrimix1: CertificationLevel.trimix,
  CertificationLevel.vdstSidemount: CertificationLevel.sidemount,
  // Rebreather
  CertificationLevel.vdstScrRec: CertificationLevel.rebreather,
  CertificationLevel.vdstCcrBasic: CertificationLevel.rebreather,
  CertificationLevel.vdstCcrRec: CertificationLevel.rebreather,
  CertificationLevel.vdstCcrNormoxicTrimix: CertificationLevel.rebreather,
  CertificationLevel.vdstCcrAdvancedTrimix: CertificationLevel.rebreather,
  // Specialty courses
  CertificationLevel.vdstWreck: CertificationLevel.wreck,
  CertificationLevel.vdstCavern: CertificationLevel.cavern,
};

/// The credential a level implies on the same card (issue #5735).
extension CertificationLevelImpliedCredential on CertificationLevel {
  /// The CMAS credential this level includes, or null when it includes
  /// none with a built-in level.
  CertificationCredential? get impliedCredential {
    final cmas = kCmasEquivalents[this];
    if (cmas == null) return null;
    return CertificationCredential(
      agency: CertificationAgency.cmas.name,
      level: cmas.name,
    );
  }
}

/// The credential [credential] implies, or null. Only a built-in level in
/// its own agency's catalog implies one: a VDST level stored under another
/// agency, or a custom level, implies nothing.
CertificationCredential? impliedCredentialOf(
  CertificationCredential credential,
) {
  final level = CertificationLevel.fromId(credential.level);
  final agency = CertificationAgency.fromId(credential.agency);
  if (level == null || agency == null) return null;
  if (!CertificationLevelCatalog.levelsFor(agency).contains(level)) {
    return null;
  }
  return level.impliedCredential;
}
