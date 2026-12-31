import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/universal_import/domain/services/diver_profile_fill.dart';

void main() {
  group('DiverProfileFill.valuesOf (#5944)', () {
    test('reads every profile key', () {
      final values = DiverProfileFill.valuesOf(const {
        'name': 'Alex Example',
        'email': 'alex@example.test',
        'phone': '+41 00 000 00 00',
        'birthYear': 1980,
        'bloodType': 'A+',
        'emergencyContactName': 'Sam Example',
        'emergencyContactPhone': '+41 11 111 11 11',
        'notes': 'Emergency message: call Sam',
      })!;
      expect(values.name, 'Alex Example');
      expect(values.email, 'alex@example.test');
      expect(values.phone, '+41 00 000 00 00');
      expect(values.birthYear, 1980);
      expect(values.bloodType, 'A+');
      expect(values.emergencyContactName, 'Sam Example');
      expect(values.emergencyContactPhone, '+41 11 111 11 11');
      expect(values.notes, 'Emergency message: call Sam');
    });

    test('trims each value', () {
      final values = DiverProfileFill.valuesOf(const {
        'email': '  alex@example.test ',
      })!;
      expect(values.email, 'alex@example.test');
      expect(values.name, isNull);
    });

    test('is null when the profile offers nothing', () {
      expect(DiverProfileFill.valuesOf(const {}), isNull);
    });

    test('ignores values of the wrong type rather than throwing', () {
      expect(
        DiverProfileFill.valuesOf(const {'email': 42, 'birthYear': '1980'}),
        isNull,
      );
    });

    test('a blank profile value offers nothing', () {
      expect(DiverProfileFill.valuesOf(const {'email': '  '}), isNull);
    });
  });
}
