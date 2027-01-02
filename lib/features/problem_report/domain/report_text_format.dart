import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';

/// Version of the rules in this file. The relay builds the same text and
/// refuses to publish when the two differ, so any change to the output needs a
/// new version here and in the relay.
///
/// Version 2 says that the debug log was sent along. A report without one
/// stays on version 1, which every relay knows.
int reportFormatVersionFor({required bool hasLog}) => hasLog ? 2 : 1;

/// Longest line inside a block, in code points. GitHub does not wrap `<pre>`.
const _lineLength = 100;

/// The build and system a report names.
class ReportEnvironment {
  const ReportEnvironment({
    required this.appVersion,
    required this.platform,
    required this.osVersion,
  });

  final String appVersion;
  final String platform;
  final String osVersion;
}

/// Exactly what becomes public.
class PublicReport {
  const PublicReport({
    required this.title,
    required this.sections,
    required this.footer,
  });

  final String title;

  /// Each heading with its text as readers see it.
  final List<({String heading, String text})> sections;

  /// The reference and, if given, the GitHub username.
  final String footer;

  /// GitHub Markdown. Everything the diver wrote sits in `<pre>`, where GitHub
  /// neither formats it nor links or notifies anyone.
  String get body => [
    for (final (:heading, :text) in sections) '### $heading\n${_block(text)}',
    footer,
  ].join('\n\n');

  /// Ties a send to the text the diver agreed to.
  String get hash => sha256.convert(utf8.encode('$title\n$body')).toString();
}

/// The public code that identifies a report on GitHub. The relay looks for it
/// before repeating a send whose answer was lost.
String reportReference(String reportId) =>
    'R-${reportId.replaceAll('-', '').substring(0, 12).toUpperCase()}';

/// The steps with something in them, which are the ones published and sent.
/// Both must agree on what is empty, or the relay builds a different text.
List<String> filledSteps(ProblemReportDraft draft) => [
  for (final step in draft.steps)
    if (_oneLine(step).isNotEmpty) step,
];

/// Identifies what the diver wrote, whichever build and system it is sent
/// from and with or without the debug log.
String draftFingerprint(ProblemReportDraft draft) => formatReport(
  draft,
  const ReportEnvironment(appVersion: '', platform: '', osVersion: ''),
).hash;

/// Builds the public text of [draft]. With [hasLog] it says that the debug log
/// was sent, which only goes with a bug.
PublicReport formatReport(
  ProblemReportDraft draft,
  ReportEnvironment env, {
  bool hasLog = false,
}) {
  final isBug = draft.kind == ReportKind.bug;
  final steps = [for (final step in filledSteps(draft)) _oneLine(step)];
  final expected = _clean(draft.expected);
  final username = normalizeGithubUsername(draft.githubUsername);

  final footer = StringBuffer(
    'Sent from the app without a GitHub account. '
    'Reference ${reportReference(draft.reportId)}',
  );
  if (username.isNotEmpty) footer.write('\nGitHub user: @$username');

  return PublicReport(
    title: _oneLine(draft.title),
    sections: [
      (
        heading: isBug ? 'What happened' : 'What I would like',
        text: _clean(draft.description),
      ),
      if (isBug && steps.isNotEmpty)
        (
          heading: 'Steps to reproduce',
          text: [
            for (final (index, step) in steps.indexed) '${index + 1}. $step',
          ].join('\n'),
        ),
      if (isBug && expected.isNotEmpty)
        (heading: 'Expected behavior', text: expected),
      (
        heading: 'Environment',
        text: [
          _oneLine('Submersion ${env.appVersion}'),
          _oneLine('${env.platform} ${env.osVersion}'),
          if (hasLog) 'Debug log: sent privately to the maintainers',
        ].join('\n'),
      ),
    ],
    footer: footer.toString(),
  );
}

// The rules below name the characters they act on instead of using trim() or
// \s, whose idea of whitespace differs between Dart and the relay's JavaScript.

final _controlCharacters = RegExp(r'[\x00-\x08\x0B-\x1F\x7F-\x9F]');
final _leadingNewlines = RegExp(r'^\n+');
final _trailingSpace = RegExp(r'[ \t\n]+$');
final _whitespaceRun = RegExp(r'[ \t\n]+');
final _outerSpaces = RegExp(r'^ +| +$');

String _clean(String text) => text
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll(_controlCharacters, '')
    .replaceFirst(_leadingNewlines, '')
    .replaceFirst(_trailingSpace, '');

String _oneLine(String text) =>
    _clean(text).replaceAll(_whitespaceRun, ' ').replaceAll(_outerSpaces, '');

String _block(String text) {
  final escaped = text
      .split('\n')
      .expand(_wrap)
      .join('\n')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
  return '<pre>$escaped</pre>';
}

/// Cuts [line] at the last space that fits, or at the limit without one.
Iterable<String> _wrap(String line) sync* {
  const space = 0x20;
  var rest = line.runes.toList();
  while (rest.length > _lineLength) {
    final cut = rest.lastIndexOf(space, _lineLength);
    final atSpace = cut > 0;
    yield String.fromCharCodes(rest.take(atSpace ? cut : _lineLength));
    rest = rest.sublist(atSpace ? cut + 1 : _lineLength);
  }
  yield String.fromCharCodes(rest);
}
