import 'package:submersion/core/constants/enums.dart';

/// Agency-specific certification level catalogs (issue #546).
///
/// Each agency exposes its core progression ladder plus the cross-agency
/// [specialties] set. Levels are still persisted as enum-name text, so this
/// catalog only shapes what the dropdowns offer - it never restricts what
/// can be stored or parsed.
abstract final class CertificationLevelCatalog {
  /// Specialty levels offered by essentially every agency.
  static const List<CertificationLevel> specialties = [
    CertificationLevel.nitrox,
    CertificationLevel.advancedNitrox,
    CertificationLevel.decompression,
    CertificationLevel.trimix,
    CertificationLevel.cavern,
    CertificationLevel.cave,
    CertificationLevel.wreck,
    CertificationLevel.sidemount,
    CertificationLevel.rebreather,
    CertificationLevel.techDiver,
    CertificationLevel.firstAid,
    CertificationLevel.oxygenProvider,
  ];

  static const List<CertificationLevel> _genericLadder = [
    CertificationLevel.openWater,
    CertificationLevel.advancedOpenWater,
    CertificationLevel.rescue,
    CertificationLevel.masterDiver,
    CertificationLevel.diveGuide,
    CertificationLevel.diveMaster,
    CertificationLevel.assistantInstructor,
    CertificationLevel.instructor,
    CertificationLevel.masterInstructor,
    CertificationLevel.courseDirector,
  ];

  static const List<CertificationLevel> _ssiLadder = [
    CertificationLevel.openWater,
    CertificationLevel.advancedOpenWater,
    CertificationLevel.rescue,
    CertificationLevel.masterDiver,
    CertificationLevel.diveGuide,
    CertificationLevel.diveMaster,
    CertificationLevel.assistantInstructor,
    CertificationLevel.instructor,
  ];

  static const List<CertificationLevel> _nauiLadder = [
    CertificationLevel.openWater,
    CertificationLevel.advancedOpenWater,
    CertificationLevel.rescue,
    CertificationLevel.masterDiver,
    CertificationLevel.diveGuide,
    CertificationLevel.diveMaster,
    CertificationLevel.assistantInstructor,
    CertificationLevel.instructor,
    CertificationLevel.courseDirector,
  ];

  /// SDI's ladder (issue #3194): NAUI's, plus the senior instructor rung SDI
  /// ranks between Instructor and Course Director (its Elite Scuba
  /// Instructor), offered as the generic Master Instructor.
  static const List<CertificationLevel> _sdiLadder = [
    CertificationLevel.openWater,
    CertificationLevel.advancedOpenWater,
    CertificationLevel.rescue,
    CertificationLevel.masterDiver,
    CertificationLevel.diveGuide,
    CertificationLevel.diveMaster,
    CertificationLevel.assistantInstructor,
    CertificationLevel.instructor,
    CertificationLevel.masterInstructor,
    CertificationLevel.courseDirector,
  ];

  static const List<CertificationLevel> _raidLadder = [
    CertificationLevel.openWater,
    CertificationLevel.advancedOpenWater,
    CertificationLevel.rescue,
    CertificationLevel.masterDiver,
    CertificationLevel.diveGuide,
    CertificationLevel.diveMaster,
    CertificationLevel.instructor,
  ];

  static const List<CertificationLevel> _techLadder = [
    CertificationLevel.nitrox,
    CertificationLevel.advancedNitrox,
    CertificationLevel.decompression,
    CertificationLevel.extendedRange,
    CertificationLevel.trimix,
    CertificationLevel.advancedTrimix,
    CertificationLevel.cavern,
    CertificationLevel.cave,
    CertificationLevel.rebreather,
    CertificationLevel.instructor,
  ];

  static const List<CertificationLevel> _gueLadder = [
    CertificationLevel.gueFundamentals,
    CertificationLevel.gueRec1,
    CertificationLevel.gueRec2,
    CertificationLevel.gueRec3,
    CertificationLevel.gueTech1,
    CertificationLevel.gueTech2,
    CertificationLevel.gueCave1,
    CertificationLevel.gueCave2,
    CertificationLevel.gueDpv,
    CertificationLevel.instructor,
  ];

  static const List<CertificationLevel> _bsacLadder = [
    CertificationLevel.bsacOceanDiver,
    CertificationLevel.bsacSportsDiver,
    CertificationLevel.bsacDiveLeader,
    CertificationLevel.bsacAdvancedDiver,
    CertificationLevel.bsacFirstClassDiver,
    CertificationLevel.bsacOpenWaterInstructor,
    CertificationLevel.bsacAdvancedInstructor,
    CertificationLevel.bsacNationalInstructor,
  ];

  static const List<CertificationLevel> _cmasLadder = [
    CertificationLevel.cmas1StarDiver,
    CertificationLevel.cmas2StarDiver,
    CertificationLevel.cmas3StarDiver,
    CertificationLevel.cmas4StarDiver,
    CertificationLevel.cmas3StarDiverAssistantInstructor,
    CertificationLevel.cmas4StarDiverAssistantInstructor,
    CertificationLevel.cmas1StarInstructor,
    CertificationLevel.cmas2StarInstructor,
    CertificationLevel.cmas3StarInstructor,
  ];

  /// FFESSM progression ladder (issue #690): the youth cursus, then the
  /// Niveaux, then the E1-E4 teaching track. The modular PE/PA aptitudes and
  /// the Tek / safety qualifications are NOT rungs — a diver validates them
  /// alongside a Niveau, not in place of one — so they live in
  /// [_ffessmSpecialties]. CMAS-affiliated but distinctly named, so it does
  /// not reuse [_cmasLadder].
  static const List<CertificationLevel> _ffessmLadder = [
    CertificationLevel.ffessmPlongeurBronze,
    CertificationLevel.ffessmPlongeurArgent,
    CertificationLevel.ffessmPlongeurOr,
    CertificationLevel.ffessmN1,
    CertificationLevel.ffessmN2,
    CertificationLevel.ffessmN3,
    CertificationLevel.ffessmN4,
    CertificationLevel.ffessmN5,
    CertificationLevel.ffessmInitiateur,
    CertificationLevel.ffessmE2,
    CertificationLevel.ffessmMf1,
    CertificationLevel.ffessmMf2,
  ];

  /// FFESSM's modular qualifications, offered instead of the shared
  /// [specialties] for this agency: the PE/PA aptitudes (validated on their
  /// own, e.g. N1 + PA-20 + PE-40), the Tek mixed-gas / rebreather brevets,
  /// the safety and the technical qualifications. FFESSM names its own, the
  /// same way the CMAS/BSAC/GUE ratings are their own values.
  static const List<CertificationLevel> _ffessmSpecialties = [
    CertificationLevel.ffessmPe12,
    CertificationLevel.ffessmPe40,
    CertificationLevel.ffessmPe60,
    CertificationLevel.ffessmPa12,
    CertificationLevel.ffessmPa20,
    CertificationLevel.ffessmPa40,
    CertificationLevel.ffessmNitrox,
    CertificationLevel.ffessmNitroxConfirme,
    CertificationLevel.ffessmMoniteurNitroxConfirme,
    CertificationLevel.ffessmTrimixElementaire,
    CertificationLevel.ffessmTrimix,
    CertificationLevel.ffessmMoniteurTrimix,
    CertificationLevel.ffessmRecycleurScr,
    CertificationLevel.ffessmRecycleurCcr,
    CertificationLevel.ffessmMoniteurRecycleurCcr,
    CertificationLevel.ffessmRifap,
    CertificationLevel.ffessmAnteor,
    CertificationLevel.ffessmVetementEtanche,
    CertificationLevel.ffessmSidemount,
    CertificationLevel.ffessmTiv,
    CertificationLevel.ffessmFormateurTiv,
    CertificationLevel.ffessmBio1,
    CertificationLevel.ffessmBio2,
    CertificationLevel.ffessmFormateurBio1,
    CertificationLevel.ffessmFormateurBio2,
    CertificationLevel.ffessmFormateurBio3,
    CertificationLevel.ffessmSouterrain1,
    CertificationLevel.ffessmSouterrain2,
    CertificationLevel.ffessmSouterrain3,
    CertificationLevel.ffessmPhoto1,
    CertificationLevel.ffessmPhoto2,
    CertificationLevel.ffessmPhoto3,
    CertificationLevel.ffessmVideo1,
    CertificationLevel.ffessmVideo2,
    CertificationLevel.ffessmVideo3,
  ];

  /// ACUC progression (issue #690), from ACUC's own course pages: entry,
  /// recreational, leadership, then the instructor track.
  static const List<CertificationLevel> _acucLadder = [
    CertificationLevel.acucScubaDiver,
    CertificationLevel.openWater,
    CertificationLevel.acucAdvancedDiver,
    CertificationLevel.acucRescueLeader,
    CertificationLevel.masterDiver,
    CertificationLevel.acucUnderwaterGuide,
    CertificationLevel.acucTeachingAssistant,
    CertificationLevel.acucOpenWaterInstructor,
    CertificationLevel.acucAdvancedInstructor,
    CertificationLevel.acucInstructorTrainer,
    CertificationLevel.acucInstructorTrainerEvaluator,
  ];

  /// DAN issues first-aid and emergency credentials, not diver grades
  /// (issue #690). The provider track, then the teaching track.
  static const List<CertificationLevel> _danLadder = [
    CertificationLevel.danBls,
    CertificationLevel.danEmergencyOxygen,
    CertificationLevel.danDfaPro,
    CertificationLevel.danDemp,
    CertificationLevel.danInstructor,
    CertificationLevel.danInstructorTrainer,
  ];

  /// DAN's add-on provider courses. They replace the diving [specialties]
  /// so DAN never offers "Trimix".
  static const List<CertificationLevel> _danSpecialties = [
    CertificationLevel.danAdvancedOxygen,
    CertificationLevel.danNeurologicalAssessment,
    CertificationLevel.danMarineLifeInjuries,
  ];

  /// TDI's own progression (issue #3072), from tdisdi.com/tdi/get-certified:
  /// the Open Circuit depth/gas track, then the professional track. IANTD
  /// and PSAI are untouched and stay on [_techLadder] -- this is TDI's own
  /// structure only, not shared.
  static const List<CertificationLevel> _tdiLadder = [
    CertificationLevel.tdiNitroxDiver,
    CertificationLevel.tdiAdvancedNitroxDiver,
    CertificationLevel.tdiDecompressionProceduresDiver,
    CertificationLevel.tdiHelitroxDiver,
    CertificationLevel.tdiExtendedRangeDiver,
    CertificationLevel.tdiTrimixDiver,
    CertificationLevel.tdiAdvancedTrimixDiver,
    CertificationLevel.tdiTechnicalDivemaster,
    CertificationLevel.tdiInstructor,
    CertificationLevel.tdiInstructorTrainer,
  ];

  /// TDI's own specialties (issue #3072): Rebreather, Service and Overhead
  /// courses, plus the two Open Circuit courses that sit beside the depth
  /// progression rather than on it (Sidemount, Intro to Tech Diving) and the
  /// one professional grade that does not independently certify divers
  /// (Non-Diving Specialty Instructor). Replaces the shared [specialties]
  /// pool for TDI the same way DAN replaces it with its own.
  static const List<CertificationLevel> _tdiSpecialties = [
    CertificationLevel.tdiIntroToTechDiving,
    CertificationLevel.tdiSidemountDiver,
    CertificationLevel.tdiAirDiluentCcrDiver,
    CertificationLevel.tdiSemiClosedRebreatherDiver,
    CertificationLevel.tdiAirDiluentDecoCcrDiver,
    CertificationLevel.tdiHelitroxCcrDiver,
    CertificationLevel.tdiMixedGasCcrDiver,
    CertificationLevel.tdiAdvancedMixedGasCcrDiver,
    CertificationLevel.tdiNitroxGasBlender,
    CertificationLevel.tdiAdvancedGasBlender,
    CertificationLevel.tdiO2ServiceTechnician,
    CertificationLevel.tdiCavernDiver,
    CertificationLevel.tdiIntroToCaveDiver,
    CertificationLevel.tdiAdvancedWreckDiver,
    CertificationLevel.tdiFullCaveDiver,
    CertificationLevel.tdiRebreatherCavernDiver,
    CertificationLevel.tdiRebreatherIntroCaveDiver,
    CertificationLevel.tdiRebreatherFullCaveDiver,
    CertificationLevel.tdiDpvDiver,
    CertificationLevel.tdiMineDiver,
    CertificationLevel.tdiCaveSurveyingDiver,
    CertificationLevel.tdiStageCaveDiver,
    CertificationLevel.tdiDpvCaveDiver,
    CertificationLevel.tdiNonDivingSpecialtyInstructor,
  ];

  /// IART's own Open Circuit depth/gas progression (issue #3357), from the
  /// agency's own catalog at iart.de/kursfinder. Unlike TDI, IART has no
  /// unambiguous terminal professional credential to anchor on the ladder,
  /// so the professional track stays entirely in [_iartSpecialties].
  static const List<CertificationLevel> _iartLadder = [
    CertificationLevel.iartOpenWaterNitroxDiver,
    CertificationLevel.iartAdvancedNitroxDiver,
    CertificationLevel.iartRecreationalTrimix,
    CertificationLevel.iartExtendedRangeNormoxicTrimix,
  ];

  /// IART's own specialties (issue #3357): the Open Circuit side courses,
  /// Rebreather, Service, Overhead and the whole Professional track.
  /// Replaces the shared [specialties] pool for IART the same way TDI and
  /// DAN replace it with their own.
  static const List<CertificationLevel> _iartSpecialties = [
    CertificationLevel.iartSidemount,
    CertificationLevel.iartDecompression,
    CertificationLevel.iartDriftDiving,
    CertificationLevel.iartNightDiving,
    CertificationLevel.iartDrysuitDiving,
    CertificationLevel.iartRebreatherLevel1,
    CertificationLevel.iartRebreatherLevel2,
    CertificationLevel.iartRebreatherLevel3,
    CertificationLevel.iartRebreatherRescue,
    CertificationLevel.iartCavern,
    CertificationLevel.iartCaveIntroduce,
    CertificationLevel.iartFullCave,
    CertificationLevel.iartTechCave,
    CertificationLevel.iartCaveDpv,
    CertificationLevel.iartWreck,
    CertificationLevel.iartDpvScooter,
    CertificationLevel.iartGasBlender,
    CertificationLevel.iartIoc,
    CertificationLevel.iartItp,
    CertificationLevel.iartIe,
    CertificationLevel.iartIdc,
    CertificationLevel.iartDiveGuide,
  ];

  /// VDST's own ladder (issue #5735), from its DTSA-Ordnung and
  /// Prüferordnung (status 01.01.2026): the DTSA diver grades, then the
  /// teaching track. Before this, VDST borrowed [_cmasLadder]; the CMAS
  /// brevet each grade includes is now an additional credential instead
  /// (vdst_cmas_equivalents.dart).
  static const List<CertificationLevel> _vdstLadder = [
    CertificationLevel.vdstGrundtauchschein,
    CertificationLevel.vdstBasic,
    CertificationLevel.vdstDtsa1,
    CertificationLevel.vdstDtsa2,
    CertificationLevel.vdstDtsa3,
    CertificationLevel.vdstDtsa4,
    CertificationLevel.vdstAssistantInstructor,
    CertificationLevel.vdstTl1,
    CertificationLevel.vdstTl2,
    CertificationLevel.vdstTl3,
    CertificationLevel.vdstTl4,
  ];

  /// VDST's own specialties (issue #5735): the gas and tec courses, the
  /// rebreather courses, the specialty courses (AK/SK) and the instructor
  /// ratings of the Prüferordnung. The ratings are not rungs: a TL teaches
  /// them beside the TL track, not in place of a TL grade. Replaces the
  /// shared [specialties] pool for VDST the same way TDI and IART replace
  /// it with their own. Other VDST courses stay out; a diver adds them as a
  /// custom level.
  static const List<CertificationLevel> _vdstSpecialties = [
    CertificationLevel.vdstNitrox1,
    CertificationLevel.vdstNitrox2,
    CertificationLevel.vdstNitrox3,
    CertificationLevel.vdstTecBasic,
    CertificationLevel.vdstTrimix1,
    CertificationLevel.vdstTrimix2,
    CertificationLevel.vdstGasBlender1,
    CertificationLevel.vdstGasBlender2,
    CertificationLevel.vdstSidemount,
    CertificationLevel.vdstScrRec,
    CertificationLevel.vdstCcrBasic,
    CertificationLevel.vdstCcrRec,
    CertificationLevel.vdstCcrNormoxicTrimix,
    CertificationLevel.vdstCcrAdvancedTrimix,
    CertificationLevel.vdstOrientation,
    CertificationLevel.vdstDiveSafetyRescue,
    CertificationLevel.vdstNightDiving,
    CertificationLevel.vdstDrysuit,
    CertificationLevel.vdstCurrentDiving,
    CertificationLevel.vdstWreck,
    CertificationLevel.vdstCavern,
    CertificationLevel.vdstIceDiving,
    CertificationLevel.vdstScooter,
    CertificationLevel.vdstGroupLeading,
    CertificationLevel.vdstDeepDiving,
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
  ];

  /// Core progression ladder for an agency, in rank order. A null agency
  /// (possible on buddies) behaves like [CertificationAgency.other].
  static List<CertificationLevel> ladderFor(CertificationAgency? agency) =>
      switch (agency) {
        CertificationAgency.padi => _genericLadder,
        CertificationAgency.ssi => _ssiLadder,
        CertificationAgency.naui => _nauiLadder,
        CertificationAgency.sdi => _sdiLadder,
        CertificationAgency.raid => _raidLadder,
        CertificationAgency.tdi => _tdiLadder,
        CertificationAgency.iantd || CertificationAgency.psai => _techLadder,
        CertificationAgency.gue => _gueLadder,
        CertificationAgency.bsac => _bsacLadder,
        CertificationAgency.cmas => _cmasLadder,
        CertificationAgency.ffessm => _ffessmLadder,
        CertificationAgency.acuc => _acucLadder,
        CertificationAgency.dan => _danLadder,
        CertificationAgency.iart => _iartLadder,
        CertificationAgency.vdst => _vdstLadder,
        CertificationAgency.other || null => _genericLadder,
        final a => _borrowedLadder(a),
      };

  /// [level]'s rank on [agency]'s ladder: its index there, or -1 when it is
  /// not a rung.
  ///
  /// VDST borrowed [_cmasLadder] until it had its own (issue #5735), so a
  /// VDST card saved before holds a CMAS star level. Such a level ranks as
  /// the VDST rung it stood for ([_vdstRungOfLegacyCmasLevel]), so the old
  /// card keeps its place among the diver's and a buddy's cards.
  static int ladderRank(CertificationAgency? agency, CertificationLevel level) {
    final ladder = ladderFor(agency);
    final at = ladder.indexOf(level);
    if (at >= 0 || agency != CertificationAgency.vdst) return at;
    final rung = _vdstRungOfLegacyCmasLevel[level];
    return rung == null ? -1 : ladder.indexOf(rung);
  }

  /// The VDST rung each CMAS star level stood for on a VDST card saved
  /// while VDST borrowed [_cmasLadder] (issue #5735). Used for ranking only:
  /// the stored level is never rewritten.
  static const Map<CertificationLevel, CertificationLevel>
  _vdstRungOfLegacyCmasLevel = {
    CertificationLevel.cmas1StarDiver: CertificationLevel.vdstDtsa1,
    CertificationLevel.cmas2StarDiver: CertificationLevel.vdstDtsa2,
    CertificationLevel.cmas3StarDiver: CertificationLevel.vdstDtsa3,
    CertificationLevel.cmas4StarDiver: CertificationLevel.vdstDtsa4,
    CertificationLevel.cmas3StarDiverAssistantInstructor:
        CertificationLevel.vdstAssistantInstructor,
    CertificationLevel.cmas4StarDiverAssistantInstructor:
        CertificationLevel.vdstAssistantInstructor,
    CertificationLevel.cmas1StarInstructor: CertificationLevel.vdstTl1,
    CertificationLevel.cmas2StarInstructor: CertificationLevel.vdstTl2,
    CertificationLevel.cmas3StarInstructor: CertificationLevel.vdstTl3,
  };

  /// The ladder an agency without its own borrows from its groups (issue
  /// #1648): a CMAS federation takes the CMAS stars, a technical-only agency
  /// the tech ladder, anything else the recreational one.
  static List<CertificationLevel> _borrowedLadder(CertificationAgency agency) {
    final groups = agency.groups;
    if (groups.contains(AgencyGroup.cmas)) return _cmasLadder;
    if (groups.contains(AgencyGroup.technical) &&
        !groups.contains(AgencyGroup.recreational)) {
      return _techLadder;
    }
    return _genericLadder;
  }

  /// Specialties offered for [agency] that are not already on its ladder.
  /// Used to render the dropdown's "Specialties" group without repeating a
  /// level that the ladder already lists.
  static List<CertificationLevel> specialtiesFor(CertificationAgency? agency) {
    final ladder = ladderFor(agency);
    final pool = switch (agency) {
      CertificationAgency.ffessm => _ffessmSpecialties,
      CertificationAgency.dan => _danSpecialties,
      CertificationAgency.tdi => _tdiSpecialties,
      CertificationAgency.iart => _iartSpecialties,
      CertificationAgency.vdst => _vdstSpecialties,
      _ => specialties,
    };
    return pool.where((s) => !ladder.contains(s)).toList();
  }

  /// Full dropdown list for an agency: ladder, then specialties not already
  /// on the ladder, then [CertificationLevel.other] last. When [ensure] is
  /// provided and missing from the list (a stored value from another
  /// agency's catalog), it is inserted before `other` so existing data
  /// always renders.
  static List<CertificationLevel> levelsFor(
    CertificationAgency? agency, {
    CertificationLevel? ensure,
  }) {
    final result = [...ladderFor(agency), ...specialtiesFor(agency)];
    if (ensure != null &&
        ensure != CertificationLevel.other &&
        !result.contains(ensure)) {
      result.add(ensure);
    }
    result.add(CertificationLevel.other);
    return result;
  }
}
