import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/services/divemate_payload_extras.dart';
import 'package:submersion/features/universal_import/data/services/divemate_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_dive_mapper.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';

const _caps = DivingLogCapabilities(tables: {}, columns: {});

void main() {
  group('diverProfile (#5944)', () {
    test('maps the Personal row onto diver profile keys', () {
      const book = DivingLogLogbook(
        dives: [],
        capabilities: _caps,
        diveMatePersonal: DiveMatePersonal(
          firstName: 'Alex',
          lastName: 'Example',
          email: 'alex@example.test',
          mobile: '+41 00 000 00 00',
          phone: '+41 22 222 22 22',
          birthdate: '1980-05-17',
          bloodGroup: 'A+',
          comments: 'Prefers cold water',
          emergencyContact: 'Sam Example',
          emergencyContactNumber: '+41 11 111 11 11',
          emergencyMessage: 'Call Sam',
          diveInsurance: 'DAN Europe',
        ),
      );
      expect(DiveMatePayloadExtras.diverProfile(book), {
        'name': 'Alex Example',
        'email': 'alex@example.test',
        'phone': '+41 00 000 00 00',
        'birthYear': 1980,
        'bloodType': 'A+',
        'emergencyContactName': 'Sam Example',
        'emergencyContactPhone': '+41 11 111 11 11',
        'notes':
            'Prefers cold water\nEmergency message: Call Sam\n'
            'Dive insurance: DAN Europe',
      });
    });

    test('falls back to the landline without a mobile number', () {
      const book = DivingLogLogbook(
        dives: [],
        capabilities: _caps,
        diveMatePersonal: DiveMatePersonal(phone: '+41 22 222 22 22'),
      );
      expect(DiveMatePayloadExtras.diverProfile(book), {
        'phone': '+41 22 222 22 22',
      });
    });

    test('is null without a Personal row or with nothing in it', () {
      expect(
        DiveMatePayloadExtras.diverProfile(
          const DivingLogLogbook(dives: [], capabilities: _caps),
        ),
        isNull,
      );
      expect(
        DiveMatePayloadExtras.diverProfile(
          const DivingLogLogbook(
            dives: [],
            capabilities: _caps,
            diveMatePersonal: DiveMatePersonal(birthdate: 'unknown'),
          ),
        ),
        isNull,
      );
    });

    test('rides in the payload metadata', () {
      final payload = DivingLogDiveMapper.toPayload(
        const DivingLogLogbook(
          dives: [],
          capabilities: _caps,
          isDiveMate: true,
          diveMatePersonal: DiveMatePersonal(email: 'alex@example.test'),
        ),
      );
      expect(payload.metadata[ImportPayload.diverProfileKey], {
        'email': 'alex@example.test',
      });
    });
  });

  group('ownerMedia (#5944)', () {
    const dive = DivingLogRawDive(
      id: 1,
      diveDate: '2024-06-01',
      place: 'Reef',
      placeId: 7,
      equipmentIds: [3],
    );
    const book = DivingLogLogbook(
      dives: [dive],
      capabilities: _caps,
      placesById: {7: DivingLogRawPlace(id: 7, place: 'Reef')},
      equipmentById: {3: DivingLogRawEquipment(id: 3, name: 'Fins')},
      picturesByPlaceId: {
        7: [DiveMateOwnerPicture(path: '/Media/reef.jpg', description: 'Map')],
        8: [DiveMateOwnerPicture(path: '/Media/elsewhere.jpg')],
      },
      picturesByEquipmentId: {
        3: [DiveMateOwnerPicture(path: '/Media/fins.pdf')],
        99: [DiveMateOwnerPicture(path: '/Media/gone.pdf')],
      },
    );

    test('names the site the dives there link, and the gear', () {
      final payload = DivingLogDiveMapper.toPayload(book);
      final siteKey = payload
          .entitiesOf(ImportEntityType.dives)
          .single['site']['uddfId'];
      final media = payload.entitiesOf(ImportEntityType.media);
      expect(
        media,
        contains(
          equals({
            'filename': '/Media/reef.jpg',
            'caption': 'Map',
            '_siteRef': siteKey,
          }),
        ),
      );
      expect(
        media,
        contains(
          equals({
            'filename': '/Media/fins.pdf',
            '_equipmentRef': 'divinglog_gear_3',
          }),
        ),
      );
    });

    // Dives at a place without a name or coordinates go by their own text
    // and can become two sites; at a named one they share its site (#6233).
    for (final (name, sites) in [(null, 2), ('Reef', 1)]) {
      test('a picture of a place named $name lands on its $sites site(s)', () {
        final payload = DivingLogDiveMapper.toPayload(
          DivingLogLogbook(
            dives: const [
              DivingLogRawDive(
                id: 1,
                diveDate: '2024-06-01',
                place: 'Reef',
                city: 'North',
                placeId: 7,
              ),
              DivingLogRawDive(
                id: 2,
                uuid: 'u2',
                diveDate: '2024-06-02',
                place: 'Reef',
                city: 'South',
                placeId: 7,
              ),
            ],
            capabilities: _caps,
            placesById: {7: DivingLogRawPlace(id: 7, place: name)},
            picturesByPlaceId: const {
              7: [DiveMateOwnerPicture(path: '/Media/reef.jpg')],
            },
          ),
        );
        final siteKeys = payload
            .entitiesOf(ImportEntityType.dives)
            .map((d) => d['site']['uddfId'] as String)
            .toSet();
        final refs = payload
            .entitiesOf(ImportEntityType.media)
            .map((m) => m['_siteRef'])
            .toSet();
        expect(siteKeys, hasLength(sites));
        expect(refs, siteKeys);
      });
    }

    test('leaves out a picture whose owner the payload does not import', () {
      final media = DiveMatePayloadExtras.ownerMedia(
        book,
        siteKeys: const {},
        equipmentKeys: const {'divinglog_gear_3'},
      );
      expect(media.map((m) => m['filename']), ['/Media/fins.pdf']);
    });
  });
}
