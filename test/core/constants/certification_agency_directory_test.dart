import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';

/// The expanded agency list and its groups (issue #1648).
void main() {
  test('every agency but other has a full name and a group', () {
    for (final a in CertificationAgency.values) {
      if (a == CertificationAgency.other) continue;
      expect(a.fullName, isNotEmpty, reason: a.name);
      expect(a.groups, isNotEmpty, reason: a.name);
    }
  });

  test('other has no full name and no group', () {
    expect(CertificationAgency.other.fullName, isEmpty);
    expect(CertificationAgency.other.groups, isEmpty);
  });

  test('existing ids keep their names and order', () {
    expect(CertificationAgency.values.take(15).map((a) => a.name), [
      'padi',
      'ssi',
      'naui',
      'sdi',
      'tdi',
      'gue',
      'raid',
      'bsac',
      'cmas',
      'iantd',
      'psai',
      'ffessm',
      'acuc',
      'dan',
      'iart',
    ]);
    expect(CertificationAgency.values.last, CertificationAgency.other);
  });

  test('issue examples carry their groups', () {
    expect(CertificationAgency.iantd.groups, {
      AgencyGroup.recreational,
      AgencyGroup.technical,
    });
    expect(CertificationAgency.cmas.groups, {
      AgencyGroup.recreational,
      AgencyGroup.cmas,
    });
    expect(CertificationAgency.ffessm.groups, {AgencyGroup.cmas});
    expect(CertificationAgency.dsat.groups, {AgencyGroup.legacy});
    expect(CertificationAgency.hsa.groups, {AgencyGroup.otherAgencies});
    expect(CertificationAgency.dan.groups, {AgencyGroup.otherAgencies});
  });

  test('ids are lowerCamel slugs and display names are unique', () {
    final names = CertificationAgency.values.map(
      (a) => a.displayName.toLowerCase(),
    );
    expect(names.toSet().length, CertificationAgency.values.length);
    for (final a in CertificationAgency.values) {
      expect(a.name, matches(RegExp(r'^[a-z][A-Za-z0-9]*$')));
    }
  });

  test('acronyms and full names keep their own spelling', () {
    expect(CertificationAgency.tsvo.displayName, 'TSVÖ');
    expect(CertificationAgency.nssCds.displayName, 'NSS-CDS');
    expect(CertificationAgency.protec.displayName, 'ProTec');
    expect(
      CertificationAgency.vdht.fullName,
      'Verband Deutscher Höhlentaucher',
    );
    expect(
      CertificationAgency.idda.fullName,
      'International Discovery Divers Association',
    );
  });

  test('agencies without a bundled file have no logo', () {
    expect(CertificationAgency.itda.logoAsset, isNull);
    expect(CertificationAgency.itda.logoSize, isNull);
    expect(CertificationAgency.itda.hasLogo, isFalse);
    expect(CertificationAgency.padi.hasLogo, isTrue);
  });

  // Checked against each body's own site and the CMAS directory.
  test('agencies carry the names they use today', () {
    expect(CertificationAgency.frmpas.displayName, 'FRMPAS');
    expect(
      CertificationAgency.frmpas.fullName,
      'Fédération Royale Marocaine de Plongée et Activités Subaquatiques',
    );
    expect(CertificationAgency.fvas.displayName, 'FVAS');
    expect(
      CertificationAgency.fvas.fullName,
      'Federación Venezolana de Actividades Subacuáticas',
    );
    expect(CertificationAgency.esa.fullName, 'Eco Scuba Agency');
    expect(
      CertificationAgency.befosFebras.fullName,
      'CMAS Belgium (Royal Belgian Diving Federation)',
    );
  });

  test('a new agency takes its first group colour', () {
    expect(
      CertificationAgency.vdst.primaryColor,
      CertificationAgency.nob.primaryColor,
    );
    expect(
      CertificationAgency.utd.primaryColor,
      isNot(CertificationAgency.vdst.primaryColor),
    );
  });

  test('an agency with no group takes the Other agencies colours', () {
    expect(
      agencyGroupColors(const {}),
      agencyGroupColors(const {AgencyGroup.otherAgencies}),
    );
  });
}
