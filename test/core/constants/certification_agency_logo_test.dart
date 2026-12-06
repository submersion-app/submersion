import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/enums.dart';

/// Every built-in agency that publishes a usable logo ships it (issues #5349
/// and #1648), so a missing file is caught here rather than as a broken image
/// in the app. The rest keep the letter badge: no official logo was found, or
/// only one too small or too unclear to use (see
/// docs/design/findings/2026-12-05-agency-logo-sources.md).
void main() {
  final withLogo = CertificationAgency.values.where((a) => a.hasLogo);

  test('only the agencies without a usable logo keep the badge', () {
    final without = {
      for (final a in CertificationAgency.values)
        if (!a.hasLogo) a.name,
    };
    expect(without, {
      'protec',
      'itda',
      'diwa',
      'tsa',
      'cdaa',
      'cdp',
      'fadas',
      'fassas',
      'fcas',
      'fedasub',
      'fedecas',
      'fedesub',
      'fshzh',
      'acdci',
      'adip',
      'ausi',
      'ddi',
      'hsa',
      'nasds',
      'ymcaScuba',
      'dsat',
      'pdic',
      'other',
    });
    expect(withLogo.length, 54);
  });

  test('every agency with a logo has its file', () {
    for (final agency in withLogo) {
      final asset = agency.logoAsset;
      expect(asset, 'assets/certification_agencies/${agency.name}.png');
      final file = File(p.joinAll(asset!.split('/')));
      expect(file.existsSync(), isTrue, reason: '$asset is missing');
    }
  });

  test('each logo size matches its PNG file', () {
    for (final agency in withLogo) {
      final bytes = File(
        p.joinAll(agency.logoAsset!.split('/')),
      ).readAsBytesSync();
      // A PNG's IHDR chunk holds the width and height, big-endian, at 16.
      final header = ByteData.sublistView(bytes, 16, 24);
      expect(
        agency.logoSize,
        Size(header.getUint32(0).toDouble(), header.getUint32(4).toDouble()),
        reason: agency.name,
      );
    }
  });

  test('the trademark notice names the source of every logo', () {
    final notice = File(
      p.join('assets', 'licenses', 'certification_agency_logos.txt'),
    ).readAsLinesSync();
    for (final agency in withLogo) {
      expect(
        notice.any((l) => l.startsWith('${agency.displayName} (')),
        isTrue,
        reason: '${agency.displayName} is not in the notice',
      );
    }
  });

  test('other has no logo', () {
    expect(CertificationAgency.other.logoAsset, isNull);
    expect(CertificationAgency.other.logoSize, isNull);
  });
}
