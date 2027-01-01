import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The marine life model pack (about 800 MB), the offline copies of photos
/// and videos (issue #5443), the lakes kept for offline use (issue #1511) and
/// the lake pack's list and outlines (15 MB, issue #6183) must stay out of
/// Android's Auto Backup, whose 25 MB limit they would exceed, skipping the
/// diver's whole backup. All can be downloaded again; everything else is
/// backed up as before (piece 3 of marine life identification, section 2).
void main() {
  final res = p.join('android', 'app', 'src', 'main', 'res', 'xml');
  const leftOut = [
    'species_id/pack/',
    'Submersion/media_kept/',
    'Submersion/lake_offline/',
    // Not large, but it holds this phone's installation ID and its report
    // tokens, which a second phone must not share (issue #5979).
    'problem_report/',
    'Submersion/lake_pack/',
  ];
  RegExp exclude(String path) => RegExp(
    '<exclude\\s+domain="file"\\s+path="${RegExp.escape(path)}"\\s*/>',
  );

  test('Android 11 and earlier leave out only the listed folders', () {
    final rules = File(p.join(res, 'backup_rules.xml')).readAsStringSync();
    for (final path in leftOut) {
      expect(exclude(path).allMatches(rules), hasLength(1), reason: path);
    }
    expect(rules, isNot(contains('<include')));
    expect(RegExp('<exclude').allMatches(rules), hasLength(leftOut.length));
  });

  test('Android 12 and later leave them out of backups and transfers', () {
    final rules = File(
      p.join(res, 'data_extraction_rules.xml'),
    ).readAsStringSync();
    for (final path in leftOut) {
      expect(exclude(path).allMatches(rules), hasLength(2), reason: path);
    }
    expect(rules, contains('<cloud-backup>'));
    expect(rules, contains('<device-transfer>'));
    expect(rules, isNot(contains('<include')));
    expect(RegExp('<exclude').allMatches(rules), hasLength(2 * leftOut.length));
  });

  test('the manifest names both rule files', () {
    final manifest = File(
      p.join('android', 'app', 'src', 'main', 'AndroidManifest.xml'),
    ).readAsStringSync();
    expect(manifest, contains('android:fullBackupContent="@xml/backup_rules"'));
    expect(
      manifest,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
  });
}
