import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/enums.dart';

/// The original built-in agencies ship a logo (issue #5349), so a missing
/// file is caught here rather than as a broken image in the app. Agencies
/// added in issue #1648 have none yet.
void main() {
  final withLogo = CertificationAgency.values.where((a) => a.hasLogo);

  test('the fifteen original agencies have logos', () {
    expect(withLogo.length, 15);
    expect(withLogo, isNot(contains(CertificationAgency.other)));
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

  test('other has no logo', () {
    expect(CertificationAgency.other.logoAsset, isNull);
    expect(CertificationAgency.other.logoSize, isNull);
  });
}
