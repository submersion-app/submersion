import 'dart:ui' show Color;

import 'package:submersion/core/constants/certification_enums.dart';

// The agency directory (issue #1648): each built-in agency's full name and
// the groups the agency picker files it under. Kept apart from the enum so
// certification_enums.dart stays under the 800-line limit. Names are proper
// nouns in their own language and are never translated.

/// A group of certification agencies, as the picker's chips offer them. An
/// agency can sit in several (IANTD is Recreational and Technical).
enum AgencyGroup { recreational, technical, cmas, otherAgencies, legacy }

/// The colour pair an agency without brand colours takes from its first
/// group, so the e-card gradient still has two colours.
({Color primary, Color secondary}) agencyGroupColors(Set<AgencyGroup> groups) {
  final first = AgencyGroup.values.firstWhere(
    groups.contains,
    orElse: () => AgencyGroup.otherAgencies,
  );
  return switch (first) {
    AgencyGroup.recreational => (
      primary: const Color(0xFF1565C0),
      secondary: const Color(0xFF42A5F5),
    ),
    AgencyGroup.technical => (
      primary: const Color(0xFF37474F),
      secondary: const Color(0xFF78909C),
    ),
    AgencyGroup.cmas => (
      primary: const Color(0xFF00695C),
      secondary: const Color(0xFF26A69A),
    ),
    AgencyGroup.otherAgencies => (
      primary: const Color(0xFF6A1B9A),
      secondary: const Color(0xFFAB47BC),
    ),
    AgencyGroup.legacy => (
      primary: const Color(0xFF5D4037),
      secondary: const Color(0xFF8D6E63),
    ),
  };
}

const _rec = {AgencyGroup.recreational};
const _tech = {AgencyGroup.technical};
const _recTech = {AgencyGroup.recreational, AgencyGroup.technical};
const _cmas = {AgencyGroup.cmas};
const _other = {AgencyGroup.otherAgencies};
const _legacy = {AgencyGroup.legacy};

typedef _Info = (String fullName, Set<AgencyGroup> groups);

const Map<CertificationAgency, _Info> _directory = {
  CertificationAgency.padi: (
    'Professional Association of Diving Instructors',
    _rec,
  ),
  CertificationAgency.ssi: ('Scuba Schools International', _rec),
  CertificationAgency.naui: (
    'National Association of Underwater Instructors',
    _rec,
  ),
  CertificationAgency.sdi: ('Scuba Diving International', _rec),
  CertificationAgency.tdi: ('Technical Diving International', _recTech),
  CertificationAgency.gue: ('Global Underwater Explorers', _tech),
  CertificationAgency.raid: ('RAID International', _recTech),
  CertificationAgency.bsac: ('British Sub-Aqua Club', _rec),
  CertificationAgency.cmas: (
    'Confédération Mondiale des Activités Subaquatiques',
    {AgencyGroup.recreational, AgencyGroup.cmas},
  ),
  CertificationAgency.iantd: (
    'International Association of Nitrox and Technical Divers',
    _recTech,
  ),
  CertificationAgency.psai: (
    'Professional Scuba Association International',
    _tech,
  ),
  CertificationAgency.ffessm: (
    "Fédération Française d'Études et de Sports Sous-Marins",
    _cmas,
  ),
  CertificationAgency.acuc: (
    'American Canadian Underwater Certifications',
    _rec,
  ),
  CertificationAgency.dan: ('Divers Alert Network', _other),
  CertificationAgency.iart: (
    'International Association of Rebreather Trainers',
    _tech,
  ),
  CertificationAgency.idea: (
    'International Diving Educators Association',
    _rec,
  ),
  CertificationAgency.sei: ('Scuba Educators International', _rec),
  CertificationAgency.snsi: ('Scuba and Nitrox Safety International', _rec),
  CertificationAgency.pss: ('Professional Scuba Schools', _recTech),
  CertificationAgency.nase: ('National Academy of Scuba Educators', _recTech),
  CertificationAgency.andi: ('American Nitrox Divers International', _tech),
  CertificationAgency.ise: ('InnerSpace Explorers', _tech),
  CertificationAgency.protec: (
    'Professional Technical and Recreational Diving',
    _tech,
  ),
  CertificationAgency.utd: ('Unified Team Diving', _tech),
  CertificationAgency.itda: ('International Technical Diving Agency', _tech),
  CertificationAgency.diwa: ('Diving Instructor World Association', _tech),
  CertificationAgency.tsa: ('Trimix Scuba Association', _tech),
  CertificationAgency.nacd: ('National Association for Cave Diving', _tech),
  CertificationAgency.nssCds: (
    'National Speleological Society Cave Diving Section',
    _tech,
  ),
  CertificationAgency.cdaa: ('Cave Divers Association of Australia', _tech),
  CertificationAgency.cdg: ('Cave Diving Group', _tech),
  CertificationAgency.scd: ('Swiss Cave Diving', _tech),
  CertificationAgency.vdht: ('Verband Deutscher Höhlentaucher', _tech),
  CertificationAgency.auf: ('Australian Underwater Federation', _cmas),
  CertificationAgency.befosFebras: (
    'CMAS Belgium (Royal Belgian Diving Federation)',
    _cmas,
  ),
  CertificationAgency.bnaua: (
    'Bulgarian National Association of Underwater Activity',
    _cmas,
  ),
  CertificationAgency.cbpds: (
    'Confederação Brasileira de Pesca e Desportos Subaquáticos',
    _cmas,
  ),
  CertificationAgency.cdp: ('Canadian Diving Program', _cmas),
  CertificationAgency.dsf: ('Dansk Sportsdykker Forbund', _cmas),
  CertificationAgency.faas: (
    'Federación Argentina de Actividades Subacuáticas',
    _cmas,
  ),
  CertificationAgency.fadas: (
    "Federació Andorrana d'Activitats Subaquàtiques",
    _cmas,
  ),
  CertificationAgency.fassas: (
    'Fédération Algérienne de Sauvetage, Secourisme et Activités '
        'Subaquatiques',
    _cmas,
  ),
  CertificationAgency.fcas: (
    'Federación Cubana de Actividades Subacuáticas',
    _cmas,
  ),
  CertificationAgency.fedas: (
    'Federación Española de Actividades Subacuáticas',
    _cmas,
  ),
  CertificationAgency.fedasub: (
    'Federación Ecuatoriana de Buceo y Actividades Subacuáticas',
    _cmas,
  ),
  CertificationAgency.fedecas: (
    'Federación Colombiana de Actividades Subacuáticas',
    _cmas,
  ),
  CertificationAgency.fedepasa: (
    'Federación Deportiva Peruana de Actividades Subacuáticas',
    _cmas,
  ),
  CertificationAgency.fvas: (
    'Federación Venezolana de Actividades Subacuáticas',
    _cmas,
  ),
  CertificationAgency.fipsas: (
    'Federazione Italiana Pesca Sportiva e Attività Subacquee',
    _cmas,
  ),
  CertificationAgency.fmas: (
    'Federación Mexicana de Actividades Subacuáticas',
    _cmas,
  ),
  CertificationAgency.frmpas: (
    'Fédération Royale Marocaine de Plongée et Activités Subaquatiques',
    _cmas,
  ),
  CertificationAgency.fpas: (
    'Federação Portuguesa de Actividades Subaquáticas',
    _cmas,
  ),
  CertificationAgency.fshzh: ('Albanian Diving Federation', _cmas),
  CertificationAgency.kdpCmas: ('Komisja Działalności Podwodnej PTTK', _cmas),
  CertificationAgency.nob: ('Nederlandse Onderwatersport Bond', _cmas),
  CertificationAgency.saa: ('Sub-Aqua Association', _cmas),
  CertificationAgency.susv: ('Schweizer Unterwasser-Sport-Verband', _cmas),
  CertificationAgency.tssf: ('Turkish Underwater Sports Federation', _cmas),
  CertificationAgency.tsvo: ('Tauchsportverband Österreichs', _cmas),
  CertificationAgency.vdst: ('Verband Deutscher Sporttaucher', _cmas),
  CertificationAgency.acdci: ('Associazione CMAS Diving Center Italia', _other),
  CertificationAgency.adip: ('Association des Instructeurs de Plongée', _other),
  CertificationAgency.anmp: (
    'Association Nationale des Moniteurs de Plongée',
    _other,
  ),
  CertificationAgency.ausi: ('Associated Underwater Scuba Instructors', _other),
  CertificationAgency.ddi: ('Disabled Divers International', _other),
  CertificationAgency.esa: ('Eco Scuba Agency', _other),
  CertificationAgency.fias: ('Federazione Italiana Attività Subacquee', _other),
  CertificationAgency.hsa: ('Handicapped Scuba Association', _other),
  CertificationAgency.iac: ('International Aquanautic Club', _other),
  CertificationAgency.iahd: (
    'International Association for Handicapped Divers',
    _other,
  ),
  CertificationAgency.idda: (
    'International Discovery Divers Association',
    _other,
  ),
  CertificationAgency.ssac: ('Scottish Sub Aqua Club', _other),
  CertificationAgency.nasds: (
    'National Association of Scuba Diving Schools',
    _legacy,
  ),
  CertificationAgency.ymcaScuba: ('YMCA SCUBA Program', _legacy),
  CertificationAgency.dsat: ('Diving Science and Technology', _legacy),
  CertificationAgency.pdic: (
    'Professional Diving Instructors Corporation',
    _legacy,
  ),
};

/// Directory facts about a built-in agency.
extension CertificationAgencyDirectory on CertificationAgency {
  /// The agency's full name in its own language, or empty for
  /// [CertificationAgency.other].
  String get fullName => _directory[this]?.$1 ?? '';

  /// The groups the picker files this agency under; empty for
  /// [CertificationAgency.other].
  Set<AgencyGroup> get groups => _directory[this]?.$2 ?? const {};
}
