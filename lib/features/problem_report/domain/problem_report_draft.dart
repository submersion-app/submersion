import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:uuid/uuid.dart';

import 'package:submersion/features/problem_report/domain/sent_report.dart';

/// What the diver is sending; decides the issue's type and the form's fields.
enum ReportKind { bug, change }

/// The fields [validateDraft] can complain about.
enum ReportField { title, description, steps, expected, githubUsername }

/// What is wrong with a field.
enum FieldProblem { missing, tooLong, badFormat }

/// The most each field may hold, in Unicode code points. The relay enforces
/// the same numbers.
abstract final class ReportLimits {
  static const title = 120;
  static const description = 10000;
  static const steps = 20;
  static const step = 500;
  static const expected = 2000;
}

/// A send whose answer never came, by the text that went out. The diver may
/// have changed the draft since. [textHash] is what the relay knows it by, and
/// [hasLog] whether the debug log went along. [sentAt] is in UTC, and null for
/// a send that an earlier version stored.
typedef UnconfirmedSend = ({
  String title,
  String fingerprint,
  String textHash,
  bool hasLog,
  DateTime? sentAt,
});

List<UnconfirmedSend> _sendsFromJson(List? json) => List.unmodifiable([
  for (final send in json ?? const [])
    (
      title: send['title'] as String,
      fingerprint: send['fingerprint'] as String,
      textHash: send['textHash'] as String,
      hasLog: send['hasLog'] as bool? ?? false,
      sentAt: switch (send['sentAt']) {
        final String time => DateTime.parse(time).toUtc(),
        _ => null,
      },
    ),
]);

List<Map<String, dynamic>> _sendsToJson(List<UnconfirmedSend> sends) => [
  for (final send in sends)
    {
      'title': send.title,
      'fingerprint': send.fingerprint,
      'textHash': send.textHash,
      'hasLog': send.hasLog,
      'sentAt': send.sentAt?.toUtc().toIso8601String(),
    },
];

/// A report that got no answer. If one of its sends did arrive, only this can
/// find it, also once its draft has given way to another one.
class UnsettledReport {
  const UnsettledReport({
    required this.reportId,
    required this.token,
    required this.sends,
  });

  factory UnsettledReport.fromJson(Map<String, dynamic> json) =>
      UnsettledReport(
        reportId: json['reportId'] as String,
        token: json['token'] as String,
        sends: _sendsFromJson(json['sends'] as List),
      );

  final String reportId;
  final String token;

  /// Never empty; oldest first.
  final List<UnconfirmedSend> sends;

  /// What the diver called it last. Which of [sends] became public, if any,
  /// is not known.
  String get title => sends.last.title;

  /// Whether the maintainers may have a log of this report at [now].
  bool mayHaveLog(DateTime now) => sends.any((send) {
    final sentAt = send.sentAt;
    return send.hasLog && (sentAt == null || isLogStoredSince(sentAt, now));
  });

  Map<String, dynamic> toJson() => {
    'reportId': reportId,
    'token': token,
    'sends': _sendsToJson(sends),
  };
}

/// A problem report being written.
///
/// [reportId] and [token] are made with the draft, not at send time: a send
/// whose answer was lost is repeated with the same two values, which is how
/// the relay knows not to publish it twice.
class ProblemReportDraft {
  const ProblemReportDraft({
    required this.reportId,
    required this.token,
    String? draftId,
    this.kind = ReportKind.bug,
    this.title = '',
    this.description = '',
    this.steps = const [],
    this.expected = '',
    this.githubUsername = '',
    this.includeLog = false,
    this.unconfirmed = const [],
  }) : draftId = draftId ?? reportId;

  factory ProblemReportDraft.create({Random? random}) {
    final source = random ?? Random.secure();
    return ProblemReportDraft(
      reportId: const Uuid().v4(),
      token: [
        for (var i = 0; i < 32; i++)
          source.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ].join(),
    );
  }

  factory ProblemReportDraft.fromJson(Map<String, dynamic> json) =>
      ProblemReportDraft(
        reportId: json['reportId'] as String,
        token: json['token'] as String,
        draftId: json['draftId'] as String?,
        kind: ReportKind.values.byName(json['kind'] as String),
        title: json['title'] as String,
        description: json['description'] as String,
        steps: List.unmodifiable((json['steps'] as List).cast<String>()),
        expected: json['expected'] as String,
        githubUsername: json['githubUsername'] as String,
        includeLog: json['includeLog'] as bool? ?? false,
        unconfirmed: _sendsFromJson(json['unconfirmed'] as List?),
      );

  final String reportId;

  /// Proves to the relay that a status or delete request comes from the
  /// device that sent the report.
  final String token;

  /// Which draft this is on this device. It stays when the text goes on under
  /// a new [reportId], so that another browser tab still knows the draft.
  final String draftId;
  final ReportKind kind;
  final String title;
  final String description;
  final List<String> steps;
  final String expected;
  final String githubUsername;

  /// Whether the diver wants to send the debug log along. It is no part of the
  /// text, and a change request keeps it without sending one.
  final bool includeLog;

  /// Whether this report is to take the log along, if the app can send one.
  bool get wantsLog => includeLog && kind == ReportKind.bug;

  /// The sends no answer has settled, oldest first. At most one of them was
  /// published, because they share [reportId].
  final List<UnconfirmedSend> unconfirmed;

  /// Whether the diver has written nothing yet. The IDs and the log do not
  /// count.
  bool get isEmpty => [
    title,
    description,
    ...steps,
    expected,
    githubUsername,
  ].every((text) => text.trim().isEmpty);

  ProblemReportDraft copyWith({
    ReportKind? kind,
    String? title,
    String? description,
    List<String>? steps,
    String? expected,
    String? githubUsername,
    bool? includeLog,
  }) => ProblemReportDraft(
    reportId: reportId,
    token: token,
    draftId: draftId,
    kind: kind ?? this.kind,
    title: title ?? this.title,
    description: description ?? this.description,
    steps: steps == null ? this.steps : List.unmodifiable(steps),
    expected: expected ?? this.expected,
    githubUsername: githubUsername ?? this.githubUsername,
    includeLog: includeLog ?? this.includeLog,
    unconfirmed: unconfirmed,
  );

  ProblemReportDraft withUnconfirmed(List<UnconfirmedSend> unconfirmed) =>
      _with(
        reportId: reportId,
        token: token,
        unconfirmed: List.unmodifiable(unconfirmed),
      );

  /// The same text as a report of its own.
  ProblemReportDraft asNewReport() {
    final fresh = ProblemReportDraft.create();
    return _with(reportId: fresh.reportId, token: fresh.token);
  }

  /// The report as it stands without an answer; null while none is missing.
  UnsettledReport? get unanswered => unconfirmed.isEmpty
      ? null
      : UnsettledReport(reportId: reportId, token: token, sends: unconfirmed);

  /// Whether [other] holds the same words in the same fields.
  bool hasSameText(ProblemReportDraft other) =>
      kind == other.kind &&
      title == other.title &&
      description == other.description &&
      listEquals(steps, other.steps) &&
      expected == other.expected &&
      githubUsername == other.githubUsername;

  ProblemReportDraft _with({
    required String reportId,
    required String token,
    List<UnconfirmedSend> unconfirmed = const [],
  }) => ProblemReportDraft(
    reportId: reportId,
    token: token,
    draftId: draftId,
    kind: kind,
    title: title,
    description: description,
    steps: steps,
    expected: expected,
    githubUsername: githubUsername,
    includeLog: includeLog,
    unconfirmed: unconfirmed,
  );

  Map<String, dynamic> toJson() => {
    'reportId': reportId,
    'token': token,
    'draftId': draftId,
    'kind': kind.name,
    'title': title,
    'description': description,
    'steps': steps,
    'expected': expected,
    'githubUsername': githubUsername,
    'includeLog': includeLog,
    'unconfirmed': _sendsToJson(unconfirmed),
  };
}

/// GitHub's rule: up to 39 letters, digits and single inner hyphens.
final _githubUsername = RegExp(r'^[A-Za-z0-9](?:-?[A-Za-z0-9])*$');

/// [input] without surrounding space or a leading `@`.
String normalizeGithubUsername(String input) {
  final trimmed = input.trim();
  return trimmed.startsWith('@') ? trimmed.substring(1) : trimmed;
}

/// Everything that keeps [draft] from being sent; empty when it is ready.
///
/// A change request hides the steps and the expected result, so they are not
/// checked for one.
Map<ReportField, FieldProblem> validateDraft(ProblemReportDraft draft) {
  final isBug = draft.kind == ReportKind.bug;
  final username = normalizeGithubUsername(draft.githubUsername);
  return {
    if (draft.title.trim().isEmpty)
      ReportField.title: FieldProblem.missing
    else if (draft.title.runes.length > ReportLimits.title)
      ReportField.title: FieldProblem.tooLong,
    if (draft.description.trim().isEmpty)
      ReportField.description: FieldProblem.missing
    else if (draft.description.runes.length > ReportLimits.description)
      ReportField.description: FieldProblem.tooLong,
    if (isBug &&
        (draft.steps.length > ReportLimits.steps ||
            draft.steps.any((s) => s.runes.length > ReportLimits.step)))
      ReportField.steps: FieldProblem.tooLong,
    if (isBug && draft.expected.runes.length > ReportLimits.expected)
      ReportField.expected: FieldProblem.tooLong,
    if (draft.githubUsername.trim().isNotEmpty &&
        (username.length > 39 || !_githubUsername.hasMatch(username)))
      ReportField.githubUsername: FieldProblem.badFormat,
  };
}
