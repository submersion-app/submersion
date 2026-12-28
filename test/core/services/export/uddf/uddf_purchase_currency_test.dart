import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';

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
}
