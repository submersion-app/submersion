import 'package:submersion/core/services/log_redactor.dart';
import 'package:submersion/features/problem_report/data/debug_log/log_mask_rules.dart';
import 'package:submersion/features/problem_report/data/debug_log/masked_text.dart';
import 'package:submersion/features/problem_report/data/debug_log/name_matcher.dart';
import 'package:submersion/features/problem_report/data/debug_log/serial_mask_rules.dart';

/// One entry of the log file. [header] is its time, category and level, or
/// empty for the end of an entry whose start the file no longer has. [lines]
/// is the message.
typedef RawEntry = ({String header, List<String> lines});

final _header = RegExp(
  r'^\[\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}\] \[[A-Z]+\] \[[A-Z]+\] ',
);

/// The entries in the [lines] of a log file.
List<RawEntry> splitEntries(List<String> lines) {
  final entries = <RawEntry>[];
  for (final line in lines) {
    final header = _header.stringMatch(line);
    if (header != null) {
      entries.add((header: header, lines: [line.substring(header.length)]));
    } else if (entries.isEmpty) {
      entries.add((header: '', lines: [line]));
    } else {
      entries.last.lines.add(line);
    }
  }
  return entries;
}

/// Takes personal details out of log entries, as the design describes:
/// `docs/design/specs/2026-12-30-problem-report-debug-log-design.md`.
///
/// It cannot recognise everything. The diver reads the result before it is
/// sent.
class LogMasker {
  LogMasker(this._names);

  final NameMatcher _names;

  static const _statement = 'Causing statement: ';
  static const _parameters = ', parameters: ';

  /// Text in single quotes, with any doubled ones in it, or in double quotes.
  static final _quoted = RegExp(r"""'(?:[^']|'')*'?|"[^"]*"?""");

  /// The name of a table or column.
  static final _identifier = RegExp(r'^"[A-Za-z_]\w*"$');
  static final _lineBreak = RegExp(r'[ \t]*\n\s*');
  static final _dartFrame = RegExp(
    r'^#\d+\s+\S.*\((?:package|dart|file):\S+\)$|^<asynchronous suspension>$',
  );
  static final _javaFrame = RegExp(
    r'^\s*at [\w.$<>]+\((?:[\w$]+\.\w+(?::\d+)?|Native Method'
    r'|Unknown Source)\)$',
  );

  String mask(RawEntry entry) {
    final message = redactSecrets(entry.lines.join('\n'));
    final statementAt = message.indexOf(_statement);
    if (statementAt < 0) return _maskLines(entry.header, message.split('\n'));

    // A statement usually has a line of its own, after an indent.
    final before = message.substring(0, statementAt).split('\n');
    final indent = before.length > 1 ? '\n${before.removeLast()}' : '';
    final statement = _maskStatement(message.substring(statementAt));
    return '${_maskLines(entry.header, before)}$indent$statement';
  }

  String _maskLines(String header, List<String> lines) {
    // Without a header even the first line continues something.
    final isStart = header.isNotEmpty;
    final pieces = [
      if (isStart) (text: lines.first, isClosed: false),
      ..._continuation(lines.skip(isStart ? 1 : 0)),
    ];
    final text = MaskedText([
      for (final (index, piece) in pieces.indexed) ...[
        if (index > 0) (text: '\n', isClosed: true),
        piece,
      ],
    ]);
    applyFormRules(text);
    text.replaceFound(_names.matches);
    applySerialRules(text, lines.first);
    return '$header$text';
  }

  /// Keeps the frames of a stack trace. Anything else that follows the first
  /// line is a quote from a file or a note, so only its length is told.
  Iterable<TextPiece> _continuation(Iterable<String> lines) sync* {
    var leftOut = 0;
    TextPiece note() => (
      text: '[$leftOut ${leftOut == 1 ? 'line' : 'lines'} left out]',
      isClosed: true,
    );
    for (final line in lines) {
      if (!_dartFrame.hasMatch(line) && !_javaFrame.hasMatch(line)) {
        leftOut++;
        continue;
      }
      if (leftOut > 0) yield note();
      leftOut = 0;
      // Only a frame that names a file on this device has anything to mask.
      yield (text: line, isClosed: !line.contains('(file:'));
    }
    if (leftOut > 0) yield note();
  }

  /// Keeps the statement and drops every value. The values run to the end of
  /// the entry: a note may hold line breaks, commas or anything else.
  String _maskStatement(String text) {
    final end = text.indexOf(_parameters);
    final statement = (end < 0 ? text : text.substring(0, end))
        .replaceAllMapped(
          _quoted,
          (match) => _identifier.hasMatch(match[0]!) ? match[0]! : '[values]',
        )
        .replaceAll(_lineBreak, ' ');
    return end < 0 ? statement : '$statement$_parameters[values]';
  }
}
