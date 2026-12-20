import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/editing/instructor_card_editor.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/editing/certification_edit_fields.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The certification page's fields keep the edit form's rules (issue
/// #4527, phase 3).
void main() {
  final catalog = CertificationCatalog.builtInOnly;
  const padiOw = CertificationCredential(agency: 'padi', level: 'openWater');
  const cmas = CertificationCredential(agency: 'cmas', level: 'cmas1Star');

  Certification cert() => Certification(
    id: 'c1',
    name: '',
    agency: 'padi',
    level: 'openWater',
    additionalCredentials: const [cmas],
    cardNumber: '123',
    instructorName: 'Jo',
    instructorNumber: '42',
    createdAt: DateTime(2020),
    updatedAt: DateTime(2020),
  );

  test('changing an agency drops a level not the agency\'s', () {
    final rows = setCredentialAgency(
      [padiOw],
      0,
      'custom-agency',
      catalog: catalog,
    );
    expect(rows.single.agency, 'custom-agency');
    expect(rows.single.level, isNull);
  });

  test('changing to an agency that has the level keeps it', () {
    final level = catalog.levelsFor('ssi').first.id;
    final rows = setCredentialAgency(
      [CertificationCredential(agency: 'padi', level: level)],
      0,
      'ssi',
      catalog: catalog,
    );
    expect(rows.single.level, level);
  });

  test('removing the first credential promotes the next', () {
    final rows = removeCredential([padiOw, cmas], 0);
    expect(rows, [cmas]);
  });

  test('the last credential is not removed', () {
    expect(removeCredential([padiOw], 0), [padiOw]);
  });

  test('the credentials field writes row 0 as the agency and level', () {
    final session = EditSession(cert())
      ..set(certificationCredentialsField, [cmas]);
    final working = session.working;
    expect(working.agency, 'cmas');
    expect(working.level, 'cmas1Star');
    expect(working.additionalCredentials, isEmpty);
    expect(session.changedCardIds, {'details'});
  });

  test('a title or a level is required', () {
    final noLevel = EditSession(cert())
      ..set(certificationCredentialsField, [
        const CertificationCredential(agency: 'padi'),
      ]);
    expect(certificationHasTitleOrLevel(noLevel.working), isFalse);
    noLevel.set(certificationTitleField, 'My card');
    expect(certificationHasTitleOrLevel(noLevel.working), isTrue);
    expect(certificationHasTitleOrLevel(cert()), isTrue);
  });

  test('picking an instructor fills the name and number', () {
    final buddy = Buddy(
      id: 'b1',
      name: 'Alex',
      createdAt: DateTime(2020),
      updatedAt: DateTime(2020),
    );
    final picked = instructorPicked(buddy, null, (
      id: null,
      name: 'Jo',
      number: '42',
    ));
    expect(picked, (id: 'b1', name: 'Alex', number: null));
  });

  test('clearing the instructor keeps the text', () {
    final cleared = instructorPicked(null, null, (
      id: 'b1',
      name: 'Alex',
      number: '9',
    ));
    expect(cleared, (id: null, name: 'Alex', number: '9'));
  });

  test('one instructor pick is one change of Instructor', () {
    final session = EditSession(cert())
      ..set(certificationInstructorField, (id: 'b1', name: 'Alex', number: ''));
    final working = session.working;
    expect(working.instructorId, 'b1');
    expect(working.instructorName, 'Alex');
    expect(working.instructorNumber, isNull);
    expect(session.changedCardIds, {'instructor'});
  });

  test('blank text stores none', () {
    final session = EditSession(cert())..set(certificationCardNumberField, ' ');
    expect(session.working.cardNumber, isNull);
  });
  group('credential card numbers (issue #5734)', () {
    const ssi = CertificationCredential(agency: 'ssi');

    test('a number-only edit is a change of the Details card', () {
      final session = EditSession(cert())
        ..set(certificationCredentialCardNumbersField, {'cmas': 'GER-1'});
      expect(session.isDirty, isTrue);
      expect(session.changedCardIds, {'details'});
      expect(session.working.credentialCardNumbers, {'cmas': 'GER-1'});
    });

    test('a blank number is none, so it leaves the session clean', () {
      final session = EditSession(cert())
        ..set(certificationCredentialCardNumbersField, {'cmas': '  '});
      expect(session.isDirty, isFalse);
    });

    test('the working map is trimmed and has no blank numbers', () {
      final session = EditSession(cert())
        ..set(certificationCredentialCardNumbersField, {
          'cmas': ' GER-1 ',
          'ssi': '',
        });
      expect(session.working.credentialCardNumbers, {'cmas': 'GER-1'});
    });

    test('setCredentialCardNumber sets, trims and clears one agency', () {
      expect(setCredentialCardNumber(const {}, 'cmas', ' 1 '), {'cmas': '1'});
      expect(
        setCredentialCardNumber(const {'cmas': '1', 'ssi': '2'}, 'cmas', ''),
        {'ssi': '2'},
      );
      expect(setCredentialCardNumber(const {'cmas': '1'}, 'cmas', null), {});
    });

    test('only the first extra row of an agency has its own number', () {
      final rows = [padiOw, cmas, ssi, cmas, padiOw];
      expect(
        [
          for (var i = 0; i < rows.length; i++)
            credentialRowHasOwnCardNumber(rows, i),
        ],
        [false, true, true, false, false],
      );
    });

    test('a changed agency takes the row number with it', () {
      expect(
        moveCredentialCardNumber(const {'cmas': '1'}, [padiOw, cmas], 1, 'ssi'),
        {'ssi': '1'},
      );
    });

    test('a changed agency leaves a number another row shares', () {
      expect(
        moveCredentialCardNumber(
          const {'cmas': '1'},
          [padiOw, cmas, cmas],
          2,
          'ssi',
        ),
        {'cmas': '1'},
      );
    });

    test('a changed agency keeps the number the new agency has', () {
      expect(
        moveCredentialCardNumber(
          const {'cmas': '1', 'ssi': '2'},
          [padiOw, cmas, ssi],
          1,
          'ssi',
        ),
        {'ssi': '2'},
      );
    });

    test('moving to the primary agency drops the extra number', () {
      expect(
        moveCredentialCardNumber(
          const {'cmas': '1'},
          [padiOw, cmas],
          1,
          'padi',
        ),
        isEmpty,
      );
    });

    test('the primary row keeps its numbers when its agency changes', () {
      const numbers = {'cmas': '1'};
      expect(
        moveCredentialCardNumber(numbers, [padiOw, cmas], 0, 'ssi'),
        numbers,
      );
    });

    test('removing the primary row promotes the next row number', () {
      final promoted = promoteCredentialCardNumber(
        [padiOw, cmas, ssi],
        'PADI-1',
        const {'cmas': 'GER-1', 'ssi': 'SSI-1'},
      );
      expect(promoted.cardNumber, 'GER-1');
      expect(promoted.numbers, {'ssi': 'SSI-1'});
    });

    test('a promoted row with no number clears the card number', () {
      final promoted = promoteCredentialCardNumber(
        [padiOw, cmas],
        'PADI-1',
        const {},
      );
      expect(promoted.cardNumber, isNull);
      expect(promoted.numbers, isEmpty);
    });

    test('removing the primary row keeps its number for a later row of '
        'its agency', () {
      const padiAow = CertificationCredential(agency: 'padi');
      final promoted = promoteCredentialCardNumber(
        [padiOw, cmas, padiAow],
        'PADI-1',
        const {'cmas': 'GER-1'},
      );
      expect(promoted.cardNumber, 'GER-1');
      expect(promoted.numbers, {'padi': 'PADI-1'});
    });

    test('a primary agency change takes the new agency number', () {
      final moved = movePrimaryCardNumber(
        [padiOw, cmas],
        'PADI-1',
        const {'cmas': 'GER-1'},
        'cmas',
      );
      expect(moved.cardNumber, 'GER-1');
      expect(moved.numbers, isEmpty);
    });

    test('a primary agency change hands its number to a row of the old '
        'agency', () {
      final rows = [padiOw, cmas, padiOw];
      final moved = movePrimaryCardNumber(rows, 'PADI-1', const {
        'cmas': 'GER-1',
      }, 'cmas');
      expect(moved.cardNumber, 'GER-1');
      expect(moved.numbers, {'padi': 'PADI-1'});
      final toSsi = movePrimaryCardNumber(rows, 'PADI-1', const {
        'cmas': 'GER-1',
      }, 'ssi');
      expect(toSsi.cardNumber, isNull);
      expect(toSsi.numbers, {'cmas': 'GER-1', 'padi': 'PADI-1'});
    });

    test('a primary agency correction keeps the card number', () {
      const numbers = {'cmas': 'GER-1'};
      final moved = movePrimaryCardNumber(
        [padiOw, cmas],
        'PADI-1',
        numbers,
        'ssi',
      );
      expect(moved.cardNumber, 'PADI-1');
      expect(moved.numbers, numbers);
    });

    test('a promoted row of the primary agency keeps the card number', () {
      final promoted = promoteCredentialCardNumber(
        [padiOw, padiOw],
        'PADI-1',
        const {'cmas': '1'},
      );
      expect(promoted.cardNumber, 'PADI-1');
      expect(promoted.numbers, {'cmas': '1'});
    });

    test('only listed extra agencies keep a number the editor moves', () {
      expect(
        listedCredentialCardNumbers(
          const {'cmas': 'GER-1', 'ssi': 'SSI-9', 'padi': 'P'},
          [padiOw, cmas],
        ),
        {'cmas': 'GER-1'},
      );
      expect(listedCredentialCardNumbers(const {'cmas': '1'}, const []), {});
    });
  });
}
