import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_fill_hours_section.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The dive centre page's fields keep the edit form's rules (issue #4527,
/// phase 3).
void main() {
  final l = AppLocalizationsEn();

  DiveCenter centre() => DiveCenter(
    id: 'dc1',
    name: 'Reef Divers',
    affiliations: const ['PADI', 'SSI'],
    createdAt: DateTime(2020),
    updatedAt: DateTime(2020),
  );

  test('latitude 91 is out of range', () {
    expect(
      diveCenterCoordinateError(l, 91, 0),
      l.diveCenters_validation_invalidLatitude,
    );
    expect(
      diveCenterCoordinateError(l, 0, 181),
      l.diveCenters_validation_invalidLongitude,
    );
    expect(diveCenterCoordinateError(l, 45, 90), isNull);
    expect(diveCenterCoordinatesValid((latitude: 91, longitude: 0)), isFalse);
    expect(diveCenterCoordinatesValid(null), isTrue);
  });

  test('fill hours with only an opening are a problem', () {
    expect(fillHoursProblem(480, null), FillHoursProblem.missingOne);
  });

  test('fill hours with only a closing are a problem', () {
    expect(fillHoursProblem(null, 1020), FillHoursProblem.missingOne);
  });

  test('both fill hours in order are fine', () {
    expect(fillHoursProblem(480, 1020), isNull);
  });

  test('closing at the opening time is a problem', () {
    expect(fillHoursProblem(480, 480), FillHoursProblem.closesBeforeOpens);
  });

  test('closing before opening is a problem', () {
    expect(fillHoursProblem(600, 480), FillHoursProblem.closesBeforeOpens);
  });

  group('WhatsApp (#5660)', () {
    test('is kept as typed, trimmed', () {
      final session = EditSession(centre())
        ..set(diveCenterWhatsappField, ' 0812 3456 ');
      expect(session.working.whatsapp, '0812 3456');
    });

    test('blank is stored as none', () {
      final session = EditSession(centre().copyWith(whatsapp: '+62 812'))
        ..set(diveCenterWhatsappField, '  ');
      expect(session.working.whatsapp, isNull);
    });

    test('editing another field keeps it', () {
      final session = EditSession(centre().copyWith(whatsapp: '+62 812'))
        ..set(diveCenterPhoneField, '1');
      expect(session.working.whatsapp, '+62 812');
    });
  });

  group('opening hours (#4667)', () {
    final hours = OpeningHours(alwaysOpen: true, note: 'Ring the bell');

    test('editing another field keeps them', () {
      final session = EditSession(centre().copyWith(openingHours: hours))
        ..set(diveCenterAffiliationsField, ['BSAC']);
      expect(session.working.openingHours, hours);
    });

    test('hours with nothing in them are written as none', () {
      final session = EditSession(centre().copyWith(openingHours: hours))
        ..set(diveCenterOpeningHoursField, OpeningHours.empty);
      expect(session.working.openingHours, isNull);
    });
  });

  test('affiliations in another order are no change', () {
    final session = EditSession(centre())
      ..set(diveCenterAffiliationsField, ['SSI', 'PADI']);
    expect(session.isDirty, isFalse);
  });

  // Issue #5661.
  test('a change to another value keeps the affiliation numbers', () {
    final session = EditSession(
      centre().copyWith(affiliationNumbers: const {'SSI': '810100'}),
    )..set(diveCenterNameField, 'Reef');
    expect(session.working.affiliationNumbers, {'SSI': '810100'});
  });

  test('a typed number keeps its affiliation when a sync drops it', () {
    DiveCenter stored(List<String> affiliations) =>
        centre().copyWith(affiliations: affiliations);
    final session = EditSession(stored(['PADI', 'SSI']))
      ..set(diveCenterAffiliationNumberField('SSI'), '810100')
      ..rebase(stored(['PADI']));
    expect(session.working.affiliations, ['PADI', 'SSI']);
    expect(session.working.affiliationNumbers, {'SSI': '810100'});
  });

  test('a cleared number does not bring its affiliation back', () {
    final session =
        EditSession(centre().copyWith(affiliationNumbers: const {'SSI': '1'}))
          ..set(diveCenterAffiliationNumberField('SSI'), ' ')
          ..rebase(
            centre().copyWith(
              affiliations: const ['PADI'],
              affiliationNumbers: const {'SSI': '1'},
            ),
          );
    expect(session.working.affiliations, ['PADI']);
  });

  test('coordinates are one change of Map', () {
    final session = EditSession(centre())
      ..set(diveCenterCoordinatesField, (latitude: 1.0, longitude: 2.0));
    expect(session.changedCardIds, {'map'});
    expect(session.working.latitude, 1.0);
    expect(session.working.longitude, 2.0);
  });

  test('a bad email is invalid', () {
    expect(diveCenterEmailValid('nope'), isFalse);
    expect(diveCenterEmailValid('a@b.co'), isTrue);
    expect(diveCenterEmailValid(null), isTrue);
  });

  test('the address line leaves out its blank parts', () {
    final c = DiveCenter(
      id: 'x',
      name: 'X',
      street: ' 1 Sea St ',
      city: '',
      country: 'Egypt',
      createdAt: DateTime(2020),
      updatedAt: DateTime(2020),
    );
    expect(diveCenterAddressLine(c), '1 Sea St, Egypt');
  });
}
