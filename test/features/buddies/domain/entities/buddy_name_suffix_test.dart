import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';

/// A buddy's optional name suffix tells buddies with the same name apart; it
/// is never part of the name (issue #5795).
void main() {
  Buddy buddy({String name = 'Test Buddy', String? suffix = 'Egypt'}) => Buddy(
    id: 'b1',
    name: name,
    nameSuffix: suffix,
    linkedDiverId: 'd1',
    photo: Uint8List.fromList([1, 2, 3]),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  group('buddyLabel', () {
    test('puts the suffix in brackets after the name', () {
      expect(buddyLabel('Test Buddy', 'Egypt'), 'Test Buddy (Egypt)');
    });

    test('is the bare name without a suffix', () {
      expect(buddyLabel('Test Buddy', null), 'Test Buddy');
    });

    test('ignores a blank suffix', () {
      expect(buddyLabel('Test Buddy', '  '), 'Test Buddy');
    });

    test('trims the suffix it shows', () {
      expect(buddyLabel('Test Buddy', ' Egypt '), 'Test Buddy (Egypt)');
    });
  });

  group('normalizeNameSuffix', () {
    test('trims the value', () {
      expect(Buddy.normalizeNameSuffix('  Egypt '), 'Egypt');
    });

    test('turns a blank value into null', () {
      expect(Buddy.normalizeNameSuffix(' '), isNull);
      expect(Buddy.normalizeNameSuffix(null), isNull);
    });
  });

  test('labelWithSuffix uses the name and the suffix', () {
    expect(buddy().labelWithSuffix, 'Test Buddy (Egypt)');
    expect(buddy(suffix: null).labelWithSuffix, 'Test Buddy');
  });

  test('initials come from the name only', () {
    expect(buddy().initials, 'TB');
  });

  test('copyWith keeps the suffix when another field changes', () {
    expect(buddy().copyWith(notes: 'x').nameSuffix, 'Egypt');
  });

  test('copyWith sets and clears the suffix', () {
    expect(buddy().copyWith(nameSuffix: 'Mexico').nameSuffix, 'Mexico');
    expect(buddy().copyWith(clearNameSuffix: true).nameSuffix, isNull);
  });

  test('clearPhoto and clearLinkedDiver keep the suffix', () {
    expect(buddy().clearPhoto().nameSuffix, 'Egypt');
    expect(buddy().clearLinkedDiver().nameSuffix, 'Egypt');
  });

  test('two buddies differing only in suffix are not equal', () {
    expect(buddy(), isNot(buddy(suffix: 'Mexico')));
  });
}
