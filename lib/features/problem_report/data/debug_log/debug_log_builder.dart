import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:submersion/core/platform/zlib/platform_zlib.dart';
import 'package:submersion/core/utils/off_isolate.dart';
import 'package:submersion/features/problem_report/data/debug_log/log_masker.dart';
import 'package:submersion/features/problem_report/data/debug_log/name_matcher.dart';
import 'package:submersion/features/problem_report/domain/debug_log_snapshot.dart';

/// The most text sent, so that a diver can still look through it.
const _maxBytes = 1000 * 1000;

/// The relay takes 512 KB once sealed. Sealing adds under 100 bytes, and 68
/// for each recipient.
const _maxPackedBytes = 512 * 1024 - 2048;

/// The most of one entry, which leaves room for others beside a huge one.
const _maxEntryLength = 20000;

/// Stands where the start of the log was cut off.
const olderEntriesNote = '[older entries left out]';

/// The newest part of the log that may be sent, with personal details masked.
///
/// Fails rather than leave a rule out. [header] says which build and system
/// wrote the log; [names] are those of the logbook.
Future<DebugLogSnapshot> buildDebugLogSnapshot({
  required List<String> lines,
  required String header,
  required List<KnownName> names,
  int maxBytes = _maxBytes,
  int maxPackedBytes = _maxPackedBytes,
}) => runOffIsolate(
  () => _build(lines, header, names, maxBytes, maxPackedBytes),
  bytes: lines.fold(names.length * 16, (sum, line) => sum + line.length),
);

DebugLogSnapshot _build(
  List<String> lines,
  String header,
  List<KnownName> names,
  int maxBytes,
  int maxPackedBytes,
) {
  final entries = splitEntries([
    for (final line in lines)
      if (line.trim().isNotEmpty) line,
  ]);
  // Masking mostly shortens the text, so a bit more than the limit is enough to
  // start from, and a file five times as large costs no more time.
  final from = _firstWithin(entries.length, maxBytes * 4 ~/ 3, (i) {
    final (:header, :lines) = entries[i];
    final length = lines.fold(
      header.length,
      (sum, line) => sum + line.length + 1,
    );
    return min(length, _maxEntryLength);
  });
  final masker = LogMasker(NameMatcher(names));
  // In the order of the log, which is also the order names are numbered in.
  final masked = [
    for (final entry in entries.skip(from)) _shortened(masker.mask(entry)),
  ];

  final room = maxBytes - _sizeOf(header) - olderEntriesNote.length - 1;
  var start = _firstWithin(masked.length, room, (i) => _sizeOf(masked[i]) + 1);
  for (;;) {
    final kept = masked.sublist(start);
    final bytes = utf8.encode(
      [
        header.trimRight(),
        if (from + start > 0) olderEntriesNote,
        ...kept,
      ].join('\n'),
    );
    final packed = PlatformZlib.gzip(bytes).length;
    if (packed > maxPackedBytes && kept.isNotEmpty) {
      // Drops as much as is over, and at least one entry.
      start += (kept.length * (1 - maxPackedBytes / packed)).ceil();
      continue;
    }
    return _snapshotOf(bytes, kept);
  }
}

/// Only after masking, which has to see a name whole to recognise it.
String _shortened(String entry) {
  final leftOut = entry.length - _maxEntryLength;
  return leftOut <= 0
      ? entry
      : '${entry.substring(0, _maxEntryLength)}'
            ' [$leftOut characters left out]';
}

DebugLogSnapshot _snapshotOf(Uint8List bytes, List<String> entries) {
  final times = [
    for (final entry in entries)
      if (entry.length > 24) ?DateTime.tryParse(entry.substring(1, 24)),
  ];
  return DebugLogSnapshot(
    // Read back, so that what is shown is what is sent even where the log
    // holds half a character.
    text: utf8.decode(bytes),
    lineCount: entries.fold(0, (n, e) => n + '\n'.allMatches(e).length + 1),
    bytes: bytes.length,
    first: times.firstOrNull,
    last: times.lastOrNull,
  );
}

int _sizeOf(String text) => utf8.encode(text).length;

/// The first of [count] items from which on all of them fit in [room].
int _firstWithin(int count, int room, int Function(int index) sizeOf) {
  var left = room;
  for (var i = count - 1; i >= 0; i--) {
    left -= sizeOf(i);
    if (left < 0) return i + 1;
  }
  return 0;
}
