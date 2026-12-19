import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/universal_import/domain/services/diver_profile_fill.dart';

final _now = DateTime.utc(2026, 1, 1);

Diver _diver({
  String name = '',
  String? email,
  String? phone,
  String notes = '',
  int? birthYear,
  EmergencyContact emergencyContact = const EmergencyContact(),
  DiverInsurance insurance = const DiverInsurance(),
}) => Diver(
  id: 'd1',
  name: name,
  email: email,
  phone: phone,
  notes: notes,
  birthYear: birthYear,
  emergencyContact: emergencyContact,
  insurance: insurance,
  createdAt: _now,
  updatedAt: _now,
);

const _profile = <String, dynamic>{
  'name': 'Alex Example',
  'email': 'alex@example.test',
  'phone': '+41 00 000 00 00',
  'birthYear': 1980,
  'bloodType': 'A+',
  'emergencyContactName': 'Sam Example',
  'emergencyContactPhone': '+41 11 111 11 11',
  'insuranceProvider': 'DAN Europe',
  'notes': 'Emergency message: call Sam',
};

void main() {
  group('DiverProfileFill.fillEmpty (#5944)', () {
    test('fills every empty field from the profile', () {
      final filled = DiverProfileFill.fillEmpty(_diver(), _profile)!;
      expect(filled.name, 'Alex Example');
      expect(filled.email, 'alex@example.test');
      expect(filled.phone, '+41 00 000 00 00');
      expect(filled.birthYear, 1980);
      expect(filled.bloodType, 'A+');
      expect(filled.emergencyContact.name, 'Sam Example');
      expect(filled.emergencyContact.phone, '+41 11 111 11 11');
      expect(filled.insurance.provider, 'DAN Europe');
      expect(filled.notes, 'Emergency message: call Sam');
    });

    test('keeps every value the diver already has', () {
      final diver = _diver(
        name: 'Testtaucher',
        email: 'own@example.test',
        phone: '123',
        notes: 'my notes',
        birthYear: 1990,
        emergencyContact: const EmergencyContact(name: 'Kim', phone: '456'),
        insurance: const DiverInsurance(provider: 'Own insurer'),
      );
      final filled = DiverProfileFill.fillEmpty(diver, _profile)!;
      expect(filled.name, 'Testtaucher');
      expect(filled.email, 'own@example.test');
      expect(filled.phone, '123');
      expect(filled.notes, 'my notes');
      expect(filled.birthYear, 1990);
      expect(filled.emergencyContact.name, 'Kim');
      expect(filled.emergencyContact.phone, '456');
      expect(filled.insurance.provider, 'Own insurer');
      // The one empty field is still filled.
      expect(filled.bloodType, 'A+');
    });

    test('returns null when nothing changes', () {
      final diver = _diver(name: 'Testtaucher', email: 'own@example.test');
      expect(
        DiverProfileFill.fillEmpty(diver, const {'email': 'x@example.test'}),
        isNull,
      );
      expect(DiverProfileFill.fillEmpty(diver, const {}), isNull);
    });

    test('ignores values of the wrong type rather than throwing', () {
      expect(
        DiverProfileFill.fillEmpty(_diver(), const {
          'email': 42,
          'birthYear': '1980',
        }),
        isNull,
      );
    });

    test('a blank profile value fills nothing', () {
      expect(
        DiverProfileFill.fillEmpty(_diver(), const {'email': '  '}),
        isNull,
      );
    });
  });
}
