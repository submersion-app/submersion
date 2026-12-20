import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';

void main() {
  test('isProfessionalLevel is true for exactly the professional ratings', () {
    const professionalLevels = {
      // Generic ladder
      CertificationLevel.diveGuide,
      CertificationLevel.diveMaster,
      CertificationLevel.assistantInstructor,
      CertificationLevel.instructor,
      CertificationLevel.masterInstructor,
      CertificationLevel.courseDirector,
      // CMAS
      CertificationLevel.cmas3StarDiverAssistantInstructor,
      CertificationLevel.cmas4StarDiverAssistantInstructor,
      CertificationLevel.cmas1StarInstructor,
      CertificationLevel.cmas2StarInstructor,
      CertificationLevel.cmas3StarInstructor,
      // BSAC
      CertificationLevel.bsacOpenWaterInstructor,
      CertificationLevel.bsacAdvancedInstructor,
      CertificationLevel.bsacNationalInstructor,
      // FFESSM cadre and teaching ratings
      CertificationLevel.ffessmN4,
      CertificationLevel.ffessmN5,
      CertificationLevel.ffessmInitiateur,
      CertificationLevel.ffessmE2,
      CertificationLevel.ffessmMf1,
      CertificationLevel.ffessmMf2,
      CertificationLevel.ffessmMoniteurNitroxConfirme,
      CertificationLevel.ffessmMoniteurTrimix,
      CertificationLevel.ffessmMoniteurRecycleurCcr,
      CertificationLevel.ffessmFormateurTiv,
      CertificationLevel.ffessmFormateurBio1,
      CertificationLevel.ffessmFormateurBio2,
      CertificationLevel.ffessmFormateurBio3,
      // ACUC
      CertificationLevel.acucUnderwaterGuide,
      CertificationLevel.acucTeachingAssistant,
      CertificationLevel.acucOpenWaterInstructor,
      CertificationLevel.acucAdvancedInstructor,
      CertificationLevel.acucInstructorTrainer,
      CertificationLevel.acucInstructorTrainerEvaluator,
      // DAN
      CertificationLevel.danInstructor,
      CertificationLevel.danInstructorTrainer,
      // TDI
      CertificationLevel.tdiTechnicalDivemaster,
      CertificationLevel.tdiNonDivingSpecialtyInstructor,
      CertificationLevel.tdiInstructor,
      CertificationLevel.tdiInstructorTrainer,
      // IART instructor track and dive guide
      CertificationLevel.iartIoc,
      CertificationLevel.iartItp,
      CertificationLevel.iartIe,
      CertificationLevel.iartIdc,
      CertificationLevel.iartDiveGuide,
      // VDST dive leader and up: GDL 3 and 4 star, the assistant instructor
      // and TL1-TL4 (issue #5735)
      CertificationLevel.vdstDtsa3,
      CertificationLevel.vdstDtsa4,
      CertificationLevel.vdstAssistantInstructor,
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
        level.isProfessionalLevel,
        professionalLevels.contains(level),
        reason: '${level.name} isProfessionalLevel mismatch',
      );
    }
  });

  test('every instructor grade is also a professional rating', () {
    for (final level in CertificationLevel.values) {
      if (level.isInstructorLevel) {
        expect(level.isProfessionalLevel, isTrue, reason: level.name);
      }
    }
  });

  test('courses named for professionals are not professional ratings', () {
    // Holding DAN's first aid course for professionals, or a rescue or
    // leadership-adjacent diver grade, does not make the holder a pro.
    expect(CertificationLevel.danDfaPro.isProfessionalLevel, isFalse);
    expect(CertificationLevel.rescue.isProfessionalLevel, isFalse);
    expect(CertificationLevel.acucRescueLeader.isProfessionalLevel, isFalse);
    expect(CertificationLevel.bsacDiveLeader.isProfessionalLevel, isFalse);
    expect(CertificationLevel.masterDiver.isProfessionalLevel, isFalse);
  });
}
