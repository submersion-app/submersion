import 'dart:ui' show Color, Size;

import 'package:submersion/core/constants/certification_agency_directory.dart';

// The certification enums, split out of enums.dart (which re-exports them)
// to keep that file under the 800-line limit (issue #690).

/// Certification agencies
enum CertificationAgency {
  padi('PADI'),
  ssi('SSI'),
  naui('NAUI'),
  sdi('SDI'),
  tdi('TDI'),
  gue('GUE'),
  raid('RAID'),
  bsac('BSAC'),
  cmas('CMAS'),
  iantd('IANTD'),
  psai('PSAI'),
  ffessm('FFESSM'),
  // American Canadian Underwater Certifications and Divers Alert Network
  // (issue #690). Brand names, never translated.
  acuc('ACUC'),
  dan('DAN'),
  // IART, International Association of Rebreather Trainers (issue #3357).
  iart('IART'),
  // Issue #1648: the expanded list. Full names and groups live in
  // certification_agency_directory.dart. Recreational:
  idea('IDEA'),
  sei('SEI'),
  snsi('SNSI'),
  pss('PSS'),
  nase('NASE'),
  // Technical and cave:
  andi('ANDI'),
  ise('ISE'),
  protec('ProTec'),
  utd('UTD'),
  itda('ITDA'),
  diwa('DIWA'),
  tsa('TSA'),
  nacd('NACD'),
  nssCds('NSS-CDS'),
  cdaa('CDAA'),
  cdg('CDG'),
  scd('SCD'),
  vdht('VDHT'),
  // CMAS member federations:
  auf('AUF'),
  befosFebras('BEFOS-FEBRAS'),
  bnaua('BNAUA'),
  cbpds('CBPDS'),
  cdp('CDP'),
  dsf('DSF'),
  faas('FAAS'),
  fadas('FADAS'),
  fassas('FASSAS'),
  fcas('FCAS'),
  fedas('FEDAS'),
  fedasub('FEDASUB'),
  fedecas('FEDECAS'),
  fedepasa('FEDEPASA'),
  fvas('FVAS'),
  fipsas('FIPSAS'),
  fmas('FMAS'),
  frmpas('FRMPAS'),
  fpas('FPAS'),
  fshzh('FSHZH'),
  kdpCmas('KDP/CMAS'),
  nob('NOB'),
  saa('SAA'),
  susv('SUSV'),
  tssf('TSSF'),
  tsvo('TSVÖ'),
  vdst('VDST'),
  // Other agencies, adaptive diving included:
  acdci('ACDCI'),
  adip('ADIP'),
  anmp('ANMP'),
  ausi('AUSI'),
  ddi('DDI'),
  esa('ESA'),
  fias('FIAS'),
  hsa('HSA'),
  iac('IAC'),
  iahd('IAHD'),
  idda('IDDA'),
  ssac('SSAC'),
  // Legacy:
  nasds('NASDS'),
  ymcaScuba('YMCA SCUBA'),
  dsat('DSAT'),
  pdic('PDIC'),
  other('Other');

  final String displayName;
  const CertificationAgency(this.displayName);

  /// The built-in whose enum name is [id], or null for a custom agency id,
  /// an unknown slug or null. Stored ids are enum names (issue #690).
  static CertificationAgency? fromId(String? id) {
    if (id == null) return null;
    for (final a in values) {
      if (a.name == id) return a;
    }
    return null;
  }

  /// The bundled logo for this agency (issues #5349 and #1648), or null for
  /// [other] and the agencies that publish no usable logo. Every file is a
  /// full-colour mark made to sit on white.
  String? get logoAsset =>
      hasLogo ? 'assets/certification_agencies/$name.png' : null;

  /// True when a logo file ships for this agency.
  bool get hasLogo => logoSize != null;

  /// The pixel size of [logoAsset], or null when there is none. Known before the
  /// image decodes, so a logo's slot can hold its final shape and nothing
  /// beside it shifts when it arrives. A test checks each against its file.
  Size? get logoSize => switch (this) {
    CertificationAgency.padi => const Size(512, 170),
    CertificationAgency.ssi => const Size(320, 171),
    CertificationAgency.naui => const Size(320, 73),
    CertificationAgency.sdi => const Size(512, 213),
    CertificationAgency.tdi => const Size(512, 219),
    CertificationAgency.gue => const Size(512, 162),
    CertificationAgency.raid => const Size(243, 65),
    CertificationAgency.bsac => const Size(512, 313),
    CertificationAgency.cmas => const Size(512, 197),
    CertificationAgency.iantd => const Size(512, 479),
    CertificationAgency.psai => const Size(360, 337),
    CertificationAgency.ffessm => const Size(512, 445),
    CertificationAgency.acuc => const Size(397, 171),
    CertificationAgency.dan => const Size(512, 107),
    CertificationAgency.iart => const Size(302, 216),
    // Issue #1648; see docs/design/findings/2026-12-05-agency-logo-sources.md.
    CertificationAgency.idea => const Size(312, 512),
    CertificationAgency.sei => const Size(512, 200),
    CertificationAgency.snsi => const Size(210, 62),
    CertificationAgency.pss => const Size(200, 200),
    CertificationAgency.nase => const Size(198, 198),
    CertificationAgency.andi => const Size(456, 112),
    CertificationAgency.ise => const Size(445, 436),
    CertificationAgency.utd => const Size(512, 204),
    CertificationAgency.nacd => const Size(512, 338),
    CertificationAgency.nssCds => const Size(421, 79),
    CertificationAgency.cdg => const Size(417, 512),
    CertificationAgency.scd => const Size(512, 512),
    CertificationAgency.vdht => const Size(512, 317),
    CertificationAgency.auf => const Size(512, 485),
    CertificationAgency.befosFebras => const Size(352, 512),
    CertificationAgency.bnaua => const Size(442, 261),
    CertificationAgency.cbpds => const Size(511, 512),
    CertificationAgency.dsf => const Size(512, 492),
    CertificationAgency.faas => const Size(512, 197),
    CertificationAgency.fedas => const Size(512, 468),
    CertificationAgency.fedepasa => const Size(512, 161),
    CertificationAgency.fipsas => const Size(512, 511),
    CertificationAgency.fmas => const Size(452, 344),
    CertificationAgency.frmpas => const Size(420, 512),
    CertificationAgency.fpas => const Size(512, 497),
    CertificationAgency.kdpCmas => const Size(301, 512),
    CertificationAgency.nob => const Size(355, 512),
    CertificationAgency.saa => const Size(510, 512),
    CertificationAgency.susv => const Size(173, 246),
    CertificationAgency.tssf => const Size(512, 512),
    CertificationAgency.tsvo => const Size(512, 122),
    CertificationAgency.vdst => const Size(392, 512),
    CertificationAgency.anmp => const Size(278, 130),
    CertificationAgency.esa => const Size(512, 168),
    CertificationAgency.fias => const Size(512, 173),
    CertificationAgency.iac => const Size(512, 297),
    CertificationAgency.iahd => const Size(283, 69),
    CertificationAgency.idda => const Size(211, 64),
    CertificationAgency.ssac => const Size(291, 86),
    _ => null,
  };

  /// Primary brand color for this agency
  Color get primaryColor => switch (this) {
    CertificationAgency.padi => const Color(0xFF004990),
    CertificationAgency.ssi => const Color(0xFF1a237e),
    CertificationAgency.naui => const Color(0xFF1b5e20),
    CertificationAgency.sdi => const Color(0xFF0d47a1),
    CertificationAgency.tdi => const Color(0xFF4a148c),
    CertificationAgency.gue => const Color(0xFF424242),
    CertificationAgency.raid => const Color(0xFFb71c1c),
    CertificationAgency.bsac => const Color(0xFF1565c0),
    CertificationAgency.cmas => const Color(0xFF00695c),
    CertificationAgency.iantd => const Color(0xFF283593),
    CertificationAgency.psai => const Color(0xFF2e7d32),
    CertificationAgency.ffessm => const Color(0xFF00529b),
    CertificationAgency.acuc => const Color(0xFF0D3B7A),
    CertificationAgency.dan => const Color(0xFF9E1B32),
    CertificationAgency.iart => const Color(0xFF006064),
    CertificationAgency.other => const Color(0xFF00838f),
    _ => agencyGroupColors(groups).primary,
  };

  /// Secondary brand color for gradient effects
  Color get secondaryColor => switch (this) {
    CertificationAgency.padi => const Color(0xFF0066CC),
    CertificationAgency.ssi => const Color(0xFF42a5f5),
    CertificationAgency.naui => const Color(0xFF43a047),
    CertificationAgency.sdi => const Color(0xFF1976d2),
    CertificationAgency.tdi => const Color(0xFF7b1fa2),
    CertificationAgency.gue => const Color(0xFF757575),
    CertificationAgency.raid => const Color(0xFFe53935),
    CertificationAgency.bsac => const Color(0xFF42a5f5),
    CertificationAgency.cmas => const Color(0xFF26a69a),
    CertificationAgency.iantd => const Color(0xFF5c6bc0),
    CertificationAgency.psai => const Color(0xFF66bb6a),
    CertificationAgency.ffessm => const Color(0xFF1e88e5),
    CertificationAgency.acuc => const Color(0xFF2E6BC4),
    CertificationAgency.dan => const Color(0xFFD23C52),
    CertificationAgency.iart => const Color(0xFF00ACC1),
    CertificationAgency.other => const Color(0xFF26c6da),
    _ => agencyGroupColors(groups).secondary,
  };
}

/// Common certification levels
/// A certification a diver holds. Presented in the UI as "Certification" --
/// the values are course and rating names (Open Water, Nitrox, Tech 1), not
/// a level scale, and the UI groups them into progression vs specialties via
/// CertificationLevelCatalog.
///
/// The type keeps the historical `Level` name deliberately: values are
/// persisted as enum-name text and round-trip through UDDF import/export and
/// the sync field maps, so renaming buys nothing a user can see.
enum CertificationLevel {
  openWater('Open Water'),
  advancedOpenWater('Advanced Open Water'),
  rescue('Rescue Diver'),
  diveGuide('Dive Guide'),
  diveMaster('Divemaster'),
  instructor('Instructor'),
  masterInstructor('Master Instructor'),
  courseDirector('Course Director'),
  nitrox('Nitrox'),
  advancedNitrox('Advanced Nitrox'),
  decompression('Decompression'),
  trimix('Trimix'),
  cavern('Cavern'),
  cave('Cave'),
  wreck('Wreck'),
  sidemount('Sidemount'),
  rebreather('Rebreather'),
  techDiver('Tech Diver'),
  // Agency-agnostic safety credentials. These genuinely expire on a date
  // (typically 24 months) and are the prerequisite that lapses first for
  // rescue and professional ratings, so certification currency needs them
  // as first-class values rather than folding them into `other`.
  firstAid('First Aid / CPR'),
  oxygenProvider('Emergency Oxygen Provider'),
  // Generic ladder additions (issue #546)
  masterDiver('Master Diver'),
  assistantInstructor('Assistant Instructor'),
  // Technical ladder additions
  extendedRange('Extended Range'),
  advancedTrimix('Advanced Trimix'),
  // CMAS star grades
  cmas1StarDiver('1★ Diver'),
  cmas2StarDiver('2★ Diver'),
  cmas3StarDiver('3★ Diver'),
  cmas4StarDiver('4★ Diver'),
  cmas3StarDiverAssistantInstructor('3★ Diver - Assistant Instructor'),
  cmas4StarDiverAssistantInstructor('4★ Diver - Assistant Instructor'),
  cmas1StarInstructor('1★ Instructor'),
  cmas2StarInstructor('2★ Instructor'),
  cmas3StarInstructor('3★ Instructor'),
  // BSAC grades
  bsacOceanDiver('Ocean Diver'),
  bsacSportsDiver('Sports Diver'),
  bsacDiveLeader('Dive Leader'),
  bsacAdvancedDiver('Advanced Diver'),
  bsacFirstClassDiver('First Class Diver'),
  bsacOpenWaterInstructor('Open Water Instructor'),
  bsacAdvancedInstructor('Advanced Instructor'),
  bsacNationalInstructor('National Instructor'),
  // GUE ratings
  gueFundamentals('Fundamentals'),
  gueRec1('Rec 1'),
  gueRec2('Rec 2'),
  gueRec3('Rec 3'),
  gueTech1('Tech 1'),
  gueTech2('Tech 2'),
  gueCave1('Cave 1'),
  gueCave2('Cave 2'),
  gueDpv('DPV'),
  // FFESSM — Fédération française d'études et de sports sous-marins (issue #690).
  // French brevets are proper nouns, kept untranslated like the CMAS/BSAC/GUE
  // ratings above. This is the scuba cursus of the FFESSM Manuel de Formation
  // Technique (août 2023): youth track, modular PE/PA aptitudes, Niveaux,
  // E-grade teaching ladder, Tek (mixed gas / rebreather), safety and a few
  // technical qualifications. A diver routinely holds an aptitude or a Tek
  // brevet without the "matching" Niveau (e.g. N1 + PA-20 + PE-40), so those
  // are first-class values in the specialties group, not ladder rungs.
  // Youth cursus (Plongée Jeunes)
  ffessmPlongeurBronze('Plongeur de Bronze'),
  ffessmPlongeurArgent('Plongeur d\'Argent'),
  ffessmPlongeurOr('Plongeur d\'Or'),
  // Niveaux (N4 and N5 also belong to the cadre cursus)
  ffessmN1('N1 - Plongeur Niveau 1 (PE20)'),
  ffessmN2('N2 - Plongeur Niveau 2 (PA20, PE40)'),
  ffessmN3('N3 - Plongeur Niveau 3 (PA60)'),
  ffessmN4('N4 - Guide de Palanquée'),
  ffessmN5('N5 - Directeur de Plongée'),
  // Teaching ladder
  ffessmInitiateur('E1 - Initiateur'),
  ffessmE2('E2 - Encadrant'),
  ffessmMf1('MF1 - Moniteur Fédéral 1er degré (E3)'),
  ffessmMf2('MF2 - Moniteur Fédéral 2e degré (E4)'),
  // Modular aptitudes — PE = Plongeur Encadré (supervised), PA = Plongeur
  // Autonome (autonomous). PE-20 is N1 and PA-60 is N3, so those two are not
  // separately issued. The six below are (MFT Généralités p.3).
  ffessmPe12('PE12 - Plongeur encadré 12 m'),
  ffessmPe40('PE40 - Plongeur encadré 40 m'),
  ffessmPe60('PE60 - Plongeur encadré 60 m'),
  ffessmPa12('PA12 - Plongeur autonome 12 m'),
  ffessmPa20('PA20 - Plongeur autonome 20 m'),
  ffessmPa40('PA40 - Plongeur autonome 40 m'),
  // Tek — nitrox, trimix, rebreather. FFESSM names its own.
  ffessmNitrox('Plongeur Nitrox'),
  ffessmNitroxConfirme('Plongeur Nitrox confirmé'),
  ffessmMoniteurNitroxConfirme('Moniteur Nitrox confirmé'),
  ffessmTrimixElementaire('Plongeur Trimix élémentaire'),
  ffessmTrimix('Plongeur Trimix'),
  ffessmMoniteurTrimix('Moniteur Trimix'),
  ffessmRecycleurScr('SCR - Plongeur recycleur circuit semi-fermé'),
  ffessmRecycleurCcr('CCR - Plongeur recycleur circuit fermé'),
  ffessmMoniteurRecycleurCcr('CCR - Moniteur recycleur circuit fermé'),
  // Safety
  ffessmRifap('RIFAP - RIFA Plongée'),
  ffessmAnteor('ANTEOR'),
  // Technical qualifications
  ffessmVetementEtanche('Qualification Vêtement étanche'),
  ffessmSidemount('Sidemount de loisir'),
  ffessmTiv('TIV - Technicien d\'Inspection Visuelle'),
  ffessmFormateurTiv('Formateur de TIV'),
  // Scuba-diving activity commissions (biology, cave, underwater imaging).
  // Non-scuba disciplines (apnea, finswimming, hockey, spearfishing...) stay
  // out — see #690.
  ffessmBio1('PB1 - Plongeur Bio Niveau 1'),
  ffessmBio2('PB2 - Plongeur Bio Niveau 2'),
  ffessmFormateurBio1('FB1 - Formateur Bio Niveau 1'),
  ffessmFormateurBio2('FB2 - Formateur Bio Niveau 2'),
  ffessmFormateurBio3('FB3 - Formateur Bio Niveau 3'),
  ffessmSouterrain1('PS1 - Plongeur Souterrain Niveau 1'),
  ffessmSouterrain2('PS2 - Plongeur Souterrain Niveau 2'),
  ffessmSouterrain3('PS3 - Plongeur Souterrain Niveau 3'),
  ffessmPhoto1('Photographe sous-marin Niveau 1'),
  ffessmPhoto2('Photographe sous-marin Niveau 2'),
  ffessmPhoto3('Photographe sous-marin Niveau 3'),
  ffessmVideo1('Vidéaste sous-marin Niveau 1'),
  ffessmVideo2('Vidéaste sous-marin Niveau 2'),
  ffessmVideo3('Vidéaste sous-marin Niveau 3'),
  // ACUC, American Canadian Underwater Certifications (issue #690). Proper
  // names, kept untranslated like the BSAC, GUE and FFESSM ratings.
  acucScubaDiver('Scuba Diver'),
  acucAdvancedDiver('Advanced Diver'),
  acucRescueLeader('Rescue Leader'),
  acucUnderwaterGuide('Underwater Guide'),
  acucTeachingAssistant('Teaching Assistant'),
  acucOpenWaterInstructor('Open Water Instructor'),
  acucAdvancedInstructor('Advanced Instructor'),
  acucInstructorTrainer('Instructor Trainer'),
  acucInstructorTrainerEvaluator('Instructor Trainer Evaluator'),
  // DAN, Divers Alert Network (issue #690). First-aid and emergency
  // credentials, not diver grades.
  danBls('Basic Life Support: CPR and First Aid'),
  danEmergencyOxygen('Emergency Oxygen for Scuba Diving Injuries'),
  danDfaPro('Diving First Aid for Professional Divers'),
  danDemp('Diving Emergency Management Provider'),
  danInstructor('DAN Instructor'),
  danInstructorTrainer('DAN Instructor Trainer'),
  danAdvancedOxygen('Advanced Oxygen Provider'),
  danNeurologicalAssessment('On-Site Neurological Assessment'),
  danMarineLifeInjuries('First Aid for Hazardous Marine Life Injuries'),
  // TDI, Technical Diving International (issue #3072). Proper course names
  // from tdisdi.com/tdi/get-certified, kept untranslated like the other
  // agencies' own grade names. IANTD and PSAI stay on the shared generic
  // tech ladder; this is TDI's own structure only.
  // Open Circuit
  tdiNitroxDiver('Nitrox Diver'),
  tdiSidemountDiver('Sidemount Diver'),
  tdiIntroToTechDiving('Intro to Tech Diving'),
  tdiAdvancedNitroxDiver('Advanced Nitrox Diver'),
  tdiDecompressionProceduresDiver('Decompression Procedures Diver'),
  tdiHelitroxDiver('Helitrox Diver'),
  tdiExtendedRangeDiver('Extended Range Diver'),
  tdiTrimixDiver('Trimix Diver'),
  tdiAdvancedTrimixDiver('Advanced Trimix Diver'),
  // Rebreather
  tdiAirDiluentCcrDiver('Air Diluent CCR Diver'),
  tdiSemiClosedRebreatherDiver('Semi Closed Rebreather Diver'),
  tdiAirDiluentDecoCcrDiver('Air Diluent Deco CCR Diver'),
  tdiHelitroxCcrDiver('Helitrox CCR Diver'),
  tdiMixedGasCcrDiver('Mixed Gas CCR Diver'),
  tdiAdvancedMixedGasCcrDiver('Advanced Mixed Gas CCR Diver'),
  // Service
  tdiNitroxGasBlender('Nitrox Gas Blender'),
  tdiAdvancedGasBlender('Advanced Gas Blender'),
  tdiO2ServiceTechnician('O2 Service Technician'),
  // Overhead
  tdiCavernDiver('Cavern Diver'),
  tdiIntroToCaveDiver('Intro to Cave Diver'),
  tdiAdvancedWreckDiver('Advanced Wreck Diver'),
  tdiFullCaveDiver('Full Cave Diver'),
  tdiRebreatherCavernDiver('Rebreather Cavern Diver'),
  tdiRebreatherIntroCaveDiver('Rebreather Intro Cave Diver'),
  tdiRebreatherFullCaveDiver('Rebreather Full Cave Diver'),
  tdiDpvDiver('DPV Diver'),
  tdiMineDiver('Mine Diver'),
  tdiCaveSurveyingDiver('Cave Surveying Diver'),
  tdiStageCaveDiver('Stage Cave Diver'),
  tdiDpvCaveDiver('DPV Cave Diver'),
  // Professional
  tdiTechnicalDivemaster('Technical Divemaster'),
  tdiNonDivingSpecialtyInstructor('Non-Diving Specialty Instructor'),
  tdiInstructor('TDI Instructor'),
  tdiInstructorTrainer('TDI Instructor Trainer'),
  // IART, International Association of Rebreather Trainers (issue #3357).
  // Course names from the agency's own catalog (iart.de/kursfinder), kept
  // untranslated like the TDI/BSAC/GUE/ACUC/DAN proper nouns above.
  // Open Circuit
  iartOpenWaterNitroxDiver('Open Water Nitrox Diver'),
  iartAdvancedNitroxDiver('Advanced Nitrox Diver'),
  iartRecreationalTrimix('Recreational Trimix'),
  iartExtendedRangeNormoxicTrimix('Extended Range Normoxic Trimix'),
  iartSidemount('Sidemount'),
  iartDecompression('Decompression'),
  iartDriftDiving('Drift Diving'),
  iartNightDiving('Night Diving'),
  iartDrysuitDiving('Drysuit Diving'),
  // Rebreather. iartRebreatherRescue is a mandatory add-on to all rebreather
  // beginner courses, distinct from the open-water-only generic `rescue`.
  iartRebreatherLevel1('Rebreather Level 1'),
  iartRebreatherLevel2('Rebreather Level 2'),
  iartRebreatherLevel3('Rebreather Level 3'),
  iartRebreatherRescue('Rescue'),
  // Overhead (Caves - Mines)
  iartCavern('Cavern'),
  iartCaveIntroduce('Introduce'),
  iartFullCave('Full Cave'),
  iartTechCave('Tech Cave'),
  iartCaveDpv('Cave/DPV'),
  iartWreck('Wreck'),
  iartDpvScooter('DPV/Scooter'),
  // Service
  iartGasBlender('Gas Blender'),
  // Professional. The four instructor-track steps below are training-
  // program stages, not a named terminal "IART Instructor" rating, so none
  // is flagged on isInstructorLevel.
  iartIoc('IOC'),
  iartItp('ITP'),
  iartIe('IE'),
  iartIdc('IDC'),
  iartDiveGuide('Dive Guide'),
  // VDST, Verband Deutscher Sporttaucher (issue #5735). VDST's own names from
  // its DTSA, Spezialkurs and Prüfer rulebooks (status 01.01.2026), kept
  // untranslated. Cards print the older DTSA name and the GDL name; the
  // display name is the GDL one, VDST's international name since 2021. Its
  // star grades read "GDL 2★ ..." like the CMAS levels, not the rulebooks'
  // "GDL**". The CMAS brevet each grade includes is in
  // vdst_cmas_equivalents.dart.
  // Diver grades and the teaching track (the ladder)
  vdstGrundtauchschein('GDL Pool Diver'),
  vdstBasic('GDL Basic Diver'),
  vdstDtsa1('GDL 1★ Sports Diver'),
  vdstDtsa2('GDL 2★ Advanced Sports Diver'),
  vdstDtsa3('GDL 3★ Dive Leader'),
  vdstDtsa4('GDL 4★ Experienced Diver'),
  vdstAssistantInstructor('GDL Assistant Instructor'),
  vdstTl1('GDL 1★ Instructor'),
  vdstTl2('GDL 2★ Instructor'),
  vdstTl3('GDL Instructor Trainer'),
  vdstTl4('GDL Course Director'),
  // Gas and tec
  vdstNitrox1('GDL Basic Nitrox Diver'),
  vdstNitrox2('GDL Advanced Nitrox Diver'),
  vdstNitrox3('GDL Accelerated Decompression Diver'),
  vdstTecBasic('GDL Technical Skills Diver'),
  vdstTrimix1('GDL Trimix Diver'),
  vdstTrimix2('GDL Advanced Trimix Diver'),
  vdstGasBlender1('GDL 1★ Gas Blender'),
  vdstGasBlender2('GDL 2★ Gas Blender'),
  vdstSidemount('GDL 1★ Sidemount Diver'),
  // Rebreather
  vdstScrRec('GDL SCR REC Diver'),
  vdstCcrBasic('GDL CCR Basic Diver'),
  vdstCcrRec('GDL CCR REC Diver'),
  vdstCcrNormoxicTrimix('GDL CCR Normoxic Trimix Diver'),
  vdstCcrAdvancedTrimix('GDL CCR Advanced Trimix Diver'),
  // Specialty courses (AK/SK)
  vdstOrientation('GDL Navigation Diver'),
  vdstDiveSafetyRescue('GDL Safety & Rescue Diver'),
  vdstNightDiving('GDL Night Diver'),
  vdstDrysuit('GDL Dry Suit Diver'),
  vdstCurrentDiving('GDL Seawater Drift Diver'),
  vdstWreck('GDL Wreck Diver'),
  vdstCavern('GDL Cavern Diver'),
  vdstIceDiving('GDL Ice Diver'),
  vdstScooter('GDL DPV Scooter Diver'),
  vdstGroupLeading('GDL Dive Group Leader'),
  vdstDeepDiving('GDL Deep Diver'),
  // Instructor ratings (Prüferordnung): taught beside the TL track, not rungs
  vdstChildrenDivingInstructor('GDL Children Diving Instructor'),
  vdstSndInstructor('GDL SND Instructor'),
  vdstSidemountInstructor('GDL Sidemount Instructor'),
  vdstBasicNitroxInstructor('GDL Basic Nitrox Instructor'),
  vdstAdvancedNitroxInstructor('GDL Advanced Nitrox Instructor'),
  vdstNitroxInstructorTrainer('GDL Nitrox Instructor Trainer'),
  vdstNormoxicTrimixInstructor('GDL Normoxic Trimix Instructor'),
  vdstTrimixInstructor('GDL Trimix Instructor'),
  vdstTrimixInstructorTrainer('GDL Trimix Instructor Trainer'),
  vdstScrRecInstructor('GDL SCR REC Instructor'),
  vdstCcrRecInstructor('GDL CCR REC Instructor'),
  vdstCcrNormoxicTrimixInstructor('GDL CCR Normoxic Trimix Instructor'),
  vdstCcrAdvancedTrimixInstructor('GDL CCR Advanced Trimix Instructor'),
  vdstScrRecInstructorTrainer('GDL SCR REC Instructor Trainer'),
  vdstCcrRecInstructorTrainer('GDL CCR REC Instructor Trainer'),
  vdstCcrNormoxicTrimixInstructorTrainer(
    'GDL CCR Normoxic Trimix Instructor Trainer',
  ),
  vdstCcrAdvancedTrimixInstructorTrainer(
    'GDL CCR Advanced Trimix Instructor Trainer',
  ),
  vdstMedicalInstructor('GDL Medical Instructor'),
  vdstPhotoInstructor1('GDL 1★ Photo Instructor'),
  vdstPhotoInstructor2('GDL 2★ Photo Instructor'),
  vdstPhotoInstructor3('GDL 3★ Photo Instructor'),
  vdstVideoInstructor1('GDL 1★ Video Instructor'),
  vdstVideoInstructor2('GDL 2★ Video Instructor'),
  vdstVideoInstructor3('GDL 3★ Video Instructor'),
  vdstEnvironmentalInstructor1('GDL 1★ Environmental Instructor'),
  vdstEnvironmentalInstructor2('GDL 2★ Environmental Instructor'),
  other('Other');

  final String displayName;
  const CertificationLevel(this.displayName);

  /// The built-in whose enum name is [id], or null (issue #690).
  static CertificationLevel? fromId(String? id) {
    if (id == null) return null;
    for (final l in values) {
      if (l.name == id) return l;
    }
    return null;
  }

  /// Grades that can independently certify students — drives the
  /// instructor picker (spec 2026-08-08 buddy-professional-roles-fold).
  /// Assistant-instructor grades are deliberately excluded.
  bool get isInstructorLevel => switch (this) {
    CertificationLevel.instructor ||
    CertificationLevel.masterInstructor ||
    CertificationLevel.courseDirector ||
    CertificationLevel.cmas1StarInstructor ||
    CertificationLevel.cmas2StarInstructor ||
    CertificationLevel.cmas3StarInstructor ||
    CertificationLevel.bsacOpenWaterInstructor ||
    CertificationLevel.bsacAdvancedInstructor ||
    CertificationLevel.bsacNationalInstructor ||
    CertificationLevel.acucOpenWaterInstructor ||
    CertificationLevel.acucAdvancedInstructor ||
    CertificationLevel.acucInstructorTrainer ||
    CertificationLevel.acucInstructorTrainerEvaluator ||
    CertificationLevel.danInstructor ||
    CertificationLevel.danInstructorTrainer ||
    CertificationLevel.ffessmMf1 ||
    CertificationLevel.ffessmMf2 ||
    CertificationLevel.tdiInstructor ||
    CertificationLevel.tdiInstructorTrainer ||
    CertificationLevel.vdstTl1 ||
    CertificationLevel.vdstTl2 ||
    CertificationLevel.vdstTl3 ||
    CertificationLevel.vdstTl4 ||
    // VDST instructor ratings (Prüferordnung), each a licence to teach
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
    CertificationLevel.vdstEnvironmentalInstructor2 => true,
    _ => false,
  };

  /// Leadership and teaching ratings: dive guide, divemaster, assistant
  /// instructor, every instructor grade and up (issue #730). A superset of
  /// [isInstructorLevel]. Drives the separate "`<agency>` Professional"
  /// section when certifications are grouped by agency. A course aimed at
  /// professionals (DAN's first aid for professional divers) is not a
  /// professional rating, and neither are rescue or leader-named diver
  /// grades that do not qualify the holder to lead or teach others.
  bool get isProfessionalLevel =>
      isInstructorLevel ||
      switch (this) {
        CertificationLevel.diveGuide ||
        CertificationLevel.diveMaster ||
        CertificationLevel.assistantInstructor ||
        CertificationLevel.cmas3StarDiverAssistantInstructor ||
        CertificationLevel.cmas4StarDiverAssistantInstructor ||
        CertificationLevel.ffessmN4 ||
        CertificationLevel.ffessmN5 ||
        CertificationLevel.ffessmInitiateur ||
        CertificationLevel.ffessmE2 ||
        CertificationLevel.ffessmMoniteurNitroxConfirme ||
        CertificationLevel.ffessmMoniteurTrimix ||
        CertificationLevel.ffessmMoniteurRecycleurCcr ||
        CertificationLevel.ffessmFormateurTiv ||
        CertificationLevel.ffessmFormateurBio1 ||
        CertificationLevel.ffessmFormateurBio2 ||
        CertificationLevel.ffessmFormateurBio3 ||
        CertificationLevel.acucUnderwaterGuide ||
        CertificationLevel.acucTeachingAssistant ||
        CertificationLevel.tdiTechnicalDivemaster ||
        CertificationLevel.tdiNonDivingSpecialtyInstructor ||
        CertificationLevel.iartIoc ||
        CertificationLevel.iartItp ||
        CertificationLevel.iartIe ||
        CertificationLevel.iartIdc ||
        CertificationLevel.iartDiveGuide ||
        CertificationLevel.vdstDtsa3 ||
        CertificationLevel.vdstDtsa4 ||
        CertificationLevel.vdstAssistantInstructor => true,
        _ => false,
      };
}
