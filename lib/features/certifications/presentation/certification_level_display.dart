import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Localized name for a [CertificationLevel].
///
/// [CertificationLevel.displayName] stays hardcoded English on purpose: it
/// feeds data interchange (UDDF import/export, the field extractor, the PDF
/// templates) and the legacy derived-name matching in certification_title.dart.
/// This getter drives on-screen UI so the same values honor the active locale
/// (issue #1608).
///
/// Agency-specific proprietary grade names (BSAC, GUE, TDI Extended Range,
/// ACUC, DAN, VDST, and the whole FFESSM federation cursus) keep their own-language names in every
/// locale, the same way the agency acronyms are not translated.
///
/// The switch is exhaustive by enum value, so adding a value is a compile error
/// until it is wired to a localization key (or, for a proprietary grade name,
/// to [displayName]).
extension CertificationLevelDisplay on CertificationLevel {
  String localizedName(AppLocalizations l10n) => switch (this) {
    CertificationLevel.openWater => l10n.enum_certificationLevel_openWater,
    CertificationLevel.advancedOpenWater =>
      l10n.enum_certificationLevel_advancedOpenWater,
    CertificationLevel.rescue => l10n.enum_certificationLevel_rescue,
    CertificationLevel.diveGuide => l10n.enum_certificationLevel_diveGuide,
    CertificationLevel.diveMaster => l10n.enum_certificationLevel_diveMaster,
    CertificationLevel.instructor => l10n.enum_certificationLevel_instructor,
    CertificationLevel.masterInstructor =>
      l10n.enum_certificationLevel_masterInstructor,
    CertificationLevel.courseDirector =>
      l10n.enum_certificationLevel_courseDirector,
    CertificationLevel.nitrox => l10n.enum_certificationLevel_nitrox,
    CertificationLevel.advancedNitrox =>
      l10n.enum_certificationLevel_advancedNitrox,
    CertificationLevel.decompression =>
      l10n.enum_certificationLevel_decompression,
    CertificationLevel.trimix => l10n.enum_certificationLevel_trimix,
    CertificationLevel.cavern => l10n.enum_certificationLevel_cavern,
    CertificationLevel.cave => l10n.enum_certificationLevel_cave,
    CertificationLevel.wreck => l10n.enum_certificationLevel_wreck,
    CertificationLevel.sidemount => l10n.enum_certificationLevel_sidemount,
    CertificationLevel.rebreather => l10n.enum_certificationLevel_rebreather,
    CertificationLevel.techDiver => l10n.enum_certificationLevel_techDiver,
    CertificationLevel.firstAid => l10n.enum_certificationLevel_firstAid,
    CertificationLevel.oxygenProvider =>
      l10n.enum_certificationLevel_oxygenProvider,
    CertificationLevel.masterDiver => l10n.enum_certificationLevel_masterDiver,
    CertificationLevel.assistantInstructor =>
      l10n.enum_certificationLevel_assistantInstructor,
    CertificationLevel.extendedRange =>
      l10n.enum_certificationLevel_extendedRange,
    CertificationLevel.advancedTrimix =>
      l10n.enum_certificationLevel_advancedTrimix,
    CertificationLevel.cmas1StarDiver =>
      l10n.enum_certificationLevel_cmas1StarDiver,
    CertificationLevel.cmas2StarDiver =>
      l10n.enum_certificationLevel_cmas2StarDiver,
    CertificationLevel.cmas3StarDiver =>
      l10n.enum_certificationLevel_cmas3StarDiver,
    CertificationLevel.cmas4StarDiver =>
      l10n.enum_certificationLevel_cmas4StarDiver,
    CertificationLevel.cmas3StarDiverAssistantInstructor =>
      l10n.enum_certificationLevel_cmas3StarDiverAssistantInstructor,
    CertificationLevel.cmas4StarDiverAssistantInstructor =>
      l10n.enum_certificationLevel_cmas4StarDiverAssistantInstructor,
    CertificationLevel.cmas1StarInstructor =>
      l10n.enum_certificationLevel_cmas1StarInstructor,
    CertificationLevel.cmas2StarInstructor =>
      l10n.enum_certificationLevel_cmas2StarInstructor,
    CertificationLevel.cmas3StarInstructor =>
      l10n.enum_certificationLevel_cmas3StarInstructor,
    CertificationLevel.bsacOceanDiver =>
      l10n.enum_certificationLevel_bsacOceanDiver,
    CertificationLevel.bsacSportsDiver =>
      l10n.enum_certificationLevel_bsacSportsDiver,
    CertificationLevel.bsacDiveLeader =>
      l10n.enum_certificationLevel_bsacDiveLeader,
    CertificationLevel.bsacAdvancedDiver =>
      l10n.enum_certificationLevel_bsacAdvancedDiver,
    CertificationLevel.bsacFirstClassDiver =>
      l10n.enum_certificationLevel_bsacFirstClassDiver,
    CertificationLevel.bsacOpenWaterInstructor =>
      l10n.enum_certificationLevel_bsacOpenWaterInstructor,
    CertificationLevel.bsacAdvancedInstructor =>
      l10n.enum_certificationLevel_bsacAdvancedInstructor,
    CertificationLevel.bsacNationalInstructor =>
      l10n.enum_certificationLevel_bsacNationalInstructor,
    CertificationLevel.gueFundamentals =>
      l10n.enum_certificationLevel_gueFundamentals,
    CertificationLevel.gueRec1 => l10n.enum_certificationLevel_gueRec1,
    CertificationLevel.gueRec2 => l10n.enum_certificationLevel_gueRec2,
    CertificationLevel.gueRec3 => l10n.enum_certificationLevel_gueRec3,
    CertificationLevel.gueTech1 => l10n.enum_certificationLevel_gueTech1,
    CertificationLevel.gueTech2 => l10n.enum_certificationLevel_gueTech2,
    CertificationLevel.gueCave1 => l10n.enum_certificationLevel_gueCave1,
    CertificationLevel.gueCave2 => l10n.enum_certificationLevel_gueCave2,
    CertificationLevel.gueDpv => l10n.enum_certificationLevel_gueDpv,
    // The FFESSM cursus (issue #690 / #1607) is the French federation's own
    // Manuel de Formation Technique; its grade names are French proper nouns
    // and are not localized, the same as the BSAC / GUE proprietary names.
    CertificationLevel.ffessmPlongeurBronze ||
    CertificationLevel.ffessmPlongeurArgent ||
    CertificationLevel.ffessmPlongeurOr ||
    CertificationLevel.ffessmN1 ||
    CertificationLevel.ffessmN2 ||
    CertificationLevel.ffessmN3 ||
    CertificationLevel.ffessmN4 ||
    CertificationLevel.ffessmN5 ||
    CertificationLevel.ffessmInitiateur ||
    CertificationLevel.ffessmE2 ||
    CertificationLevel.ffessmMf1 ||
    CertificationLevel.ffessmMf2 ||
    CertificationLevel.ffessmPe12 ||
    CertificationLevel.ffessmPe40 ||
    CertificationLevel.ffessmPe60 ||
    CertificationLevel.ffessmPa12 ||
    CertificationLevel.ffessmPa20 ||
    CertificationLevel.ffessmPa40 ||
    CertificationLevel.ffessmNitrox ||
    CertificationLevel.ffessmNitroxConfirme ||
    CertificationLevel.ffessmMoniteurNitroxConfirme ||
    CertificationLevel.ffessmTrimixElementaire ||
    CertificationLevel.ffessmTrimix ||
    CertificationLevel.ffessmMoniteurTrimix ||
    CertificationLevel.ffessmRecycleurScr ||
    CertificationLevel.ffessmRecycleurCcr ||
    CertificationLevel.ffessmMoniteurRecycleurCcr ||
    CertificationLevel.ffessmRifap ||
    CertificationLevel.ffessmAnteor ||
    CertificationLevel.ffessmVetementEtanche ||
    CertificationLevel.ffessmSidemount ||
    CertificationLevel.ffessmTiv ||
    CertificationLevel.ffessmFormateurTiv ||
    CertificationLevel.ffessmBio1 ||
    CertificationLevel.ffessmBio2 ||
    CertificationLevel.ffessmFormateurBio1 ||
    CertificationLevel.ffessmFormateurBio2 ||
    CertificationLevel.ffessmFormateurBio3 ||
    CertificationLevel.ffessmSouterrain1 ||
    CertificationLevel.ffessmSouterrain2 ||
    CertificationLevel.ffessmSouterrain3 ||
    CertificationLevel.ffessmPhoto1 ||
    CertificationLevel.ffessmPhoto2 ||
    CertificationLevel.ffessmPhoto3 ||
    CertificationLevel.ffessmVideo1 ||
    CertificationLevel.ffessmVideo2 ||
    CertificationLevel.ffessmVideo3 ||
    // ACUC and DAN credential names (issue #690) are the agencies' own
    // proper names, kept in English like the BSAC and GUE ratings.
    CertificationLevel.acucScubaDiver ||
    CertificationLevel.acucAdvancedDiver ||
    CertificationLevel.acucRescueLeader ||
    CertificationLevel.acucUnderwaterGuide ||
    CertificationLevel.acucTeachingAssistant ||
    CertificationLevel.acucOpenWaterInstructor ||
    CertificationLevel.acucAdvancedInstructor ||
    CertificationLevel.acucInstructorTrainer ||
    CertificationLevel.acucInstructorTrainerEvaluator ||
    CertificationLevel.danBls ||
    CertificationLevel.danEmergencyOxygen ||
    CertificationLevel.danDfaPro ||
    CertificationLevel.danDemp ||
    CertificationLevel.danInstructor ||
    CertificationLevel.danInstructorTrainer ||
    CertificationLevel.danAdvancedOxygen ||
    CertificationLevel.danNeurologicalAssessment ||
    CertificationLevel.danMarineLifeInjuries ||
    // TDI's own course names (issue #3072) are the agency's proper nouns,
    // kept in English like the BSAC, GUE, ACUC and DAN names above.
    CertificationLevel.tdiNitroxDiver ||
    CertificationLevel.tdiSidemountDiver ||
    CertificationLevel.tdiIntroToTechDiving ||
    CertificationLevel.tdiAdvancedNitroxDiver ||
    CertificationLevel.tdiDecompressionProceduresDiver ||
    CertificationLevel.tdiHelitroxDiver ||
    CertificationLevel.tdiExtendedRangeDiver ||
    CertificationLevel.tdiTrimixDiver ||
    CertificationLevel.tdiAdvancedTrimixDiver ||
    CertificationLevel.tdiAirDiluentCcrDiver ||
    CertificationLevel.tdiSemiClosedRebreatherDiver ||
    CertificationLevel.tdiAirDiluentDecoCcrDiver ||
    CertificationLevel.tdiHelitroxCcrDiver ||
    CertificationLevel.tdiMixedGasCcrDiver ||
    CertificationLevel.tdiAdvancedMixedGasCcrDiver ||
    CertificationLevel.tdiNitroxGasBlender ||
    CertificationLevel.tdiAdvancedGasBlender ||
    CertificationLevel.tdiO2ServiceTechnician ||
    CertificationLevel.tdiCavernDiver ||
    CertificationLevel.tdiIntroToCaveDiver ||
    CertificationLevel.tdiAdvancedWreckDiver ||
    CertificationLevel.tdiFullCaveDiver ||
    CertificationLevel.tdiRebreatherCavernDiver ||
    CertificationLevel.tdiRebreatherIntroCaveDiver ||
    CertificationLevel.tdiRebreatherFullCaveDiver ||
    CertificationLevel.tdiDpvDiver ||
    CertificationLevel.tdiMineDiver ||
    CertificationLevel.tdiCaveSurveyingDiver ||
    CertificationLevel.tdiStageCaveDiver ||
    CertificationLevel.tdiDpvCaveDiver ||
    CertificationLevel.tdiTechnicalDivemaster ||
    CertificationLevel.tdiNonDivingSpecialtyInstructor ||
    CertificationLevel.tdiInstructor ||
    CertificationLevel.tdiInstructorTrainer ||
    // IART's own course names (issue #3357) are the agency's proper nouns,
    // kept in English like the TDI/BSAC/GUE/ACUC/DAN names above.
    CertificationLevel.iartOpenWaterNitroxDiver ||
    CertificationLevel.iartAdvancedNitroxDiver ||
    CertificationLevel.iartRecreationalTrimix ||
    CertificationLevel.iartExtendedRangeNormoxicTrimix ||
    CertificationLevel.iartSidemount ||
    CertificationLevel.iartDecompression ||
    CertificationLevel.iartDriftDiving ||
    CertificationLevel.iartNightDiving ||
    CertificationLevel.iartDrysuitDiving ||
    CertificationLevel.iartRebreatherLevel1 ||
    CertificationLevel.iartRebreatherLevel2 ||
    CertificationLevel.iartRebreatherLevel3 ||
    CertificationLevel.iartRebreatherRescue ||
    CertificationLevel.iartCavern ||
    CertificationLevel.iartCaveIntroduce ||
    CertificationLevel.iartFullCave ||
    CertificationLevel.iartTechCave ||
    CertificationLevel.iartCaveDpv ||
    CertificationLevel.iartWreck ||
    CertificationLevel.iartDpvScooter ||
    CertificationLevel.iartGasBlender ||
    CertificationLevel.iartIoc ||
    CertificationLevel.iartItp ||
    CertificationLevel.iartIe ||
    CertificationLevel.iartIdc ||
    CertificationLevel.iartDiveGuide ||
    // VDST's own course names (issue #5735) are the federation's proper
    // nouns, kept as printed on the card in every locale.
    CertificationLevel.vdstGrundtauchschein ||
    CertificationLevel.vdstBasic ||
    CertificationLevel.vdstDtsa1 ||
    CertificationLevel.vdstDtsa2 ||
    CertificationLevel.vdstDtsa3 ||
    CertificationLevel.vdstDtsa4 ||
    CertificationLevel.vdstAssistantInstructor ||
    CertificationLevel.vdstTl1 ||
    CertificationLevel.vdstTl2 ||
    CertificationLevel.vdstTl3 ||
    CertificationLevel.vdstTl4 ||
    CertificationLevel.vdstNitrox1 ||
    CertificationLevel.vdstNitrox2 ||
    CertificationLevel.vdstNitrox3 ||
    CertificationLevel.vdstTecBasic ||
    CertificationLevel.vdstTrimix1 ||
    CertificationLevel.vdstTrimix2 ||
    CertificationLevel.vdstGasBlender1 ||
    CertificationLevel.vdstGasBlender2 ||
    CertificationLevel.vdstSidemount ||
    CertificationLevel.vdstScrRec ||
    CertificationLevel.vdstCcrBasic ||
    CertificationLevel.vdstCcrRec ||
    CertificationLevel.vdstCcrNormoxicTrimix ||
    CertificationLevel.vdstCcrAdvancedTrimix ||
    CertificationLevel.vdstOrientation ||
    CertificationLevel.vdstDiveSafetyRescue ||
    CertificationLevel.vdstNightDiving ||
    CertificationLevel.vdstDrysuit ||
    CertificationLevel.vdstCurrentDiving ||
    CertificationLevel.vdstWreck ||
    CertificationLevel.vdstCavern ||
    CertificationLevel.vdstIceDiving ||
    CertificationLevel.vdstScooter ||
    CertificationLevel.vdstGroupLeading ||
    CertificationLevel.vdstDeepDiving ||
    CertificationLevel.vdstChildrenDivingInstructor ||
    CertificationLevel.vdstSndInstructor ||
    CertificationLevel.vdstSidemountInstructor ||
    CertificationLevel.vdstBasicNitroxInstructor ||
    CertificationLevel.vdstAdvancedNitroxInstructor ||
    CertificationLevel.vdstNitroxInstructorTrainer ||
    CertificationLevel.vdstNormoxicTrimixInstructor ||
    CertificationLevel.vdstTrimixInstructor ||
    CertificationLevel.vdstTrimixInstructorTrainer ||
    CertificationLevel.vdstScrRecInstructor ||
    CertificationLevel.vdstCcrRecInstructor ||
    CertificationLevel.vdstCcrNormoxicTrimixInstructor ||
    CertificationLevel.vdstCcrAdvancedTrimixInstructor ||
    CertificationLevel.vdstScrRecInstructorTrainer ||
    CertificationLevel.vdstCcrRecInstructorTrainer ||
    CertificationLevel.vdstCcrNormoxicTrimixInstructorTrainer ||
    CertificationLevel.vdstCcrAdvancedTrimixInstructorTrainer ||
    CertificationLevel.vdstMedicalInstructor ||
    CertificationLevel.vdstPhotoInstructor1 ||
    CertificationLevel.vdstPhotoInstructor2 ||
    CertificationLevel.vdstPhotoInstructor3 ||
    CertificationLevel.vdstVideoInstructor1 ||
    CertificationLevel.vdstVideoInstructor2 ||
    CertificationLevel.vdstVideoInstructor3 ||
    CertificationLevel.vdstEnvironmentalInstructor1 ||
    CertificationLevel.vdstEnvironmentalInstructor2 => displayName,
    CertificationLevel.other => l10n.enum_certificationLevel_other,
  };
}
