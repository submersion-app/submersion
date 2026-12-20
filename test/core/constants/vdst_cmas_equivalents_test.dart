import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/certification_levels.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/vdst_cmas_equivalents.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';

/// The CMAS brevet each VDST grade and course includes (issue #5735).
void main() {
  CertificationCredential cmas(CertificationLevel level) =>
      CertificationCredential(agency: 'cmas', level: level.name);

  test('the DTSA grades and TL1-TL3 imply their CMAS stars', () {
    const expected = {
      CertificationLevel.vdstDtsa1: CertificationLevel.cmas1StarDiver,
      CertificationLevel.vdstDtsa2: CertificationLevel.cmas2StarDiver,
      CertificationLevel.vdstDtsa3: CertificationLevel.cmas3StarDiver,
      CertificationLevel.vdstDtsa4: CertificationLevel.cmas4StarDiver,
      CertificationLevel.vdstTl1: CertificationLevel.cmas1StarInstructor,
      CertificationLevel.vdstTl2: CertificationLevel.cmas2StarInstructor,
      CertificationLevel.vdstTl3: CertificationLevel.cmas3StarInstructor,
    };
    expected.forEach((vdst, star) {
      expect(vdst.impliedCredential, cmas(star), reason: vdst.name);
    });
  });

  test('grades with no built-in CMAS level imply nothing', () {
    for (final level in const [
      CertificationLevel.vdstGrundtauchschein,
      CertificationLevel.vdstBasic,
      CertificationLevel.vdstAssistantInstructor,
      CertificationLevel.vdstTl4,
    ]) {
      expect(level.impliedCredential, isNull, reason: level.name);
    }
  });

  test('the courses imply the CMAS course the plan names', () {
    const expected = {
      CertificationLevel.vdstNitrox1: CertificationLevel.nitrox,
      CertificationLevel.vdstNitrox2: CertificationLevel.advancedNitrox,
      CertificationLevel.vdstTrimix1: CertificationLevel.trimix,
      CertificationLevel.vdstSidemount: CertificationLevel.sidemount,
      CertificationLevel.vdstScrRec: CertificationLevel.rebreather,
      CertificationLevel.vdstCcrBasic: CertificationLevel.rebreather,
      CertificationLevel.vdstCcrRec: CertificationLevel.rebreather,
      CertificationLevel.vdstCcrNormoxicTrimix: CertificationLevel.rebreather,
      CertificationLevel.vdstCcrAdvancedTrimix: CertificationLevel.rebreather,
      CertificationLevel.vdstWreck: CertificationLevel.wreck,
      CertificationLevel.vdstCavern: CertificationLevel.cavern,
    };
    expected.forEach((vdst, course) {
      expect(vdst.impliedCredential, cmas(course), reason: vdst.name);
    });
    expect(CertificationLevel.vdstNitrox3.impliedCredential, isNull);
    expect(CertificationLevel.vdstTecBasic.impliedCredential, isNull);
    expect(CertificationLevel.vdstNightDiving.impliedCredential, isNull);
    // CMAS's catalog has no advanced trimix and no rescue level.
    expect(CertificationLevel.vdstTrimix2.impliedCredential, isNull);
    expect(CertificationLevel.vdstDiveSafetyRescue.impliedCredential, isNull);
  });

  test('a VDST instructor rating implies no CMAS credential: CMAS has no '
      'built-in specialty instructor level', () {
    final ratings = CertificationLevelCatalog.specialtiesFor(
      CertificationAgency.vdst,
    ).where((level) => level.isInstructorLevel);
    expect(ratings, hasLength(26));
    for (final rating in ratings) {
      expect(rating.impliedCredential, isNull, reason: rating.name);
    }
  });

  test("every implied level is in CMAS's own catalog", () {
    final cmasLevels = CertificationLevelCatalog.levelsFor(
      CertificationAgency.cmas,
    ).toSet();
    kCmasEquivalents.forEach((from, to) {
      expect(cmasLevels, contains(to), reason: '${from.name} -> ${to.name}');
    });
  });

  test('every mapped level is a VDST built-in, mapped to a non-VDST level', () {
    final vdstLevels = CertificationLevelCatalog.levelsFor(
      CertificationAgency.vdst,
    ).toSet();
    kCmasEquivalents.forEach((from, to) {
      expect(vdstLevels, contains(from), reason: from.name);
      expect(vdstLevels, isNot(contains(to)), reason: to.name);
    });
  });

  test('levels of other agencies imply nothing', () {
    expect(CertificationLevel.openWater.impliedCredential, isNull);
    expect(CertificationLevel.cmas1StarDiver.impliedCredential, isNull);
    expect(CertificationLevel.ffessmN1.impliedCredential, isNull);
  });

  group('impliedCredentialOf', () {
    test('a VDST grade under VDST implies its CMAS credential', () {
      expect(
        impliedCredentialOf(
          const CertificationCredential(agency: 'vdst', level: 'vdstDtsa2'),
        ),
        cmas(CertificationLevel.cmas2StarDiver),
      );
    });

    test('a VDST grade under another agency implies nothing', () {
      expect(
        impliedCredentialOf(
          const CertificationCredential(agency: 'padi', level: 'vdstDtsa2'),
        ),
        isNull,
      );
    });

    test('no level, a custom level or a custom agency implies nothing', () {
      expect(
        impliedCredentialOf(const CertificationCredential(agency: 'vdst')),
        isNull,
      );
      expect(
        impliedCredentialOf(
          const CertificationCredential(agency: 'vdst', level: 'custom-id'),
        ),
        isNull,
      );
      expect(
        impliedCredentialOf(
          const CertificationCredential(agency: 'club', level: 'vdstDtsa1'),
        ),
        isNull,
      );
    });
  });
}
