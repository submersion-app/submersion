import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:ndef_record/ndef_record.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/cylinder_passports/data/services/passport_tag_io.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_passport_payload.dart';
import 'package:submersion/features/cylinder_passports/domain/services/passport_ndef.dart';
import 'package:submersion/features/cylinder_passports/domain/services/passport_payload_codec.dart';

import '../../../../helpers/fake_nfc.dart';

void main() {
  const id = '8f3a5c1e-1b2c-4d5e-8f90-1234567890ab';
  final payload = CylinderPassportPayload(
    passportId: id,
    writtenOn: DateTime(2026, 9, 25),
    name: 'Club 10',
    volumeL: 10,
    workingPressureBar: 300,
    material: TankMaterial.steel,
  );

  group('writeTagTo', () {
    TagNdefPlan? planFor(int maxMessageBytes) =>
        planPassportMessage(payload, maxMessageBytes: maxMessageBytes);

    test('a write is confirmed by reading the tag back', () async {
      final tag = FakeTagHandle();
      final result = await writeTagTo(tag, planFor);
      expect(tag.writes, 1);
      expect((result as TagWritten).plan.message, tag.stored);
    });

    test('a tag that reads back differently was not written', () async {
      final tag = FakeTagHandle(
        readBackOverride: NdefMessage(
          records: [uriRecord('https://example.com/')],
        ),
      );
      expect(await writeTagTo(tag, planFor), isA<TagReadBackMismatch>());
      expect(tag.writes, 1);
    });
  });

  group('readPassportFrom', () {
    final text = PassportPayloadCodec.httpsUrl(payload);

    test('returns the passport link the tag holds', () async {
      final tag = FakeTagHandle(
        stored: NdefMessage(
          records: [androidApplicationRecord(), uriRecord(text)],
        ),
      );
      expect((await readPassportFrom(tag) as TagReadText).text, text);
    });

    test('a tag with no passport, or none at all, has none', () async {
      expect(await readPassportFrom(null), isA<TagHasNoPassport>());
      expect(await readPassportFrom(FakeTagHandle()), isA<TagHasNoPassport>());
      final other = FakeTagHandle(
        stored: NdefMessage(records: [uriRecord('https://example.com/')]),
      );
      expect(await readPassportFrom(other), isA<TagHasNoPassport>());
    });

    test('uses what the tag held when found, without reading again', () async {
      // iOS fails a second read of an empty tag (a zero-length message);
      // a blank tag is one with no passport, not one that could not be read.
      final blank = FakeTagHandle(readError: PlatformException(code: '403'));
      expect(await readPassportFrom(blank), isA<TagHasNoPassport>());
      final held = FakeTagHandle(
        stored: NdefMessage(records: [uriRecord(text)]),
        readError: PlatformException(code: 'io'),
      );
      expect((await readPassportFrom(held) as TagReadText).text, text);
    });
  });

  test('friendlyTagType names the NFC Forum types', () {
    expect(friendlyTagType('org.nfcforum.ndef.type2'), 'NFC Forum Type 2');
    expect(friendlyTagType('com.nxp.ndef.mifareclassic'), 'MIFARE Classic');
    // Android's name for an NDEF tag on an NXP ICODE SLI-family chip.
    expect(friendlyTagType('com.nxp.ndef.icodesli'), 'NFC Forum Type 5');
    expect(friendlyTagType('something.else'), 'something.else');
    expect(friendlyTagType(null), isNull);
  });
}
