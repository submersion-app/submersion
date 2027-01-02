import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/problem_report/data/debug_log/log_masker.dart';
import 'package:submersion/features/problem_report/data/debug_log/name_matcher.dart';

const _header = '[2026-12-30T09:14:02.118] [APP] [WARN] ';

/// What becomes of [message] with an empty logbook.
String masked(String message) {
  final entry = splitEntries('$_header$message'.split('\n')).single;
  return LogMasker(NameMatcher(const [])).mask(entry).substring(_header.length);
}

/// What other services and the operating system say goes into the log in their
/// own words, which may name the diver.
void main() {
  void table(String rule, Map<String, String> lines) {
    group(rule, () {
      for (final MapEntry(key: line, value: expected) in lines.entries) {
        test(line.split('\n').first, () => expect(masked(line), expected));
      }
    });
  }

  table('devices on USB that are no dive computer', {
    "HID 0x004C:0x0269 'Mary Smith's Magic Mouse' is not this dive computer":
        "HID 0x004C:0x0269 '[name]' is not this dive computer",
    "HID 0x05AC:0x0342 'Keyboard' is not this dive computer":
        "HID 0x05AC:0x0342 '[name]' is not this dive computer",
    "HID 0x05AC:0x0342 '' is not this dive computer":
        "HID 0x05AC:0x0342 '' is not this dive computer",
    "HID 0x1493:0x0030 'EON Core' matched the selected model":
        "HID 0x1493:0x0030 'EON Core' matched the selected model",
    'Garmin MTP: 2 device(s) found: Mary, (my) watch (serial 3412345678), '
            'fenix (serial unknown)':
        'Garmin MTP: 2 device(s) found: [name] (serial [serial]), '
        '[name] (serial unknown)',
    'Garmin MTP: 0 device(s) found': 'Garmin MTP: 0 device(s) found',
  });

  table('what a Git host answers', {
    'x | error: GitException(forbidden, HTTP 403): The token cannot use this '
            'repository. [Permission to mary-smith/dives.git denied to '
            'mary-smith.]':
        'x | error: GitException(forbidden, HTTP 403): The token cannot use '
        'this repository. [answer: denied]',
    'Sync failed: GitException(server): The Git host refused the push. '
            '[mary-smith: see mary-smith/dives]':
        'Sync failed: GitException(server): The Git host refused the push. '
        '[answer]',
    'GitException(staleTip): The Git host refused the push. '
            '[non-fast-forward]':
        'GitException(staleTip): The Git host refused the push. '
        '[non-fast-forward]',
    'GitException(protectedBranch): The Git host refused the push. '
            '[pre-receive hook declined: GitLab: You are not allowed to push '
            'code to protected branches of mary-smith/dives.]':
        'GitException(protectedBranch): The Git host refused the push. '
        '[answer: pre-receive hook declined, protected branch]',
    // The answer goes on in lines that are left out, and has a bracket.
    'GitException(server, HTTP 500): Unexpected. [Error [1] mary-smith\nmore]':
        'GitException(server, HTTP 500): Unexpected. [answer\n'
        '[1 line left out]',
    // The server before it is still masked.
    'GitException(server): Could not reach git.mary.example. [mary (x)]':
        'GitException(server): Could not reach [host]. [answer]',
    'GitException(server): Failed (GitException(server): Bad. [mary])':
        'GitException(server): Failed (GitException(server): Bad. [answer])',
    'GitException(notFound): No branch yet.':
        'GitException(notFound): No branch yet.',
  });

  table('the server of a public repository', {
    'GitException(committerExposed): The repository is public, and '
            'git.mary-smith.example would show your email address in it. Make '
            'the repository private.':
        'GitException(committerExposed): The repository is public, and '
        '[host] would show your email address in it. Make the repository '
        'private.',
  });

  table('names of AWS resources', {
    'Sync failed: CloudAccessRefusedException: Access denied. (AccessDenied: '
            'User: arn:aws:iam::123456789012:user/mary-smith is not '
            'authorized to perform: s3:ListBucket on resource: '
            '"arn:aws:s3:::mary-dives")':
        'Sync failed: CloudAccessRefusedException: Access denied. '
        '(AccessDenied: User: arn:[name] is not authorized to perform: '
        's3:ListBucket on resource: "arn:[name]")',
    'User: arn:aws-cn:sts::123456789012:assumed-role/dives/mary@example.org '
            'is not allowed':
        'User: arn:[name] is not allowed',
    'on resource: "arn:aws:s3:::mary-dives/Mary Smith/a.json" because':
        'on resource: "arn:[name]" because',
    // Cut off by the app after 200 characters.
    'on resource: "arn:aws:s3:::mary-dives/Mary Sm...':
        'on resource: "arn:[name]',
  });

  table('folders and files on S3', {
    'CloudStorageException: S3 list failed for "Mary Smith/submersion-sync/" '
            '(HTTP 500)':
        'CloudStorageException: S3 list failed for "[folder]" (HTTP 500)',
    'S3 list-uploads failed for "Mary Smith/" (HTTP 500) (InternalError: x)':
        'S3 list-uploads failed for "[folder]" (HTTP 500) (InternalError: x)',
    'S3 upload part 3 of failed for "Mary Smith/objects/ab12" (HTTP 503)':
        'S3 upload part 3 of failed for "[folder]" (HTTP 503)',
    'S3 upload failed for "mary@example.org/Mary "x" dives/a.json" (HTTP 500)':
        'S3 upload failed for "[folder]/[file].json" (HTTP 500)',
    'S3 returned no ETag for part 12 of "Mary Smith/objects/ab12"':
        'S3 returned no ETag for part 12 of "[folder]"',
    'S3 rejected the upload completion for "Mary Smith/objects/ab12"':
        'S3 rejected the upload completion for "[folder]"',
  });

  table('folders of shared libraries', {
    'Could not write member card at Mary Smith/Club sites: '
            'CloudAccessRefusedException: x':
        'Could not write member card at [folder]: '
        'CloudAccessRefusedException: x',
    'Could not write member card for 0b9d7c1e-5a6f-4b1c-8d2e-3f4a5b6c7d8e: x':
        'Could not write member card for '
        '0b9d7c1e-5a6f-4b1c-8d2e-3f4a5b6c7d8e: x',
    'Join failed | error: Bad state: No library at Mary Smith/Club sites':
        'Join failed | error: Bad state: No library at [folder]',
    'x | error: Bad state: A library already exists at Club sites':
        'x | error: Bad state: A library already exists at [folder]',
    'x (Bad state: The roles of the library at Mary Smith/Club sites are not '
            'signed by an owner)':
        'x (Bad state: The roles of the library at [folder] are not signed by '
        'an owner)',
    'LibrarySyncError(failed: Not a library folder (a . or .. segment, or a '
            'library subfolder name first): ../Mary Smith)':
        'LibrarySyncError(failed: Not a library folder (a . or .. segment, or '
        'a library subfolder name first): [folder])',
  });

  table('paths and answers of a WebDAV server', {
    'This address is not a WebDAV endpoint. (PROPFIND /mary-smith did not '
            'answer 207 Multi-Status)':
        'This address is not a WebDAV endpoint. (PROPFIND [folder] did not '
        'answer 207 Multi-Status)',
    'x (MKCOL /mary made no collection)':
        'x (MKCOL [folder] made no collection)',
    'x (PROPFIND / did not answer 207 Multi-Status)':
        'x (PROPFIND / did not answer 207 Multi-Status)',
    'No permission. (HTTP 403 PROPFIND /mary-smith)':
        'No permission. (HTTP 403 PROPFIND [folder])',
    'Not found. (HTTP 404 PROPFIND /remote.php/dav/files/mary.smith/Dives/: '
            '<s:message>Principal with name mary.smith not found'
            '</s:message>)':
        'Not found. (HTTP 404 PROPFIND [folder]: [answer])',
    'x (HTTP 404 GET /dav/mary/a.json: File (1) of Mary Smith\nmore)':
        'x (HTTP 404 GET [folder]/[file].json: [answer]\n[1 line left out]',
    'The server redirected to /mary-smith. Use that address instead.':
        'The server redirected to [folder]. Use that address instead.',
    'The server redirected to https://nas.mary.example/dav. Use that address '
            'instead.':
        'The server redirected to https://[host]/[path]. Use that address '
        'instead.',
  });

  table('a picked file without content', {
    'Could not store the imported file "Mary Smith Blue Hole.fit"; the import '
            'continues without a resync path for it | error: Bad state: No '
            'bytes or path for Mary Smith Blue Hole.fit':
        'Could not store the imported file "[file].fit"; the import continues '
        'without a resync path for it | error: Bad state: No bytes or path '
        'for [file].fit',
    'Bad state: No bytes or path for "Mary Smith Blue Hole.fit"':
        'Bad state: No bytes or path for "[file].fit"',
    'Bad state: No bytes or path for "Mary Smith"':
        'Bad state: No bytes or path for "[file]"',
  });

  // As in log_masker_test.dart: 8 times the text must not take 64 times.
  group('a very long line takes no longer than its length', () {
    int microseconds(String unit, int length) {
      final line = unit * (length ~/ unit.length);
      final watch = Stopwatch()..start();
      masked(line);
      return watch.elapsedMicroseconds;
    }

    int fastest(String unit, int length) =>
        [for (var i = 0; i < 3; i++) microseconds(unit, length)].reduce(min);

    for (final unit in [
      "HID 0x1:0x2 'a",
      'device(s) found: a',
      '(serial a), ',
      'GitException(a): b [',
      'GitException(a): b ',
      'arn:',
      'arn:a:a:a:1:',
      'S3 a failed for "a',
      'No library at ',
      'library at a',
      'HTTP 404 GET /a',
      'HTTP 404 GET /a: ',
      'PROPFIND /a:',
      ': ',
      ')',
      ']',
      'No bytes or path for "',
    ]) {
      test('of "$unit"', () {
        final short = fastest(unit, 6250);
        expect(fastest(unit, 50000), lessThan(short * 24));
      });
    }
  });
}
