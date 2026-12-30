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
    'Failed to create site from a backup':
        'Failed to create site from a backup',
    'Creating trip': 'Creating trip',
    'Set "x" is unknown': 'Set "x" is unknown',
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
    'Photo from https://nas.example.net needs a sign-in':
        'Photo from https://[host] needs a sign-in',
    'Scan failed for media m1 (https://nas.example.net): x':
        'Scan failed for media m1 (https://[host]): x',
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

  table('encoded data', {
    'key 0123456789abcdef0123456789ABCDEF end': 'key [data] end',
    'blob iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAA/w== end':
        'blob [data] end',
    'token q7w8e9r0t1y2u3i4o5p6a7s8d9f0g1h2j3k4l5z6x7c8 end':
        'token [data] end',
  });

  group('stays as it is', () {
    for (final line in [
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
      'x@a.',
    ]) {
      test('of "$unit"', () {
        final short = fastest(unit, 6250);
        expect(fastest(unit, 50000), lessThan(short * 24));
      });
    }
  });
}
