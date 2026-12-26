import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_standard_certifications.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/parsers/uddf_import_parser.dart';
import 'package:xml/xml.dart';

/// A file whose owner holds [cards], shaped as the UDDF 3.2.3 specification
/// has it: `<diver><owner><education><certification>`.
String _uddf(
  String cards, {
  String buddies = '',
  String extra = '',
  String generator = 'Diving Log 6.0',
}) =>
    '''<?xml version="1.0" encoding="UTF-8"?>
<uddf version="3.2.3">
<generator><name>$generator</name></generator>
<diver>
  <owner id="owner">
    <personal><firstname>Test</firstname><lastname>Diver</lastname></personal>
    <education>$cards</education>
  </owner>
  $buddies
</diver>
$extra
</uddf>''';

List<Map<String, dynamic>> _parse(String cards, {String buddies = ''}) =>
    UddfStandardCertifications.ofOwner(
      XmlDocument.parse(_uddf(cards, buddies: buddies)).rootElement,
    );

const _fullCard = '''
<certification>
  <level>Open Water Diver</level>
  <certificatenumber>0601AB1234</certificatenumber>
  <organization>PADI</organization>
  <instructor>
    <personal>
      <firstname>Jane</firstname>
      <middlename>Q</middlename>
      <lastname>Smith</lastname>
    </personal>
    <contact><email>jane@example.com</email></contact>
  </instructor>
  <issuedate><datetime>2005-06-26</datetime></issuedate>
  <validdate><datetime>2030-02-28</datetime></validdate>
</certification>''';

void main() {
  group('UddfStandardCertifications', () {
    test('reads every field the specification gives a card', () {
      final cert = _parse(_fullCard).single;

      expect(cert['name'], 'Open Water Diver');
      expect(cert['level'], 'Open Water Diver');
      expect(cert['agency'], 'PADI');
      expect(cert['cardNumber'], '0601AB1234');
      expect(cert['instructorName'], 'Jane Q Smith');
      expect(cert['issueDate'], DateTime(2005, 6, 26));
      expect(cert['expiryDate'], DateTime(2030, 2, 28));
    });

    test('names a specialty card by its specialty', () {
      final cert = _parse(
        '<certification><specialty>Nitrox</specialty>'
        '<organization>SSI</organization></certification>',
      ).single;

      expect(cert['name'], 'Nitrox');
      expect(cert['level'], 'Nitrox');
    });

    test('keeps a specialty given beside a level', () {
      final cert = _parse(
        '<certification><level>Specialty Diver</level>'
        '<specialty>Wreck</specialty></certification>',
      ).single;

      expect(cert['name'], 'Specialty Diver (Wreck)');
      expect(cert['level'], 'Specialty Diver');
    });

    test('a card that names no agency is Other, not PADI', () {
      final cert = _parse(
        '<certification><level>Bronze</level></certification>',
      ).single;

      expect(cert['agency'], CertificationAgency.other);
    });

    test('reads the agency in the spelling the specification examples use', () {
      final cert = _parse(
        '<certification><level>Gold</level>'
        '<certificatenumber>374650</certificatenumber>'
        '<organisation>CMAS</organisation></certification>',
      ).single;

      expect(cert['agency'], 'CMAS');
    });

    test('skips a card with nothing to name it by', () {
      expect(
        _parse(
          '<certification><organization>PADI</organization></certification>',
        ),
        isEmpty,
      );
    });

    test('resolves an instructor given as a link', () {
      final cert = _parse(
        '<certification><level>Bronze</level><link ref="ingo"/>'
        '</certification>',
        buddies:
            '<buddy id="ingo"><personal><firstname>Ingo</firstname>'
            '<lastname>Knattermann</lastname></personal></buddy>',
      ).single;

      expect(cert['instructorName'], 'Ingo Knattermann');
    });

    test('has no instructor when the link points nowhere', () {
      final cert = _parse(
        '<certification><level>Bronze</level><link ref="gone"/>'
        '</certification>',
      ).single;

      expect(cert['instructorName'], isNull);
    });

    test('follows the link past an empty instructor element', () {
      final cert = _parse(
        '<certification><level>Bronze</level><instructor/><link ref="ingo"/>'
        '</certification>',
        buddies:
            '<buddy id="ingo"><personal><firstname>Ingo</firstname>'
            '<lastname>Knattermann</lastname></personal></buddy>',
      ).single;

      expect(cert['instructorName'], 'Ingo Knattermann');
    });

    test('reads an instructor given as bare text', () {
      final cert = _parse(
        '<certification><level>Bronze</level>'
        '<instructor>Jane Smith</instructor></certification>',
      ).single;

      expect(cert['instructorName'], 'Jane Smith');
    });
  });

  group('UddfStandardCertifications dates', () {
    DateTime? issued(String date) =>
        _parse(
              '<certification><level>Bronze</level>'
              '<issuedate>$date</issuedate></certification>',
            ).single['issueDate']
            as DateTime?;

    const parts = '<year>2011</year><month>5</month><day>17</day>';

    for (final (label, xml, expected) in [
      ('UDDF 2 parts', parts, DateTime(2011, 5, 17)),
      ('UDDF 2 parts in a date', '<date>$parts</date>', DateTime(2011, 5, 17)),
      ('bare text', '2011-05-17', DateTime(2011, 5, 17)),
      (
        'a time zone, keeping the written day',
        '<datetime>2011-05-17T00:00:00+13:00</datetime>',
        DateTime(2011, 5, 17),
      ),
      ('free text', '<datetime>sometime</datetime>', null),
      ('a day that does not exist', '<datetime>2011-02-31</datetime>', null),
      ('zeroed parts', '<year>0</year><month>0</month><day>0</day>', null),
      ('an empty element', '', null),
    ]) {
      test('reads $label', () => expect(issued(xml), expected));
    }
  });

  group('UDDF import (issue #6150)', () {
    test('offers the owner cards of another app to the wizard', () async {
      final payload = await UddfImportParser().parse(
        utf8.encode(_uddf(_fullCard)),
      );

      final cert = payload.entitiesOf(ImportEntityType.certifications).single;
      expect(cert['name'], 'Open Water Diver');
      expect(cert['cardNumber'], '0601AB1234');
    });

    test('reads every card of a buddy from the education block', () async {
      final result = await UddfFullImportService().importAllDataFromUddf(
        _uddf(
          '',
          buddies:
              '<buddy id="b1"><personal><firstname>Sam</firstname>'
              '<lastname>Jones</lastname></personal><education>'
              '$_fullCard<certification><level>Rescue Diver</level>'
              '<organization>SSI</organization></certification>'
              '</education></buddy>',
        ),
      );

      expect(result.certifications, isEmpty);
      final cards = result.buddies.single['certifications'] as List;
      expect(
        [for (final card in cards) (card as Map)['name']],
        ['Open Water Diver', 'Rescue Diver'],
      );
      expect((cards.first as Map)['cardNumber'], '0601AB1234');
    });

    test('a card Submersion wrote for a buddy is not read twice', () async {
      const card =
          '<certification><level>Rescue Diver</level>'
          '<organization>SSI</organization></certification>';
      final result = await UddfFullImportService().importAllDataFromUddf(
        _uddf(
          '',
          buddies:
              '<buddy id="b1"><personal><firstname>Sam</firstname></personal>'
              '$card<education>$card</education></buddy>',
          generator: 'Submersion',
        ),
      );

      final buddy = result.buddies.single;
      expect(buddy['certificationLevel'], 'Rescue Diver');
      expect(buddy.containsKey('certifications'), isFalse);
    });

    test('another app can list a buddy card in both places', () async {
      final result = await UddfFullImportService().importAllDataFromUddf(
        _uddf(
          '',
          buddies:
              '<buddy id="b1"><personal><firstname>Sam</firstname></personal>'
              '<certification><level>Rescue Diver</level>'
              '<organization>SSI</organization></certification>'
              '<education><certification><level>Rescue Diver</level>'
              '<organization>SSI</organization>'
              '<certificatenumber>R-1</certificatenumber></certification>'
              '$_fullCard</education></buddy>',
        ),
      );

      final buddy = result.buddies.single;
      final cards = (buddy['certifications'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        [for (final c in cards) (c['name'], c['agency'], c['cardNumber'])],
        [
          ('Rescue Diver', 'SSI', 'R-1'),
          ('Open Water Diver', 'PADI', '0601AB1234'),
        ],
      );
      // The direct card is in the list, so it is not offered a second time.
      expect(buddy.containsKey('certificationLevel'), isFalse);
      expect(buddy.containsKey('certificationAgency'), isFalse);
    });

    test('a Submersion backup keeps its own cards, with no copy', () async {
      final result = await UddfFullImportService().importAllDataFromUddf(
        _uddf(
          _fullCard,
          extra:
              '<applicationdata><submersion><certifications>'
              '<cert id="cert_1"><name>Open Water Diver</name>'
              '<agency>padi</agency><cardnumber>X1</cardnumber></cert>'
              '</certifications></submersion></applicationdata>',
        ),
      );

      expect(result.certifications.single['cardNumber'], 'X1');
    });
  });
}
