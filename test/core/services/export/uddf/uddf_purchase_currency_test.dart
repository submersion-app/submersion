import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_import_parsers.dart';
import 'package:xml/xml.dart';

/// Reads the one gear item of a file whose `purchase` holds [purchase].
Future<Map<String, dynamic>> _itemWith(String purchase) async {
  final result = await UddfFullImportService().importAllDataFromUddf('''
<?xml version="1.0" encoding="UTF-8"?>
<uddf version="3.2.0">
<generator><name>Sample</name></generator>
<diver>
  <owner id="owner">
    <personal><firstname>Test</firstname><lastname>Diver</lastname></personal>
    <equipment>
      <regulator id="r1">
        <name>Sample regulator</name>
        <purchase>$purchase</purchase>
      </regulator>
    </equipment>
  </owner>
</diver>
</uddf>''');
  return result.equipment.single;
}

void main() {
  group('currency of a UDDF purchase (#6235)', () {
    test('is read from the price attribute', () async {
      final item = await _itemWith('<price currency="CHF">650</price>');

      expect(item['purchasePrice'], 650);
      expect(item['purchaseCurrency'], 'CHF');
    });

    test('falls back to a currency element', () async {
      final item = await _itemWith(
        '<price currency=" ">650</price><currency>EUR</currency>',
      );

      expect(item['purchaseCurrency'], 'EUR');
    });

    test('stays open when the file names none', () async {
      final item = await _itemWith('<price>650</price>');

      expect(item['purchasePrice'], 650);
      expect(item['purchaseCurrency'], isNull);
    });
  });

  // The app's own section of a file: a named currency is kept, and a missing
  // or empty one is left out rather than read as USD.
  group("currency in Submersion's own records (#6235)", () {
    for (final (xml, expected) in [('CHF', 'CHF'), ('', null), (null, null)]) {
      test('gear with ${xml == null ? 'no' : '"$xml" as'} currency', () {
        final tag = xml == null
            ? ''
            : '<purchasecurrency>$xml</purchasecurrency>';
        final item = UddfImportParsers.parseEquipmentItem(
          XmlDocument.parse(
            '<item id="g1"><name>Regulator</name>'
            '<purchaseprice>650</purchaseprice>$tag</item>',
          ).rootElement,
        );
        expect(item['purchasePrice'], 650);
        expect(item['purchaseCurrency'], expected);
      });

      test('a service with ${xml == null ? 'no' : '"$xml" as'} currency', () {
        final tag = xml == null ? '' : '<currency>$xml</currency>';
        final record = UddfImportParsers.parseServiceRecord(
          XmlDocument.parse(
            '<record id="s1"><equipmentref>g1</equipmentref>'
            '<cost>80</cost>$tag</record>',
          ).rootElement,
        );
        expect(record['cost'], 80);
        expect(record['currency'], expected);
      });
    }
  });
}
