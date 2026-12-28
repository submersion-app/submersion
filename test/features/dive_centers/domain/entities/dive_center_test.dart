import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';

void main() {
  DiveCenter buildCenter({
    String? city,
    String? stateProvince,
    String? country,
  }) {
    final now = DateTime(2024, 1, 1);
    return DiveCenter(
      id: 'center-1',
      name: 'Test Center',
      city: city,
      stateProvince: stateProvince,
      country: country,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('fullLocationString', () {
    test('includes city, state/province, and country when all present', () {
      final center = buildCenter(
        city: 'Cozumel',
        stateProvince: 'Quintana Roo',
        country: 'Mexico',
      );

      expect(center.fullLocationString, 'Cozumel, Quintana Roo, Mexico');
    });

    test('omits state/province when absent', () {
      final center = buildCenter(city: 'Cozumel', country: 'Mexico');

      expect(center.fullLocationString, 'Cozumel, Mexico');
    });

    test('omits city when absent but keeps state/province and country', () {
      final center = buildCenter(
        stateProvince: 'Quintana Roo',
        country: 'Mexico',
      );

      expect(center.fullLocationString, 'Quintana Roo, Mexico');
    });
  });

  // Issue #5660.
  test('a WhatsApp number copies and compares', () {
    final center = buildCenter().copyWith(whatsapp: '+62 812');
    expect(center.copyWith(name: 'x').whatsapp, '+62 812');
    expect(center, isNot(buildCenter()));
  });

  test('fill hours copy, clear and compare', () {
    final now = DateTime(2026);
    final center = DiveCenter(
      id: 'c1',
      name: 'Dive Friends',
      fillOpensAt: 480,
      fillClosesAt: 1020,
      createdAt: now,
      updatedAt: now,
    );
    expect(center.copyWith(name: 'x').fillClosesAt, 1020);
    expect(center.copyWith(fillOpensAt: null).fillOpensAt, isNull);
    expect(center.copyWith(fillClosesAt: 1080), isNot(center));
  });

  test('opening hours copy, clear and compare (#4667)', () {
    final hours = OpeningHours(alwaysOpen: true);
    final center = buildCenter().copyWith(openingHours: hours);
    expect(center.copyWith(name: 'x').openingHours, hours);
    expect(center.copyWith(openingHours: null).openingHours, isNull);
    expect(center, isNot(buildCenter()));
  });

  group('isPermanentlyClosed (#3379)', () {
    test('defaults to open', () {
      expect(buildCenter().isPermanentlyClosed, isFalse);
    });

    test('copyWith sets it and keeps it', () {
      final closed = buildCenter().copyWith(isPermanentlyClosed: true);
      expect(closed.isPermanentlyClosed, isTrue);
      expect(closed.copyWith(name: 'x').isPermanentlyClosed, isTrue);
    });

    test('two centers differing only in it are not equal', () {
      final open = buildCenter();
      expect(open.copyWith(isPermanentlyClosed: true), isNot(open));
    });
  });

  group('logo', () {
    test('copyWith(logo: null) clears it and omitting it keeps it', () {
      final withLogo = buildCenter().copyWith(
        logo: Uint8List.fromList([9, 8, 7]),
      );

      expect(withLogo.copyWith(name: 'Renamed').logo, [9, 8, 7]);
      expect(withLogo.copyWith(logo: null).logo, isNull);
    });
  });

  group('stampSvg', () {
    test('copyWith(stampSvg: null) clears it and omitting it keeps it', () {
      final withStamp = buildCenter().copyWith(stampSvg: '<svg/>');

      expect(withStamp.copyWith(name: 'Renamed').stampSvg, '<svg/>');
      expect(withStamp.copyWith(stampSvg: null).stampSvg, isNull);
    });

    test('a different stamp makes a different center', () {
      final a = buildCenter().copyWith(stampSvg: '<svg>a</svg>');
      final b = buildCenter().copyWith(stampSvg: '<svg>b</svg>');

      expect(a, isNot(equals(b)));
    });
  });
}
