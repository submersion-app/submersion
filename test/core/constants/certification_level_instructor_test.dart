import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/certification_levels.dart';
import 'package:submersion/core/constants/enums.dart';

void main() {
  test('isInstructorLevel is true for exactly the instructor grades', () {
    const instructorLevels = {
      CertificationLevel.instructor,
      CertificationLevel.masterInstructor,
      CertificationLevel.courseDirector,
      CertificationLevel.cmas1StarInstructor,
      CertificationLevel.cmas2StarInstructor,
      CertificationLevel.cmas3StarInstructor,
      CertificationLevel.bsacOpenWaterInstructor,
      CertificationLevel.bsacAdvancedInstructor,
      CertificationLevel.bsacNationalInstructor,
      CertificationLevel.ffessmMf1,
      CertificationLevel.ffessmMf2,
      CertificationLevel.tdiInstructor,
      CertificationLevel.tdiInstructorTrainer,
      CertificationLevel.acucOpenWaterInstructor,
      CertificationLevel.acucAdvancedInstructor,
      CertificationLevel.acucInstructorTrainer,
      CertificationLevel.acucInstructorTrainerEvaluator,
      CertificationLevel.danInstructor,
      CertificationLevel.danInstructorTrainer,
      // VDST teaching track (issue #5735)
      CertificationLevel.vdstTl1,
      CertificationLevel.vdstTl2,
      CertificationLevel.vdstTl3,
      CertificationLevel.vdstTl4,
      // VDST instructor ratings (Prüferordnung)
      CertificationLevel.vdstChildrenDivingInstructor,
      CertificationLevel.vdstSndInstructor,
      CertificationLevel.vdstSidemountInstructor,
      CertificationLevel.vdstBasicNitroxInstructor,
      CertificationLevel.vdstAdvancedNitroxInstructor,
      CertificationLevel.vdstNitroxInstructorTrainer,
      CertificationLevel.vdstNormoxicTrimixInstructor,
      CertificationLevel.vdstTrimixInstructor,
      CertificationLevel.vdstTrimixInstructorTrainer,
      CertificationLevel.vdstScrRecInstructor,
      CertificationLevel.vdstCcrRecInstructor,
      CertificationLevel.vdstCcrNormoxicTrimixInstructor,
      CertificationLevel.vdstCcrAdvancedTrimixInstructor,
      CertificationLevel.vdstScrRecInstructorTrainer,
      CertificationLevel.vdstCcrRecInstructorTrainer,
      CertificationLevel.vdstCcrNormoxicTrimixInstructorTrainer,
      CertificationLevel.vdstCcrAdvancedTrimixInstructorTrainer,
      CertificationLevel.vdstMedicalInstructor,
      CertificationLevel.vdstPhotoInstructor1,
      CertificationLevel.vdstPhotoInstructor2,
      CertificationLevel.vdstPhotoInstructor3,
      CertificationLevel.vdstVideoInstructor1,
      CertificationLevel.vdstVideoInstructor2,
      CertificationLevel.vdstVideoInstructor3,
      CertificationLevel.vdstEnvironmentalInstructor1,
      CertificationLevel.vdstEnvironmentalInstructor2,
    };
    for (final level in CertificationLevel.values) {
      expect(
        level.isInstructorLevel,
        instructorLevels.contains(level),
        reason: '${level.name} isInstructorLevel mismatch',
      );
    }
    // Assistant instructors cannot independently certify.
    expect(
      CertificationLevel.vdstAssistantInstructor.isInstructorLevel,
      isFalse,
    );
    expect(CertificationLevel.assistantInstructor.isInstructorLevel, isFalse);
    expect(
      CertificationLevel.cmas3StarDiverAssistantInstructor.isInstructorLevel,
      isFalse,
    );
    // ACUC's teaching assistant and DAN's provider credentials do not
    // certify divers (issue #690).
    expect(CertificationLevel.acucTeachingAssistant.isInstructorLevel, isFalse);
    expect(CertificationLevel.danDemp.isInstructorLevel, isFalse);
    // TDI's Technical Divemaster does not independently certify students,
    // and Non-Diving Specialty Instructor teaches classroom-only specialties
    // rather than certifying open-water skills (issue #3072).
    expect(
      CertificationLevel.tdiTechnicalDivemaster.isInstructorLevel,
      isFalse,
    );
    expect(
      CertificationLevel.tdiNonDivingSpecialtyInstructor.isInstructorLevel,
      isFalse,
    );
  });

  test('diveGuide sits directly below diveMaster on every ladder that has '
      'diveMaster', () {
    for (final agency in [
      CertificationAgency.padi, // generic ladder
      CertificationAgency.ssi,
      CertificationAgency.naui,
      CertificationAgency.sdi,
      CertificationAgency.raid,
      null, // generic fallback
    ]) {
      final ladder = CertificationLevelCatalog.ladderFor(agency);
      final guideIdx = ladder.indexOf(CertificationLevel.diveGuide);
      final dmIdx = ladder.indexOf(CertificationLevel.diveMaster);
      expect(dmIdx, greaterThan(-1));
      expect(
        guideIdx,
        dmIdx - 1,
        reason:
            'diveGuide must rank immediately below diveMaster '
            'for agency $agency',
      );
    }
    // Ladders without diveMaster must NOT gain diveGuide.
    expect(
      CertificationLevelCatalog.ladderFor(CertificationAgency.gue),
      isNot(contains(CertificationLevel.diveGuide)),
    );
    expect(
      CertificationLevelCatalog.ladderFor(CertificationAgency.bsac),
      isNot(contains(CertificationLevel.diveGuide)),
    );
  });
}
