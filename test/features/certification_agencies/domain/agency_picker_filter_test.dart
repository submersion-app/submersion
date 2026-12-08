import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certification_agencies/domain/agency_picker_filter.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_agency.dart';

/// The agency picker's search and group filter (issue #1648).
void main() {
  final t0 = DateTime(2026);
  final catalog = CertificationCatalog(
    viewerDiverId: 'a',
    agencies: [
      CustomCertificationAgency(
        id: 'c1',
        diverId: 'a',
        name: 'Club Zurich',
        colorArgb: 0xFF000000,
        createdAt: t0,
        updatedAt: t0,
      ),
    ],
  );
  final all = catalog.agencies;

  List<String> builtInIds(AgencyPickerSections s) => [
    for (final e in s.builtIn) e.id,
  ];

  test('no query and no group lists every built-in once, then other', () {
    final s = filterAgencies(all);
    expect(s.yours.map((e) => e.id), ['c1']);
    expect(builtInIds(s).toSet().length, CertificationAgency.values.length - 1);
    expect(builtInIds(s), isNot(contains('other')));
    expect(s.other?.id, 'other');
  });

  test('built-ins are sorted by acronym', () {
    final names = filterAgencies(all).builtIn.map((e) => e.name).toList();
    expect(names.first, 'ACDCI');
    expect(names.indexOf('PADI'), lessThan(names.indexOf('SSI')));
  });

  test('search ignores accents and case, on acronym and full name', () {
    expect(builtInIds(filterAgencies(all, query: 'hohlentaucher')), ['vdht']);
    expect(builtInIds(filterAgencies(all, query: 'TSVO')), ['tsvo']);
    expect(builtInIds(filterAgencies(all, query: 'nss')), ['nssCds']);
    expect(builtInIds(filterAgencies(all, query: 'nss cds')), ['nssCds']);
    expect(builtInIds(filterAgencies(all, query: 'kdpcmas')), ['kdpCmas']);
    expect(filterAgencies(all, query: 'zurich').yours.single.id, 'c1');
  });

  test('search also matches the label the diver sees', () {
    String french(AgencyEntry e) =>
        e.builtIn == CertificationAgency.other ? 'Autre' : e.name;
    expect(filterAgencies(all, query: 'autre').other, isNull);
    expect(
      filterAgencies(all, query: 'autre', labelOf: french).other?.id,
      'other',
    );
  });

  test('a group keeps its agencies and hides custom ones and other', () {
    final s = filterAgencies(all, group: AgencyGroup.technical);
    expect(builtInIds(s), containsAll(['iantd', 'utd', 'ise']));
    expect(builtInIds(s), isNot(contains('naui')));
    expect(s.yours, isEmpty);
    expect(s.other, isNull);
  });

  test('a query with no match empties every section', () {
    final s = filterAgencies(all, query: 'zzzz');
    expect(s.isEmpty, isTrue);
  });
}
