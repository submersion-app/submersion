import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/core/opening_hours/osm_opening_hours.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/osm_place.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_autofill.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

const _place = OsmPlace(
  name: 'Pro Dive Cairns',
  isDiveBusiness: true,
  street: '116 Spence Street',
  city: 'Cairns',
  stateProvince: 'Queensland',
  postalCode: '4870',
  country: 'Australia',
  latitude: -16.92,
  longitude: 145.77,
  phone: '+61 7 4031 5255',
  email: 'info@prodive.example',
  website: 'https://prodive.example',
  openingHours: 'Mo-Fr 08:00-17:00',
);

const _matched = (latitude: -16.92, longitude: 145.77);
const _townCentre = (latitude: -16.9, longitude: 145.7);
const _ownPick = (latitude: 1.0, longitude: 2.0);

/// Filling a dive center's empty fields from a match (issue #4663).
void main() {
  EditSession<DiveCenter> sitting({
    String? street,
    String? phone,
    double? latitude,
    double? longitude,
    OpeningHours? openingHours,
  }) {
    final session = EditSession(
      DiveCenter(
        id: 'dc1',
        name: 'Pro Dive',
        street: street,
        phone: phone,
        latitude: latitude,
        longitude: longitude,
        openingHours: openingHours,
        createdAt: DateTime(2020),
        updatedAt: DateTime(2020),
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  test('fills every empty field and counts them', () {
    final session = sitting();

    final fill = fillDiveCenterFrom(session, _place);

    final filled = session.working;
    expect(filled.street, '116 Spence Street');
    expect(filled.city, 'Cairns');
    expect(filled.stateProvince, 'Queensland');
    expect(filled.postalCode, '4870');
    expect(filled.country, 'Australia');
    expect(filled.latitude, -16.92);
    expect(filled.longitude, 145.77);
    expect(filled.phone, '+61 7 4031 5255');
    expect(filled.email, 'info@prodive.example');
    expect(filled.website, 'https://prodive.example');
    expect(filled.openingHours, openingHoursFromOsm('Mo-Fr 08:00-17:00'));
    // The coordinates are one detail, and so are the hours.
    expect(fill.count, 10);
  });

  test('keeps the name', () {
    final session = sitting();
    fillDiveCenterFrom(session, _place);

    expect(session.working.name, 'Pro Dive');
  });

  test('keeps what the diver typed and what was stored', () {
    final session = sitting(street: 'Old Street')
      ..set(diveCenterCityField, 'My town');

    final fill = fillDiveCenterFrom(session, _place);

    expect(session.working.street, 'Old Street');
    expect(session.working.city, 'My town');
    expect(fill.count, 8);
  });

  test('a blank value counts as empty', () {
    final session = sitting(phone: '  ');
    fillDiveCenterFrom(session, _place);

    expect(session.working.phone, '+61 7 4031 5255');
  });

  test('a cleared value counts as empty', () {
    final session = sitting(phone: '123')..set(diveCenterPhoneField, null);
    fillDiveCenterFrom(session, _place);

    expect(session.working.phone, '+61 7 4031 5255');
  });

  // Issue #5660.
  test('a WhatsApp number fills an empty field only, and undo clears it', () {
    const place = OsmPlace(
      name: 'X',
      isDiveBusiness: true,
      whatsapp: '+62 812 3456 7890',
    );
    final session = sitting();
    final fill = fillDiveCenterFrom(session, place);
    expect(session.working.whatsapp, '+62 812 3456 7890');
    expect(session.working.phone, isNull);
    expect(fill.count, 1);
    fill.undo();
    expect(session.working.whatsapp, isNull);

    session.set(diveCenterWhatsappField, '+62 813');
    expect(fillDiveCenterFrom(session, place).count, 0);
    expect(session.working.whatsapp, '+62 813');
  });

  test('an email the form would refuse is left out', () {
    final session = sitting();
    final fill = fillDiveCenterFrom(
      session,
      const OsmPlace(
        name: 'X',
        isDiveBusiness: true,
        email: 'see our website',
        phone: '1',
      ),
    );

    expect(session.working.email, isNull);
    expect(fill.count, 1);
  });

  test('half a position fills no coordinates', () {
    final session = sitting();
    final fill = fillDiveCenterFrom(
      session,
      const OsmPlace(name: 'X', isDiveBusiness: true, latitude: 1),
    );

    expect(session.valueOf(diveCenterCoordinatesField), isNull);
    expect(fill.count, 0);
  });

  group('coordinates', () {
    test('from an address lookup are replaced', () {
      final session = sitting()..set(diveCenterCoordinatesField, _townCentre);
      rememberAddressCoordinates(session, _townCentre);

      final fill = fillDiveCenterFrom(session, _place);

      expect(session.valueOf(diveCenterCoordinatesField), _matched);
      expect(fill.count, 10);
    });

    test('from an address lookup that found the same place count none', () {
      final session = sitting()..set(diveCenterCoordinatesField, _matched);
      rememberAddressCoordinates(session, _matched);

      final fill = fillDiveCenterFrom(
        session,
        const OsmPlace(
          name: 'X',
          isDiveBusiness: true,
          latitude: -16.92,
          longitude: 145.77,
        ),
      );

      expect(fill.count, 0);
      expect(session.valueOf(diveCenterCoordinatesField), _matched);
    });

    test('from an address lookup stay when the match has none', () {
      final session = sitting()..set(diveCenterCoordinatesField, _townCentre);
      rememberAddressCoordinates(session, _townCentre);

      fillDiveCenterFrom(
        session,
        const OsmPlace(name: 'X', isDiveBusiness: true),
      );

      expect(session.valueOf(diveCenterCoordinatesField), _townCentre);
    });

    test('picked, typed or stored are kept', () {
      final picked = sitting()..set(diveCenterCoordinatesField, _ownPick);
      fillDiveCenterFrom(picked, _place);
      expect(picked.valueOf(diveCenterCoordinatesField), _ownPick);

      final stored = sitting(latitude: 1, longitude: 2);
      fillDiveCenterFrom(stored, _place);
      expect(stored.valueOf(diveCenterCoordinatesField), _ownPick);
    });

    test('picked after a lookup are kept', () {
      final session = sitting()..set(diveCenterCoordinatesField, _townCentre);
      rememberAddressCoordinates(session, _townCentre);
      session.set(diveCenterCoordinatesField, _ownPick);

      fillDiveCenterFrom(session, _place);

      expect(session.valueOf(diveCenterCoordinatesField), _ownPick);
    });

    test('from a lookup are kept once the diver gave the same', () {
      final session = sitting()..set(diveCenterCoordinatesField, _townCentre);
      rememberAddressCoordinates(session, _townCentre);
      rememberAddressCoordinates(session, null);

      fillDiveCenterFrom(session, _place);

      expect(session.valueOf(diveCenterCoordinatesField), _townCentre);
    });

    test('half typed are kept, over a lookup too', () {
      final empty = sitting();
      rememberHalfTypedCoordinates(empty, true);
      fillDiveCenterFrom(empty, _place);
      expect(empty.valueOf(diveCenterCoordinatesField), isNull);

      final lookedUp = sitting()..set(diveCenterCoordinatesField, _townCentre);
      rememberAddressCoordinates(lookedUp, _townCentre);
      rememberHalfTypedCoordinates(lookedUp, true);
      fillDiveCenterFrom(lookedUp, _place);
      expect(lookedUp.valueOf(diveCenterCoordinatesField), _townCentre);
    });

    test('are filled once the half-typed text is gone', () {
      final session = sitting();
      rememberHalfTypedCoordinates(session, true);
      rememberHalfTypedCoordinates(session, false);
      fillDiveCenterFrom(session, _place);

      expect(session.valueOf(diveCenterCoordinatesField), _matched);
    });
  });

  group('opening hours', () {
    const reads = OsmPlace(
      name: 'X',
      isDiveBusiness: true,
      openingHours: 'Mo-Fr 08:00-17:00',
    );

    test('the center has are kept', () {
      final own = OpeningHours(alwaysOpen: true);
      final session = sitting(openingHours: own);

      expect(fillDiveCenterFrom(session, reads).count, 0);
      expect(session.working.openingHours, own);
    });

    test('from a newer version are kept, though they show nothing', () {
      final session = sitting(openingHours: OpeningHours.empty);

      expect(fillDiveCenterFrom(session, reads).count, 0);
      expect(session.isDirty, isFalse);
    });

    test('the diver took away are filled', () {
      final session = sitting(openingHours: OpeningHours(alwaysOpen: true))
        ..set(diveCenterOpeningHoursField, OpeningHours.empty);

      expect(fillDiveCenterFrom(session, reads).count, 1);
      expect(session.working.openingHours?.schedules, hasLength(1));
    });

    test('that cannot be read as a week are filled as the note', () {
      final session = sitting();
      final fill = fillDiveCenterFrom(
        session,
        const OsmPlace(
          name: 'X',
          isDiveBusiness: true,
          openingHours: 'Apr-Oct: Mo-Su 08:00-18:00',
        ),
      );

      expect(fill.count, 1);
      expect(
        session.working.openingHours,
        OpeningHours(note: 'Apr-Oct: Mo-Su 08:00-18:00'),
      );
    });
  });

  group('Undo', () {
    test('puts back what it filled, looked-up coordinates included', () {
      final session = sitting(street: 'Old Street')
        ..set(diveCenterCoordinatesField, _townCentre);
      rememberAddressCoordinates(session, _townCentre);
      final before = session.working;

      fillDiveCenterFrom(session, _place).undo();

      expect(session.working, before);
    });

    test('leaves a sitting with nothing else changed clean', () {
      final session = sitting();
      fillDiveCenterFrom(session, _place).undo();

      expect(session.isDirty, isFalse);
    });

    test('keeps a field changed since', () {
      final session = sitting();
      final fill = fillDiveCenterFrom(session, _place);
      session.set(diveCenterPhoneField, '999');

      fill.undo();

      expect(session.working.openingHours, isNull);
      expect(session.working.phone, '999');
      expect(session.working.city, isNull);
    });

    test('keeps a field changed and put back as it was filled', () {
      final session = sitting();
      final fill = fillDiveCenterFrom(session, _place);
      session
        ..set(diveCenterCityField, 'Elsewhere')
        ..set(diveCenterCityField, 'Cairns');

      fill.undo();

      expect(session.working.city, 'Cairns');
    });

    test('keeps coordinates being retyped', () {
      final session = sitting()..set(diveCenterCoordinatesField, _townCentre);
      rememberAddressCoordinates(session, _townCentre);
      final fill = fillDiveCenterFrom(session, _place);
      rememberHalfTypedCoordinates(session, true);

      fill.undo();

      expect(session.valueOf(diveCenterCoordinatesField), _matched);
      expect(session.working.city, isNull);
    });

    test('after the sitting ended does nothing', () {
      final session = EditSession(
        DiveCenter(
          id: 'dc1',
          name: 'Pro Dive',
          createdAt: DateTime(2020),
          updatedAt: DateTime(2020),
        ),
      );
      final fill = fillDiveCenterFrom(session, _place);
      session.dispose();

      expect(fill.undo, returnsNormally);
    });
  });

  test('nothing to fill counts none and changes nothing', () {
    final session = sitting();
    final fill = fillDiveCenterFrom(
      session,
      const OsmPlace(name: 'X', isDiveBusiness: false),
    );

    expect(fill.count, 0);
    expect(session.isDirty, isFalse);
  });
}
