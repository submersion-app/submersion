import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/problem_report/data/debug_log/log_masker.dart';
import 'package:submersion/features/problem_report/data/debug_log/name_matcher.dart';

const _header = '[2026-12-30T09:14:02.118] [APP] [WARN] ';

/// What becomes of [message], which may have several lines.
String masked(String message, [List<KnownName> names = const []]) {
  final entry = splitEntries('$_header$message'.split('\n')).single;
  final text = LogMasker(NameMatcher(names)).mask(entry);
  expect(text, startsWith(_header));
  return text.substring(_header.length);
}

void main() {
  void table(String rule, Map<String, String> lines) {
    group(rule, () {
      for (final MapEntry(key: line, value: expected) in lines.entries) {
        test(line.split('\n').first, () => expect(masked(line), expected));
      }
    });
  }

  table('secrets', {
    'refresh_token=abc123 failed': 'refresh_token=[REDACTED] failed',
    'GET https://ann:pw@nas.example.net/x failed':
        'GET https://[host]/[path] failed',
  });

  table('failing statements', {
    'Could not save | error: SqliteException(2067): UNIQUE constraint failed: '
            'sites.name\n'
            '  Causing statement: INSERT INTO "sites" ("id", "name") VALUES '
            '(?, ?), parameters: 0b9d, Ann\'s reef, nice, calm\n'
            '#0 dive with Ann (package:x)\n'
            'last line of a note':
        'Could not save | error: SqliteException(2067): UNIQUE constraint '
        'failed: sites.name\n'
        '  Causing statement: INSERT INTO "sites" ("id", "name") VALUES '
        '(?, ?), parameters: [values]',
    "x\n  Causing statement: UPDATE dives\n  SET notes = 'Ann''s dive' "
            "WHERE depth > 20":
        'x\n  Causing statement: UPDATE dives SET notes = [values] '
        'WHERE depth > 20',
  });

  table('names and places the app used to log', {
    'Creating buddy: Ann': 'Creating buddy: [name]',
    'Creating new buddy from import: Ann':
        'Creating new buddy from import: [name]',
    'Failed to create site: Ann at 12, reef | error: x':
        'Failed to create site: [name] | error: x',
    'Failed to find or create buddy: Ann | error: Bad':
        'Failed to find or create buddy: [name] | error: Bad',
    'Failed to create buddy group Club | error: x':
        'Failed to create buddy group [name] | error: x',
    'Failed to search dive summaries: ann | error: x':
        'Failed to search dive summaries: [name] | error: x',
    'Creating tank preset: Ann 12 for diver: d1':
        'Creating tank preset: [name] for diver: d1',
    'Created requirement r1 (Swim (Ann)) for course: c1':
        'Created requirement r1 ([name]) for course: c1',
    'Imported dive role r1 (Leader)': 'Imported dive role r1 ([name]',
    'Renamed dive role r1 to Leader': 'Renamed dive role r1 to [name]',
    'Merged custom agency a1 into Club': 'Merged custom agency a1 into [name]',
    'Applied template "Ann" (3 requirements) to course: c1':
        'Applied template "[name]" (3 requirements) to course: c1',
    'Tag "Ann" already exists as t1': 'Tag "[name]" already exists as t1',
    'Renaming t1 onto "Ann" merges into t2':
        'Renaming t1 onto "[name]" merges into t2',
    'Saving CSV preset: Ann (p1)': 'Saving CSV preset: [name] (p1)',
    'Set "Ann": included sets not restored (x)':
        'Set "[name]": included sets not restored (x)',
    'Could not export "Ann" | error: x': 'Could not export "[name]" | error: x',
    'Import stopped before profile Ann | error: x':
        'Import stopped before profile [name] | error: x',
    'Scheduled notification 7 for Ann reg at 2027-01-01 09:00:00.000+0100':
        'Scheduled notification 7 for [name] at 2027-01-01 09:00:00.000+0100',
    'Failed to read peer p1 (Ann phone); cursor kept for retry':
        'Failed to read peer p1 ([name]); cursor kept for retry',
    'Native geocoded: Dahab, Sinai, Egypt': 'Native geocoded: [place]',
    'Forward geocoding address: 1 Main St':
        'Forward geocoding address: [place]',
    'Got position: 27.5, 34.5 (accuracy: 5.0m)':
        'Got position: [place] (accuracy: 5.0m)',
    'Reverse geocoding: 27.5, 34.5 (en)': 'Reverse geocoding: [place] (en)',
    'gmrt rejected at 27.5,-34.5: knownFraction 0.1':
        'gmrt rejected at [position]: knownFraction 0.1',
    'Sea area table: Bodensee': 'Sea area table: [place]',
    'Natural layer: Walensee': 'Natural layer: [place]',
    'Natural layer: no water feature': 'Natural layer: no water feature',
    'warmKnownSites: warming lake Lago di Lugano (12 tile(s))':
        'warmKnownSites: warming lake [place] (12 tile(s))',
    'warmKnownSites: cancelled before lake Walensee':
        'warmKnownSites: cancelled before lake [place]',
    '3 lake tiles of walensee do not decode in the archive; left out':
        '3 lake tiles of [place] do not decode in the archive; left out',
    'getGrid(47.12,-9.20@8000v6@near:Lago Maggiore:3) degraded to null | '
            'error: x':
        'getGrid([position]) degraded to null | error: x',
    'cache bookkeeping for 47.12,9.20@8000v6 failed | error: x':
        'cache bookkeeping for [position] failed | error: x',
    'converting tile 2734_1220 failed | error: x':
        'converting tile [position] failed | error: x',
    'tile 2734_1220 failed | error: x': 'tile [position] failed | error: x',
    'Lake imagery tile 12/2145/1434 failed | error: x':
        'Lake imagery tile [position] failed | error: x',
    'Lake tile 12/2145/1434 failed | error: x':
        'Lake tile [position] failed | error: x',
    'swissbathy3d fetch failed | error: BathymetryFetchException: 2 of 4 tiles '
            'in span failed transiently E[2734..2735] N[1220..1221]: '
            '2734_1220, 2735_1220':
        'swissbathy3d fetch failed | error: BathymetryFetchException: 2 of 4 '
        'tiles in span failed transiently [position]',
    'no swissBATHY3D tiles for tile range E[2734..2735] N[1220..1221]':
        'no swissBATHY3D tiles for tile range [position]',
    'Failed to create site from a backup':
        'Failed to create site from a backup',
    'Creating trip': 'Creating trip',
    'Set "x" is unknown': 'Set "x" is unknown',
  });

  table('IDs made from a name, which stay in a log after the record is gone', {
    'Created dive type with id: anna_smith for diver: d1':
        'Created dive type with id: [name] for diver: d1',
    'Deleted dive type: anna_smith': 'Deleted dive type: [name]',
    'Failed to delete tank preset: anna_smith | error: x':
        'Failed to delete tank preset: [name] | error: x',
    'Failed to get tank preset by id: anna_smith | error: x':
        'Failed to get tank preset by id: [name] | error: x',
    'Set dive type visibility: anna_smith': 'Set dive type visibility: [name]',
    'Failed to check if dive type is in use: anna_smith | error: x':
        'Failed to check if dive type is in use: [name] | error: x',
    'Failed to set the dive types of site type anna_smith | error: x':
        'Failed to set the dive types of site type [name] | error: x',
    'Logged deletion: diveTypes/anna_smith':
        'Logged deletion: diveTypes/[name]',
    'Resolving conflict for tankPresets/anna_smith with keepLocal':
        'Resolving conflict for tankPresets/[name] with keepLocal',
    'Failed to merge siteTypes record anna_smith | error: x':
        'Failed to merge siteTypes record [name] | error: x',
    'Failed to parse conflict data for anna_smith | error: x':
        'Failed to parse conflict data for [name] | error: x',
    'Logged deletion: buddies/0b9d7c1e-5a6f-4b1c-8d2e-3f4a5b6c7d8e':
        'Logged deletion: buddies/0b9d7c1e-5a6f-4b1c-8d2e-3f4a5b6c7d8e',
    'Failed to parse conflict data for 0b9d7c1e-5a6f-4b1c-8d2e-3f4a5b6c7d8e':
        'Failed to parse conflict data for '
        '0b9d7c1e-5a6f-4b1c-8d2e-3f4a5b6c7d8e',
  });

  table('files, folders and servers the app used to log without quotes', {
    'Could not store the imported file Reef with Ann.fit; the import continues '
            'without a resync path for it | error: x':
        'Could not store the imported file [file].fit; the import continues '
        'without a resync path for it | error: x',
    'Could not read Reef with Ann.json as a Suunto export | error: x':
        'Could not read [file].json as a Suunto export | error: x',
    'Could not read Reef with Ann.fit: x': 'Could not read [file].fit: x',
    'Could not attach remote photo Ann at the reef.jpg: boom':
        'Could not attach remote photo [file].jpg: boom',
    'Failed to attach bundled photo Trip 1/Ann at the reef.jpg: boom':
        'Failed to attach bundled photo [folder]/[file].jpg: boom',
    'Restore from file completed: Ann and Bob.sbe':
        'Restore from file completed: [file].sbe',
    'Restore from file completed: Ann v1.of Bob':
        'Restore from file completed: [file]',
    'Starting restore from file: /Users/ann/With Bob/a b.sbe (mode: x)':
        'Starting restore from file: [folder]/[file].sbe (mode: x)',
    'Keyed open of Ann and Bob.db failed | error: x':
        'Keyed open of [file].db failed | error: x',
    'Adopted /Volumes/NAS/Dives with Ann without a security-scoped bookmark; x':
        'Adopted [folder] without a security-scoped bookmark; x',
    'Could not bookmark /Users/ann/Dives with Ann: x':
        'Could not bookmark [folder]: x',
    'Failed sweeping .tmp files in /Users/ann/Dives with Ann | error: x':
        'Failed sweeping .tmp files in [folder] | error: x',
    'Restore from file completed: Trip: Ann Lee.db':
        'Restore from file completed: [file].db',
    'Starting restore from file: /mnt/Trip: Ann/a b.db (mode: x)':
        'Starting restore from file: [folder]/[file].db (mode: x)',
    'Keyed open of Trip: Ann failed | error: x':
        'Keyed open of [file] failed | error: x',
    'Could not move /mnt/Trip: Ann/Bob | error: x':
        'Could not move [folder] | error: x',
    'Could not read Trip: Ann Lee.fit: x': 'Could not read [file].fit: x',
    'Restore from file completed: submersion_backup_2026-12-30_091402.db':
        'Restore from file completed: '
        'submersion_backup_2026-12-30_091402.db',
    "Watched root missing: /Users/ann/Ann's photos/Bob's dives":
        'Watched root missing: [folder]',
    'Repair scan failed under /mnt/Red Sea; with Bob: x':
        'Repair scan failed under [folder]: x',
    'Hash budget spent under /mnt/Ann & Bob; the rest is picked up next pass':
        'Hash budget spent under [folder]; the rest is picked up next pass',
    'Creating media: /mnt/Red Sea with Bob/turtle, big.jpg':
        'Creating media: [folder]/[file].jpg',
    'Failed to create media: IMG with Ann | error: x':
        'Failed to create media: [file] | error: x',
    'Relocated 3 media rows from /mnt/Ann Lee to /mnt/Bob Lee':
        'Relocated 3 media rows from [folder]',
    'Failed to relocate media rows from /mnt/Ann Lee | error: x':
        'Failed to relocate media rows from [folder] | error: x',
    'Failed to attach imported file /Users/ann/Dive Trips/Red Sea with Bob: x':
        'Failed to attach imported file [folder]: x',
    'Failed to attach imported photo /mnt/Ann Lee/a b.jpg: x':
        'Failed to attach imported photo [folder]/[file].jpg: x',
    'Skipping already-linked /mnt/Ann Lee/a, b.jpg for dive d1':
        'Skipping already-linked [folder]/[file].jpg for dive d1',
    'Skipping already-linked /mnt/Ann Lee': 'Skipping already-linked [folder]',
    'Could not read metadata for /mnt/Ann Lee: x':
        'Could not read metadata for [folder]: x',
    'localPath did not open (noSuchFile), falling back to bookmark: '
            '/mnt/With Ann [item m1] | error: x':
        'localPath did not open (noSuchFile), falling back to bookmark: '
        '[folder] [item m1] | error: x',
    'Could not remove the thumbnail of /mnt/Ann Lee | error: x':
        'Could not remove the thumbnail of [folder] | error: x',
    'A linked file did not answer in time: /mnt/With Ann':
        'A linked file did not answer in time: [folder]',
    'A video file did not open in time: /mnt/With Ann/a b.mp4':
        'A video file did not open in time: [folder]/[file].mp4',
    'Frame extraction failed for /mnt/With Ann | error: x':
        'Frame extraction failed for [folder] | error: x',
    'Could not delete a share copy /mnt/With Ann/a b.jpg.tmp | error: x':
        'Could not delete a share copy [folder]/[file].tmp | error: x',
    'Could not remove copied scan /mnt/Ann Lee after 3 attempts | error: x':
        'Could not remove copied scan [folder] after 3 attempts | error: x',
    'Unexpected error while removing copied scan /mnt/Ann Lee | error: x':
        'Unexpected error while removing copied scan [folder] | error: x',
    'Could not exclude /mnt/Ann Lee from backup | error: x':
        'Could not exclude [folder] from backup | error: x',
    'Could not read a dive log at /mnt/Ann Lee/a.db: x':
        'Could not read a dive log at [folder]/[file].db: x',
    'Dive log at /mnt/Ann Lee is in iCloud only; downloading it':
        'Dive log at [folder] is in iCloud only; downloading it',
    'Startup stopped before opening: dive log at /mnt/Ann Lee is missing':
        'Startup stopped before opening: dive log at [folder] is missing',
    'Headless run skipped: no readable database at /mnt/Ann Lee '
            '(custom location: true). Not creating one.':
        'Headless run skipped: no readable database at [folder] '
        '(custom location: true). Not creating one.',
    'Restore source not found at /mnt/Ann Lee; the live database was left x':
        'Restore source not found at [folder]; the live database was left x',
    'Deleted local file: /mnt/With Ann': 'Deleted local file: [folder]',
    'Failed to delete backup file at /mnt/With Ann (continuing) | error: x':
        'Failed to delete backup file at [folder] (continuing) | error: x',
    'Could not read the size of the preserved newer database at /mnt/With Ann; '
            'recording it as 0 bytes':
        'Could not read the size of the preserved newer database at [folder]; '
        'recording it as 0 bytes',
    'Could not register the preserved newer database; the .db is on disk at '
            '/mnt/With Ann | error: x':
        'Could not register the preserved newer database; the .db is on disk '
        'at [folder] | error: x',
    'Pre-migration backup registration failed; .db is on disk at /mnt/With Ann':
        'Pre-migration backup registration failed; .db is on disk at [folder]',
    'Push of 4096 bytes to git.example.net failed after 1.2 s | error: x':
        'Push of 4096 bytes to [host] failed after 1.2 s | error: x',
    'GET ann-dives: attempt 1 of 3 failed after 30.0 s: timed out':
        'GET [file]: attempt 1 of 3 failed after 30.0 s: timed out',
    'PUT Ann Lee/dives.json (418 bytes): attempt 2 of 3 failed after 1.0 s: x':
        'PUT [folder]/[file].json (418 bytes): attempt 2 of 3 failed after '
        '1.0 s: x',
    "PUT /dav/Ann's/dives.json: attempt 1 of 3 failed after 1.0 s: x":
        'PUT [folder]/[file].json: attempt 1 of 3 failed after 1.0 s: x',
    'Cached photo from nas.example.net not read: x':
        'Cached photo from [host] not read: x',
    'Could not read the file size: x': 'Could not read the file size: x',
    'WebDAV probe succeeded for nas.example.net':
        'WebDAV probe succeeded for [host]',
    'S3 probe succeeded for bucket anns-photos':
        'S3 probe succeeded for bucket [name]',
    'Photo from nas.example.net needs a sign-in':
        'Photo from [host] needs a sign-in',
    'Photo from www.dropbox.com needs a sign-in':
        'Photo from www.dropbox.com needs a sign-in',
    'Photo from 192.168.1.20 needs a sign-in':
        'Photo from [address] needs a sign-in',
    'Header lookup failed for nas.example.net: x':
        'Header lookup failed for [host]: x',
    'Video download refused for nas.example.net: HTTP 500, text/html':
        'Video download refused for [host]: HTTP 500, text/html',
    'Scan failed for media m1 (nas.example.net): x':
        'Scan failed for media m1 ([host]): x',
    'Video link for nas.example.net:9000/bucket/a1 signed for region x':
        'Video link for [host]/[path] signed for region x',
    'Backup completed: Kona with Ann Lee.db (1.2 MB)':
        'Backup completed: [file].db (1.2 MB)',
    'Automatic backup completed: Kona with Ann Lee.db (location: local)':
        'Automatic backup completed: [file].db (location: local)',
    'Export completed: Kona trip with Ann Lee.db':
        'Export completed: [file].db',
    'Temp export completed: Ann (old).db': 'Temp export completed: [file].db',
    'Encrypted temp export completed: Ann Lee.sbe':
        'Encrypted temp export completed: [file].sbe',
    'Starting restore from: Ann Lee.db (mode: replace)':
        'Starting restore from: [file].db (mode: replace)',
    'Restore completed from: Ann Lee.db': 'Restore completed from: [file].db',
    'Re-encrypt unsupported for non-filesystem backup: Ann Lee.db':
        'Re-encrypt unsupported for non-filesystem backup: [file].db',
    'Re-encrypt: old plaintext .db could not be deleted, still on disk: '
            'Ann Lee.db | error: x':
        'Re-encrypt: old plaintext .db could not be deleted, still on disk: '
        '[file].db | error: x',
    'Re-encrypt: old cloud object could not be deleted, still present: '
            'Ann Lee.db | error: x':
        'Re-encrypt: old cloud object could not be deleted, still present: '
        '[file].db | error: x',
    'Re-encrypt: extra copy could not be replaced: Ann Lee.db | error: x':
        'Re-encrypt: extra copy could not be replaced: [file].db | error: x',
    'Re-encrypt failed for Ann Lee.db | error: x':
        'Re-encrypt failed for [file].db | error: x',
    'Repointing moved backup record: Ann Lee.db':
        'Repointing moved backup record: [file].db',
    'Pruning stale backup record: Ann Lee.db':
        'Pruning stale backup record: [file].db',
    'Deleting backup: Ann Lee': 'Deleting backup: [file]',
    'Backup deleted: Ann Lee.db': 'Backup deleted: [file].db',
    'Finishing the copies of Ann Lee.db': 'Finishing the copies of [file].db',
    'Failed to prune local copy of Ann Lee.db; will retry | error: x':
        'Failed to prune local copy of [file].db; will retry | error: x',
    'Failed to prune old backup Ann Lee.db; will retry next time | error: x':
        'Failed to prune old backup [file].db; will retry next time | error: x',
    'Failed to delete pruned cloud backup Ann Lee.db | error: x':
        'Failed to delete pruned cloud backup [file].db | error: x',
    'Backup Ann Lee.db not removed; retried next prune | error: x':
        'Backup [file].db not removed; retried next prune | error: x',
    'Orphan pin marker Ann Lee.pin not removed: x':
        'Orphan pin marker [file] not removed: x',
    'Pruned backup kept for the next prune, the account of a copy could not '
            'be looked up: Ann Lee.db | error: x':
        'Pruned backup kept for the next prune, the account of a copy could '
        'not be looked up: [file].db | error: x',
    'Extra backup copy left in an account this device cannot reach: Ann Lee.db':
        'Extra backup copy left in an account this device cannot reach: [file].db',
    'Old main backup copy not deleted: Ann Lee.db | error: x':
        'Old main backup copy not deleted: [file].db | error: x',
    'Kept local file another backup still uses: /mnt/Ann\'s dives/a b.db':
        'Kept local file another backup still uses: [folder]/[file].db',
    'Refused to reclaim Ann Lee.db': 'Refused to reclaim [file].db',
    'Could not reclaim Ann Lee.db: x': 'Could not reclaim [file].db: x',
    'Export completed: submersion_backup_2026-12-30_091402.db':
        'Export completed: submersion_backup_2026-12-30_091402.db',
  });

  table('files, folders and servers as the app logs them now', {
    'Restore from file completed: "Ann and Bob.sbe"':
        'Restore from file completed: "[file].sbe"',
    'Could not bookmark "/Users/ann/Dives with Ann": x':
        'Could not bookmark "[folder]": x',
    'Restore from file completed: "Ann and Carla"':
        'Restore from file completed: "[file]"',
    'Restore from file completed: "Ann and Carla.2026-12"':
        'Restore from file completed: "[file]"',
    'Restore from file completed: "Trip: 12" reef with Ann"':
        'Restore from file completed: "[file]"',
    'Restore from file completed: "submersion_backup_2026-12-30_091402.db"':
        'Restore from file completed: '
        '"submersion_backup_2026-12-30_091402.db"',
    'Keyed open of "Backup of Carla" failed | error: x':
        'Keyed open of "[file]" failed | error: x',
    'Starting restore from file: "/Users/ann/With Bob/Ann" (mode: x)':
        'Starting restore from file: "[folder]" (mode: x)',
    'Could not attach remote photo "Carla at the reef": boom':
        'Could not attach remote photo "[file]": boom',
    'Failed to attach bundled photo "Trip/Carla at reef": boom':
        'Failed to attach bundled photo "[folder]": boom',
    'Could not read "Reef with Ann" as a Suunto export | error: x':
        'Could not read "[file]" as a Suunto export | error: x',
    'Could not read "Reef with Ann.fit": x': 'Could not read "[file].fit": x',
    "Watched root missing: \"/Users/ann/Ann's photos; Bob's dives\"":
        'Watched root missing: "[folder]"',
    'Relocated 3 media rows: "/mnt/Ann Lee" is now "/mnt/Bob Lee/a b.jpg"':
        'Relocated 3 media rows: "[folder]" is now "[folder]/[file].jpg"',
    'Failed to attach imported file "/mnt/Red Sea with Bob": x':
        'Failed to attach imported file "[folder]": x',
    'Skipping already-linked "/mnt/Ann Lee/a, b.jpg" for dive d1':
        'Skipping already-linked "[folder]/[file].jpg" for dive d1',
    'Startup stopped before opening: dive log at "/mnt/Ann Lee" is missing':
        'Startup stopped before opening: dive log at "[folder]" is missing',
    'Photo from https://nas.example.net needs a sign-in':
        'Photo from https://[host] needs a sign-in',
    'Scan failed for media m1 (https://nas.example.net): x':
        'Scan failed for media m1 (https://[host]): x',
    'Export completed: "Kona trip with Ann Lee"': 'Export completed: "[file]"',
    'Backup "Ann Lee.db" not removed; retried next prune | error: x':
        'Backup "[file].db" not removed; retried next prune | error: x',
    'Could not reclaim "Ann: Lee.db": x': 'Could not reclaim "[file].db": x',
  });

  table('devices nearby that are no dive computers', {
    'Unmatched peripheral 3F2504E0-4F89-11D3-9A0C-0305E82C3301 '
            '(Ann Smith\u2019s iPhone)':
        'Unmatched peripheral 3F2504E0-4F89-11D3-9A0C-0305E82C3301 ([name])',
    'Unmatched device AA:BB:CC:DD:EE:FF (Ann (kitchen) TV) rssi=-60':
        'Unmatched device [address] ([name]) rssi=-60',
    'Unmatched peripheral 3F2504E0-4F89-11D3-9A0C-0305E82C3301 (Ann\nSmith)':
        'Unmatched peripheral 3F2504E0-4F89-11D3-9A0C-0305E82C3301 ([name]\n'
        '[1 line left out]',
    'Unnamed device AA:BB:CC:DD:EE:FF rssi=-60 (no advertised name; x)':
        'Unnamed device [address] rssi=-60 (no advertised name; x)',
  });

  table('serial numbers of computers that are not in the logbook', {
    "AA:BB:CC:DD:EE:FF reported serial 7A8B9C0D, not the saved computer's":
        "[address] reported serial [serial], not the saved computer's",
    'Device info: serial=1234567890, firmware=93, reported=Perdix 2':
        'Device info: serial=[serial], firmware=93, reported=Perdix 2',
    'Device info: serial=0 firmware=93 clockSync=not_requested':
        'Device info: serial=0 firmware=93 clockSync=not_requested',
    'Garmin MTP serial 0000c7067d17 is unit ID 3339091223':
        'Garmin MTP serial [serial] is unit ID [serial]',
    'Not recording AA:BB:CC:DD:EE:FF for Teric: it reported serial 12345678, '
            'the record holds 7A8B9C0D':
        'Not recording [address] for Teric: it reported serial [serial], '
        'the record holds [serial]',
    'Finding the transmitter item for serial ABCDEF failed | error: x':
        'Finding the transmitter item for serial [serial] failed | error: x',
    'Failed to register imported dive computer for "serial:sn 12-34"; its x':
        'Failed to register imported dive computer for "serial:[serial]"; '
        'its x',
    'Computer match: none and no serial reported after the download':
        'Computer match: none and no serial reported after the download',
    'Opening serial port 3 for a serial computer':
        'Opening serial port 3 for a serial computer',
  });

  table('serial numbers in the name a computer advertises', {
    'Matched device AA:BB:CC:DD:EE:FF (EON Core 1234567) rssi=-60 -> Suunto '
            'EON Core (0)':
        'Matched device [address] (EON Core [serial]) rssi=-60 -> Suunto '
        'EON Core (0)',
    'Matched peripheral 3F2504E0-4F89-11D3-9A0C-0305E82C3301 (FQ001124) -> '
            'Aqualung i300C (17992)':
        'Matched peripheral 3F2504E0-4F89-11D3-9A0C-0305E82C3301 '
        '(FQ[serial]) -> Aqualung i300C (17992)',
    'Model-code matched FQ001124 as 0x4648':
        'Model-code matched FQ[serial] as 0x4648',
    'Discovered EON Core 1234567 (AA:BB:CC:DD:EE:FF) as Suunto EON Core':
        'Discovered EON Core [serial] ([address]) as Suunto EON Core',
    'Peripheral resolved: 3F2504E0-4F89-11D3-9A0C-0305E82C3301 (FQ001124)':
        'Peripheral resolved: 3F2504E0-4F89-11D3-9A0C-0305E82C3301 '
        '(FQ[serial])',
    'nativeDownloadRun: vendor=Aqualung product=i300C model=17992 '
            'name=FQ001124 syncClock=false':
        'nativeDownloadRun: vendor=Aqualung product=i300C model=17992 '
        'name=FQ[serial] syncClock=false',
    'ioctl BLE_GET_NAME -> FQ001124': 'ioctl BLE_GET_NAME -> FQ[serial]',
    'No address on this device for Core; downloading from the only EON Core '
            'seen, EON Core 1234567 (AA:BB:CC:DD:EE:FF)':
        'No address on this device for Core; downloading from the only EON '
        'Core seen, EON Core [serial] ([address])',
  });

  test('a serial number in the logbook keeps its own label', () {
    expect(
      masked('it reported serial 7A8B9C0D, the record holds 11223344', const [
        (kind: NameKind.computer, text: '7A8B9C0D'),
      ]),
      'it reported serial [computer 1], the record holds [serial]',
    );
  });

  table('branches and folders the diver chose for the sync', {
    'Git branch ann-dives opened': 'Git branch [name] opened',
    'Git branch submersion-sync opened': 'Git branch submersion-sync opened',
    'Rebuilding the damaged file index on ann-dives from its tree: x':
        'Rebuilding the damaged file index on [name] from its tree: x',
    'x | error: GitException(conflict): The branch ann-dives already holds '
            'other content.':
        'x | error: GitException(conflict): The branch [name] already holds '
        'other content.',
    'The branch ann/dives holds a commit or folder Submersion cannot read.':
        'The branch [name] holds a commit or folder Submersion cannot read.',
    'The file index on the branch ann-dives is from a newer version.':
        'The file index on the branch [name] is from a newer version.',
    "x [cannot lock ref 'refs/heads/ann-dives']":
        "x [cannot lock ref 'refs/heads/[name]']",
    'x | error: CloudStorageException: Could not create the folder '
            '"Ann Lee/dives" on the WebDAV server. (MKCOL '
            '/remote.php/dav/files/ann/Ann%20Lee/dives/ made no collection)':
        'x | error: CloudStorageException: Could not create the folder '
        '"[folder]" on the WebDAV server. (MKCOL [folder] made no collection)',
    'Could not create the folder "Ann" on the WebDAV server.':
        'Could not create the folder "[folder]" on the WebDAV server.',
    'S3 returned no UploadId for "Ann Lee/smv1/objects/ab/ab12"':
        'S3 returned no UploadId for "[folder]"',
    'File not found in S3: Ann Lee dives/submersion-sync/a.json':
        'File not found in S3: [folder]/[file].json',
    'Download failed: CloudStorageException: File not found in S3: Ann Lee/a1 '
            '(CloudStorageException: File not found in S3: Ann Lee/a1)':
        'Download failed: CloudStorageException: File not found in S3: '
        '[folder] (CloudStorageException: File not found in S3: [folder])',
  });

  table('lines that continue an entry', {
    'Bad row | error: FormatException: Unexpected character\nAnn, 20 m\n   ^':
        'Bad row | error: FormatException: Unexpected character\n'
        '[2 lines left out]',
    'Bad row\nAnn':
        'Bad row\n'
        '[1 line left out]',
    'Boom\n'
            '#0      Importer.run (package:submersion/core/run.dart:12:3)\n'
            '<asynchronous suspension>\n'
            'Ann said\n'
            '#1      main (dart:async/zone.dart:1399:13)':
        'Boom\n'
        '#0      Importer.run (package:submersion/core/run.dart:12:3)\n'
        '<asynchronous suspension>\n'
        '[1 line left out]\n'
        '#1      main (dart:async/zone.dart:1399:13)',
    'Boom\n#1 dive with Ann (great)': 'Boom\n[1 line left out]',
    'Boom\n\tat app.submersion.Main.run(Main.kt:12)':
        'Boom\n\tat app.submersion.Main.run(Main.kt:12)',
    'Boom\n#0 f (file:///Users/ann/app/lib/a.dart:1:2)':
        'Boom\n#0 f (file:[folder])',
  });

  table('email addresses', {
    'Signed in as ann.smith+dive@mail.example.org.': 'Signed in as [email].',
    'Signed in as jörg@bücher.example': 'Signed in as [email]',
  });

  table('positions', {
    'Fix at 20.51234, -87.31234 ok': 'Fix at [position] ok',
    'lat: 20.5, lon: -87.3': 'lat: [position], lon: [position]',
    '{latitude: 20.5, "longitude": -87.3}':
        '{latitude: [position], "longitude": [position]}',
    'exitLatitude=20 ok': 'exitLatitude=[position] ok',
    'LatLng(latitude:20.512, longitude:-87.312)':
        'LatLng(latitude:[position], longitude:[position])',
  });

  table('hardware and network addresses', {
    'Found AA:BB:CC:dd:ee:ff': 'Found [address]',
    'Found AA-BB-CC-DD-EE-FF.': 'Found [address].',
    'refused, address = 192.168.1.20, port = 52000':
        'refused, address = [address], port = 52000',
    'to /192.168.1.20:443': 'to /[address]:443',
    'peer fe80::1c2b:3aff:fe4d:5e6f%en0 gone': 'peer [address] gone',
    'peer fd12:3456:789a:1:: gone': 'peer [address] gone',
    'peer fd12:3456:789a:1::: refused': 'peer [address]: refused',
    'peer fd12:3456:789a:1::/64 gone': 'peer [address]/64 gone',
    'peer [fd12:3456::]:443 gone': 'peer [[address]]:443 gone',
    'peer 1:2:3:4:5:6:7:: gone': 'peer [address] gone',
    'peer fe80::1c2b: refused': 'peer [address]: refused',
    'peer fd12:3456:789a:1:2:3:4:5: refused': 'peer [address]: refused',
    'peer ::ffff:192.0.2.1 gone': 'peer [address] gone',
    'peer 64:ff9b::192.0.2.33: refused': 'peer [address]: refused',
    'Host: fd12:3456:789a:1::': 'Host: [address]',
    'at Add::Finder and std::vector': 'at Add::Finder and std::vector',
    'ratio 12:34: done': 'ratio 12:34: done',
    'peer 2001:db8:1:2:3:4:5:6 gone': 'peer [address] gone',
  });

  table('web addresses', {
    'GET https://nas.example.net:5006/dav/ann/x.fit failed':
        'GET https://[host]/[path] failed',
    'GET https://nas.example.net.': 'GET https://[host].',
    'uri=https://www.googleapis.com/drive/v3/files/x?q=Ann)':
        'uri=https://www.googleapis.com/[path])',
    'https://report.submersion.app/v1/reports':
        'https://report.submersion.app/[path]',
    'https://annsbucket.s3.amazonaws.com/x': 'https://[host]/[path]',
    'https://evilgoogleapis.com/x': 'https://[host]/[path]',
    'asset ph://0A1B/L0/001 gone': 'asset ph://[path] gone',
    "Failed host lookup: 'nas.example.net' (OS Error)":
        "Failed host lookup: '[host]' (OS Error)",
    "Failed host lookup: 'www.googleapis.com' (OS Error)":
        "Failed host lookup: 'www.googleapis.com' (OS Error)",
    'reset, address = nas.example.net, port = 443':
        'reset, address = [host], port = 443',
    'uri=https://nas.example.net/a?lat=12.345&lon=33.1&q=Carla':
        'uri=https://[host]/[path]',
    'https://nas.example.net/12.34567,33.12345/ann@example.org/Carla':
        'https://[host]/[path]',
    'x | error: CloudStorageException: Could not reach nas.example.net. (x)':
        'x | error: CloudStorageException: Could not reach [host]. (x)',
    'Could not reach nas.': 'Could not reach [host].',
    'Could not reach 192.168.1.20.': 'Could not reach [address].',
    'Could not reach api.github.com.': 'Could not reach api.github.com.',
    'Could not reach the server': 'Could not reach the server',
    'Could not reach S3 endpoint nas.example.net (x)':
        'Could not reach S3 endpoint [host] (x)',
    'Could not reach S3 endpoint nas:9000':
        'Could not reach S3 endpoint [host]',
    'Could not reach SOCKS5 proxy nas.example.net:1080: refused':
        'Could not reach SOCKS5 proxy [host]: refused',
    'SOCKS5 proxy nas:1080 did not answer':
        'SOCKS5 proxy [host] did not answer',
    'SOCKS5 proxy closed the connection': 'SOCKS5 proxy closed the connection',
    'Proxy now EffectiveProxy(socks5 nas:1080, manual, auth: true, bypass: 0)':
        'Proxy now EffectiveProxy(socks5 [host], manual, auth: true, bypass: 0)',
    'Proxy now EffectiveProxy(http 10.0.0.2:80, system, auth: false)':
        'Proxy now EffectiveProxy(http [address]:80, system, auth: false)',
    'Proxy now EffectiveProxy(direct, system)':
        'Proxy now EffectiveProxy(direct, system)',
    'SystemProxyFixed(http nas:80, pac: false)':
        'SystemProxyFixed(http [host], pac: false)',
    'The server certificate for nas.example.net is not trusted. Open':
        'The server certificate for [host] is not trusted. Open',
    'The server certificate for nas.example.net changed since you':
        'The server certificate for [host] changed since you',
    'The certificate of nas.example.net is not trusted.':
        'The certificate of [host] is not trusted.',
    'The connection to nas.example.net dropped.':
        'The connection to [host] dropped.',
    'CloudStorageException: Bucket "anns-dive-photos" not found':
        'CloudStorageException: Bucket "[name]" not found',
    'Resolved Anns-MacBook.local': 'Resolved [host]',
  });

  table('folders and files', {
    "Cannot open file, path = '/Users/ann/My Dives/Cozumel trip.fit' (OS)":
        "Cannot open file, path = '[folder]/[file].fit' (OS)",
    "path = '/Users/ann/Ann's dives/x.fit' (OS)":
        "path = '[folder]/[file].fit' (OS)",
    'Reading /Users/ann/Library/Application Support/app.submersion/a.fit now':
        'Reading [folder]/[file].fit now',
    'Reading /Users/ann/My Dives/Cozumel day 2.fit failed':
        'Reading [folder]/[file].fit failed',
    'Opened /var/mobile/Containers/Data/Application/1F/Documents/submersion.db':
        'Opened [folder]/submersion.db',
    'Opened /data/user/0/app.submersion/cache/IMG_20261230.jpg':
        'Opened [folder]/[file].jpg',
    'Folder /storage/emulated/0/Dives gone': 'Folder [folder] gone',
    'Folder ~/Dives/2026 gone': 'Folder [folder] gone',
    r'Opened C:\Users\Ann Smith\Documents\a b.uddf ok':
        'Opened [folder]/[file].uddf ok',
    r'Opened \\nas\ann\dives.csv ok': 'Opened [folder]/[file].csv ok',
    'Opened /home/ann/dives.csv, then more':
        'Opened [folder]/[file].csv, then more',
    'Opened file:///Users/ann/Cozumel%20trip.fit':
        'Opened file:[folder]/[file].fit',
    'Opened content://com.android.providers/document/raw%3A1':
        'Opened content:[folder]',
    'Upload "Ann trip/Cozumel day.jpg"': 'Upload "[folder]/[file].jpg"',
    'Upload media/ann/x.jpg': 'Upload [folder]/[file].jpg',
    'Parsing "Cozumel trip.fit"': 'Parsing "[file].fit"',
    "Parsing 'Ann's trip.odd'": "Parsing '[file].odd'",
    'Parsing cozumel.fit': 'Parsing [file].fit',
    'Opened submersion.log and submersion_backup_2026-12-30_091402.db':
        'Opened submersion.log and submersion_backup_2026-12-30_091402.db',
    'Opened submersion_backup_2026-12-30_091402_Anns-Mac.db':
        'Opened [file].db',
    'Opened 0b9d7c1e-5a6f-4b1c-8d2e-3f4a5b6c7d8e.jpg':
        'Opened 0b9d7c1e-5a6f-4b1c-8d2e-3f4a5b6c7d8e.jpg',
  });

  // How Apple, Windows and others set a name apart, by language.
  table('names in typographic quotes', {
    'The file “Dive with Ann Smith.jpg” couldn’t be opened.':
        'The file “[file].jpg” couldn’t be opened.',
    'You can’t save “submersion.db” in the folder “Ann Smith”.':
        'You can’t save “submersion.db” in the folder “[name]”.',
    'Die Datei „Tauchen mit Ann.fit“ im Ordner „Ann“ fehlt':
        'Die Datei „[file].fit“ im Ordner „[name]“ fehlt',
    'Le fichier « Ann à Dahab.jpg » est absent':
        'Le fichier «[file].jpg» est absent',
    'Filen ”Ann Berg” saknas': 'Filen ”[name]” saknas',
    'Bestand ‘Ann’s duik.jpg’ ontbreekt': 'Bestand ‘[file].jpg’ ontbreekt',
    '「Ann の写真」が見つかりません': '「[name]」が見つかりません',
    'Copy “/Users/ann/Red Sea with Bob” failed': 'Copy “[folder]” failed',
    'It couldn’t open; it wasn’t there': 'It couldn’t open; it wasn’t there',
  });

  table('paths and addresses with characters that often end one', {
    'FileNotFoundException: /storage/emulated/0/Dive with Ann: open failed: '
            'ENOENT (No such file or directory)':
        'FileNotFoundException: [folder]: open failed: '
        'ENOENT (No such file or directory)',
    "GET https://nas.example.net/Ann's%20photos/x.jpg failed":
        'GET https://[host]/[path] failed',
    "GET 'https://nas.example.net/x' failed":
        "GET 'https://[host]/[path]' failed",
  });

  table('encoded data', {
    'key 0123456789abcdef0123456789ABCDEF end': 'key [data] end',
    'blob iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAA/w== end':
        'blob [data] end',
    'token q7w8e9r0t1y2u3i4o5p6a7s8d9f0g1h2j3k4l5z6x7c8 end':
        'token [data] end',
  });

  group('stays as it is', () {
    for (final line in [
      'Transfer: 12 dives in 184.3 s; 20481 reads (12345678 bytes, 3 timed '
          'out) took 170.2 s, slowest reply 1.9 s; 5120 writes (1048576 '
          'bytes) took 4.1 s; pauses 0.5 s',
      'Saved dive 0b9d7c1e-5a6f-4b1c-8d2e-3f4a5b6c7d8e',
      'Session start: Submersion 1.9.0.138 | macos 27.3.0 | locale de_DE.UTF-8',
      'Chrome/120.0.0.0 on version 10.0.0.1',
      'Took 12:30:45 on 2026-12-30T09:14:02.118Z',
      'Depth 32.415 m, 1.4 bar, 3 of 12 dives, 48 % done',
      'Read 1024 bytes from /dev and then a/b or n/a',
      'HTTP 503 for image/jpeg in Europe/Berlin',
      'Index idx_dive_computer_download_repository_events_by_time rebuilt',
      'Index idx_dive_computer_download_repository_events_v2_by_time rebuilt',
      "type 'Null' is not a subtype of type 'String' in type cast",
      'Service 0000fefb-0000-1000-8000-00805f9b34fb, char 2',
    ]) {
      test(line, () => expect(masked(line), line));
    }
  });

  test('names go last and leave time, IDs and placeholders alone', () {
    const id = '0b9d7c1e-5a6f-4b1c-8d2e-3f4a5b6c7d8e';
    const names = [
      (kind: NameKind.site, text: 'APP'),
      (kind: NameKind.person, text: 'email'),
      (kind: NameKind.person, text: '5a6f'),
      (kind: NameKind.site, text: 'Error'),
    ];
    expect(
      masked('app error for ann@example.org in $id', names),
      '[site 1] [site 2] for [email] in $id',
    );
  });

  test('a log that starts within an entry loses those lines', () {
    final entries = splitEntries(['a note', 'more', '${_header}ok']);
    final masker = LogMasker(NameMatcher(const []));
    expect(entries.map(masker.mask), ['[2 lines left out]', '${_header}ok']);
  });

  // Compares two lengths instead of setting a time limit, which a busy
  // machine breaks: 8 times the text takes 8 times as long, or 64 times if a
  // rule starts over at every character.
  group('a very long line takes no longer than its length', () {
    int microseconds(String unit, int length) {
      final line = unit * (length ~/ unit.length);
      final watch = Stopwatch()..start();
      masked(line);
      return watch.elapsedMicroseconds;
    }

    // Load only ever slows a run down, so the fastest one is the truest.
    int fastest(String unit, int length) =>
        [for (var i = 0; i < 3; i++) microseconds(unit, length)].reduce(min);

    for (final unit in [
      'a',
      "'a",
      '/',
      '/a',
      '"',
      "'",
      'a.',
      '@',
      '1:',
      'a/b ',
      'A1',
      r'\',
      '[',
      ' ',
      '-',
      ':',
      '1.',
      '“a',
      'a:: ',
      'a::',
      '‘a’a',
      'E[1..2] ',
      'a://b:',
      '/a: open failed: ',
      'x@a.',
      'Unmatched device x (a',
      'serial 1',
      'refs/heads/a',
      'File not found in S3: )',
      'Could not create the folder "a',
    ]) {
      test('of "$unit"', () {
        final short = fastest(unit, 6250);
        expect(fastest(unit, 50000), lessThan(short * 24));
      });
    }
  });
}
