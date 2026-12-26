import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/parsers/uddf_import_parser.dart';
import 'package:submersion/features/universal_import/data/services/payload_merger.dart';

/// Certifications read from the standard UDDF place, merged with those of
/// another file in the same batch (issue #6150).

String _card(String level, String agency, {String number = ''}) =>
    '<certification><level>$level</level>'
    '<organization>$agency</organization>'
    '<certificatenumber>$number</certificatenumber></certification>';

/// Another app's file: the owner's and buddy Sam's cards in `<education>`.
String _otherApp({String owner = '', String sam = ''}) =>
    '<uddf version="3.2.3"><generator><name>Other Log</name></generator>'
    '<diver><owner id="owner"><education>$owner</education></owner>'
    '<buddy id="b1"><personal><firstname>Sam</firstname>'
    '<lastname>Jones</lastname></personal>'
    '<education>$sam</education></buddy></diver></uddf>';

/// A Submersion backup holding [cert] as `cert_1`, with a course and
/// currency rows that name it.
String _backup(String cert) =>
    '<uddf version="3.2.3"><generator><name>Submersion</name></generator>'
    '<applicationdata><submersion>'
    '<certifications><cert id="cert_1">$cert</cert></certifications>'
    '<currencyprefs><currencypref id="p1" certref="cert_1" rule="r1">'
    '<lapsedays>90</lapsedays></currencypref></currencyprefs>'
    '<currencyevents><currencyevent id="e1" certref="cert_1">'
    '<type>refresher</type><date>2026-01-02</date>'
    '</currencyevent></currencyevents>'
    '</submersion></applicationdata></uddf>';

Future<ImportPayload> _merge(List<String> files) async =>
    const PayloadMerger().merge([
      for (final (i, content) in files.indexed)
        FilePayload(
          fileId: 'f$i',
          fileName: '$i.uddf',
          payload: await UddfImportParser().parse(utf8.encode(content)),
        ),
    ]);

List<Map<String, dynamic>> _samsCards(ImportPayload merged) =>
    (merged.entitiesOf(ImportEntityType.buddies).single['certifications']
            as List)
        .cast<Map<String, dynamic>>();

List<Object?> _certRefs(ImportPayload merged, String key) => [
  for (final row in merged.metadata[key] as List)
    (row as Map)['certificationRef'],
];

void main() {
  group('a buddy in two files', () {
    test('keeps the cards of both', () async {
      final merged = await _merge([
        _otherApp(sam: _card('Open Water Diver', 'PADI')),
        _otherApp(sam: _card('Rescue Diver', 'PADI')),
      ]);

      expect(
        [for (final c in _samsCards(merged)) c['name']],
        ['Open Water Diver', 'Rescue Diver'],
      );
    });

    test('keeps one of a card both files hold, with its number', () async {
      final merged = await _merge([
        _otherApp(sam: _card('Rescue Diver', 'PADI')),
        _otherApp(sam: _card('rescue diver', 'padi', number: 'R-1')),
      ]);

      final card = _samsCards(merged).single;
      expect(card['name'], 'Rescue Diver');
      expect(card['cardNumber'], 'R-1');
    });

    test('keeps two cards that differ in number', () async {
      final merged = await _merge([
        _otherApp(sam: _card('Rescue Diver', 'PADI', number: 'R-1')),
        _otherApp(sam: _card('Rescue Diver', 'PADI', number: 'R-2')),
      ]);

      expect(
        [for (final c in _samsCards(merged)) c['cardNumber']],
        ['R-1', 'R-2'],
      );
    });
  });

  group("an owner's card in a backup and another app's file", () {
    const rescue = '<name>Rescue Diver</name><agency>PADI</agency>';
    final files = {
      'backup first': [
        _backup(rescue),
        _otherApp(owner: _card('Rescue Diver', 'PADI')),
      ],
      'backup last': [
        _otherApp(owner: _card('Rescue Diver', 'PADI')),
        _backup(rescue),
      ],
    };

    for (final MapEntry(key: order, value: contents) in files.entries) {
      test('folds into one that keeps its currency, $order', () async {
        final merged = await _merge(contents);

        final card = merged.entitiesOf(ImportEntityType.certifications).single;
        expect(card['uddfId'], isNotNull);
        expect(_certRefs(merged, ImportPayload.currencyPrefsKey), [
          card['uddfId'],
        ]);
        expect(_certRefs(merged, ImportPayload.currencyEventsKey), [
          card['uddfId'],
        ]);
      });
    }

    test('keeps the course link when the backup comes last', () async {
      final backup = await UddfImportParser().parse(
        utf8.encode(_backup(rescue)),
      );
      final other = await UddfImportParser().parse(
        utf8.encode(_otherApp(owner: _card('Rescue Diver', 'PADI'))),
      );
      final merged = const PayloadMerger().merge([
        FilePayload(fileId: 'f0', fileName: 'other.uddf', payload: other),
        FilePayload(
          fileId: 'f1',
          fileName: 'backup.uddf',
          payload: ImportPayload(
            entities: {
              ...backup.entities,
              ImportEntityType.courses: [
                {
                  'uddfId': 'course_1',
                  'name': 'Rescue',
                  'certificationRefs': ['cert_1'],
                },
              ],
            },
          ),
        ),
      ]);

      expect(
        merged.entitiesOf(ImportEntityType.courses).single['certificationRefs'],
        [merged.entitiesOf(ImportEntityType.certifications).single['uddfId']],
      );
    });

    test('two backups of one logbook restore each currency row once', () async {
      final merged = await _merge([_backup(rescue), _backup(rescue)]);

      final card = merged.entitiesOf(ImportEntityType.certifications).single;
      expect(_certRefs(merged, ImportPayload.currencyPrefsKey), [
        card['uddfId'],
      ]);
      expect(_certRefs(merged, ImportPayload.currencyEventsKey), [
        card['uddfId'],
      ]);
    });
  });
}
