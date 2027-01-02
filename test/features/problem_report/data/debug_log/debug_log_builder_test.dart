import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/platform/zlib/platform_zlib.dart';
import 'package:submersion/features/problem_report/data/debug_log/debug_log_builder.dart';
import 'package:submersion/features/problem_report/data/debug_log/logbook_names.dart';
import 'package:submersion/features/problem_report/data/debug_log/name_matcher.dart';
import 'package:submersion/features/problem_report/domain/debug_log_snapshot.dart';

import '../../../../helpers/test_database.dart';

const _header = '=== Submersion debug log ===\napp: 1.9.0\n====\n';

String line(int second, String message) =>
    '[2026-12-30T09:14:${'$second'.padLeft(2, '0')}.118] [APP] [WARN] $message';

Future<DebugLogSnapshot> build(
  List<String> lines, {
  List<KnownName> names = const [],
  int maxBytes = 1000000,
  int maxPackedBytes = 500000,
}) => buildDebugLogSnapshot(
  lines: lines,
  header: _header,
  names: names,
  maxBytes: maxBytes,
  maxPackedBytes: maxPackedBytes,
);

void main() {
  test('masks each entry under the header, oldest first', () async {
    final snapshot = await build(
      [line(1, 'Bob and Ann'), 'a note', '', line(2, 'Ann at ann@example.org')],
      names: const [
        (kind: NameKind.person, text: 'Ann'),
        (kind: NameKind.person, text: 'Bob'),
      ],
    );
    expect(
      snapshot.text,
      '=== Submersion debug log ===\napp: 1.9.0\n====\n'
      '${line(1, '[diver 1] and [diver 2]')}\n[1 line left out]\n'
      '${line(2, '[diver 2] at [email]')}',
    );
    expect(snapshot.lineCount, 3);
    expect(snapshot.bytes, utf8.encode(snapshot.text).length);
    expect(snapshot.first, DateTime(2026, 12, 30, 9, 14, 1, 118));
    expect(snapshot.last, DateTime(2026, 12, 30, 9, 14, 2, 118));
    expect(snapshot.isEmpty, isFalse);
  });

  test('a log without entries is empty', () async {
    expect((await build([])).isEmpty, isTrue);
    expect((await build(['', ' '])).isEmpty, isTrue);
  });

  test('keeps the newest whole entries that fit, and says so', () async {
    final snapshot = await build(
      [
        for (var i = 0; i < 60; i++)
          '${line(i, 'entry $i ä')}\nmore'.split('\n'),
      ].expand((lines) => lines).toList(),
      maxBytes: 600,
    );
    final lines = snapshot.text.split('\n');
    expect(snapshot.bytes, lessThanOrEqualTo(600));
    expect(snapshot.bytes, greaterThan(500));
    expect(lines[3], olderEntriesNote);
    expect(lines[4], startsWith('[2026-12-30T'));
    expect(lines[lines.length - 2], line(59, 'entry 59 ä'));
    expect(snapshot.lineCount, lines.length - 4);
  });

  test('drops older entries until the packed text fits', () async {
    final random = Random(1);
    String noise() => List.generate(
      30,
      (_) => String.fromCharCode(0x4E00 + random.nextInt(20000)),
    ).join(' ');
    final snapshot = await build([
      for (var i = 0; i < 1000; i++) line(i % 60, noise()),
    ], maxPackedBytes: 20000);
    final packed = PlatformZlib.gzip(utf8.encode(snapshot.text)).length;
    expect(packed, lessThanOrEqualTo(20000));
    expect(packed, greaterThan(16000));
    expect(snapshot.text, contains(olderEntriesNote));
  });

  test('one entry larger than all the room leaves nothing to send', () async {
    final snapshot = await build([line(1, 'x ' * 1000)], maxBytes: 500);
    expect(snapshot.isEmpty, isTrue);
  });

  test('a huge statement does not push out what came before it', () async {
    final snapshot = await build([
      line(1, 'useful'),
      line(2, 'Import failed | error: SqliteException(19): x'),
      '  Causing statement: INSERT INTO "a" VALUES (?), '
          'parameters: ${'1, ' * 500000}',
      line(3, 'after'),
    ]);
    expect(snapshot.text, contains(line(1, 'useful')));
    expect(snapshot.text, contains('VALUES (?), parameters: [values]'));
    expect(snapshot.text, endsWith(line(3, 'after')));
    expect(snapshot.text, isNot(contains(olderEntriesNote)));
  });

  test('an entry that stays long is cut short, and says so', () async {
    final snapshot = await build([line(1, 'useful'), line(2, 'x ' * 1000000)]);
    final lines = snapshot.text.split('\n');
    expect(snapshot.text, contains(line(1, 'useful')));
    expect(lines.last.length, lessThan(21000));
    expect(lines.last, matches(RegExp(r' \[\d+ characters left out\]$')));
  });

  // The design's anti-goal, end to end: what a failing import leaves in the
  // log must not give away who dived where.
  test('a failing import leaves no names, places or notes', () async {
    final db = createTestDatabase();
    addTearDown(db.close);
    await db.customStatement(
      'INSERT INTO divers (id, name, email, created_at, updated_at) '
      "VALUES ('d', 'Zelda Quux', 'zelda@quux.example', 0, 0)",
    );
    Object? error;
    try {
      await db.customStatement(
        'INSERT INTO divers (id, name, notes, created_at, updated_at) '
        'VALUES (?, ?, ?, 0, 0)',
        ['d', 'Wilbur Frobnitz', 'Saw Yolanda,\nat Plugh Reef\n#0 again'],
      );
    } on Object catch (e) {
      error = e;
    }
    expect('$error', contains('Wilbur Frobnitz'), reason: 'the test needs it');
    final log = [
      line(1, 'Importing "/Users/zelda/Plugh Reef/Wilbur 1.uddf"'),
      line(2, 'Import failed for Zelda Quux | error: $error'),
      line(
        3,
        'Row 7 | error: ${const FormatException('Bad', 'Yolanda, 20 m')}',
      ),
      line(4, 'Position 27.81234, 34.31234 for zelda@quux.example'),
    ].join('\n').split('\n');
    final snapshot = await buildDebugLogSnapshot(
      lines: log,
      header: _header,
      names: await loadLogbookNames(db),
    );
    for (final secret in [
      'zelda', 'quux', 'wilbur', 'frobnitz', 'yolanda', 'plugh', '27.81', //
    ]) {
      expect(snapshot.text.toLowerCase(), isNot(contains(secret)));
    }
    expect(snapshot.text, contains('UNIQUE constraint failed: divers.id'));
    expect(snapshot.text, contains('INSERT INTO divers (id, name, notes'));
  });

  test('1 MB of log with 10,000 names does not take long', () async {
    final names = [
      for (var i = 0; i < 10000; i++)
        (kind: NameKind.site, text: 'Blue Reef ${i.toRadixString(36)} Point'),
    ];
    final lines = [
      for (var i = 0; i < 40000; i++)
        line(
          i % 60,
          'Synced /data/user/0/app/files/$i.json for Blue Reef '
          '${(i % 10000).toRadixString(36)} Point '
          'in 0b9d7c1e-5a6f-4b1c-8d2e-3f4a5b6c7d8e',
        ),
    ];
    final watch = Stopwatch()..start();
    final snapshot = await build(lines, names: names);
    watch.stop();
    expect(snapshot.bytes, greaterThan(900000));
    // About one on a desktop. CI runs several tests at a time on less.
    expect(watch.elapsed, lessThan(const Duration(seconds: 6)));
  });
}
