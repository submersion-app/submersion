import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';

/// An open issue that may describe the same problem.
class SimilarIssue {
  const SimilarIssue({
    required this.number,
    required this.title,
    required this.url,
  });

  final int number;
  final String title;
  final Uri url;
}

/// What the diver chose to do with a report.
sealed class SendTarget {
  const SendTarget();
}

/// Not asked yet: publish unless there are similar issues.
class TargetUndecided extends SendTarget {
  const TargetUndecided();
}

/// Publish as a new issue even if similar ones exist.
class TargetNewIssue extends SendTarget {
  const TargetNewIssue();
}

/// Add the report to an existing issue.
class TargetComment extends SendTarget {
  const TargetComment(this.issueNumber);

  final int issueNumber;
}

/// What came of a send.
sealed class SendResult {
  const SendResult();
}

/// The report is public.
class SendPublished extends SendResult {
  const SendPublished({
    required this.issueNumber,
    required this.issueUrl,
    required this.isComment,
    required this.textHash,
  });

  final int issueNumber;
  final Uri issueUrl;
  final bool isComment;

  /// [PublicReport.hash] of the text that is public. An earlier send may have
  /// published another text than the last one.
  final String textHash;
}

/// Nothing was published: the diver has to choose first.
class SendNeedsChoice extends SendResult {
  const SendNeedsChoice(this.issues);

  final List<SimilarIssue> issues;
}

enum RelayError {
  invalid,
  rateLimited,
  blocked,
  textMismatch,
  targetClosed,
  githubUnavailable,

  /// Nothing was published, because the relay did not take the log, or this
  /// device could not seal it. Without it the same report may go through.
  logRefused,

  /// Not sent: the report could not be saved on this device first.
  notSaved,

  /// No answer at all.
  offline,

  /// An answer that is not the relay's, such as a hotel's login page.
  unexpected,
}

class RelayException implements Exception {
  const RelayException(this.error, {this.field, this.resultUnknown = false});

  final RelayError error;

  /// The field an [RelayError.invalid] answer is about, if it names one.
  final String? field;

  /// Whether the report may have been published all the same.
  final bool resultUnknown;

  @override
  String toString() => 'RelayException(${error.name}, field: $field)';
}

/// Talks to the relay. The wire format is described in the relay's plan,
/// `docs/design/plans/2026-12-22-report-relay.md`.
class ReportRelayClient {
  ReportRelayClient(
    this._base,
    this._client, {
    this.timeout = const Duration(seconds: 30),
    this.logTimeout = const Duration(minutes: 2),
  });

  final Uri _base;
  final http.Client _client;
  final Duration timeout;

  /// For a report that takes the debug log along: up to 700 KB, perhaps over a
  /// dive boat's connection.
  final Duration logTimeout;

  static const _tokensPerRequest = 100;

  /// With [sealedLog] the public text says that the log was sent.
  Future<SendResult> send({
    required ProblemReportDraft draft,
    required ReportEnvironment environment,
    required String installationId,
    required SendTarget target,
    Uint8List? sealedLog,
  }) async {
    final isBug = draft.kind == ReportKind.bug;
    final hasLog = sealedLog != null;
    final answer = await _post('reports', {
      'formatVersion': reportFormatVersionFor(hasLog: hasLog),
      'reportId': draft.reportId,
      'token': draft.token,
      'installationId': installationId,
      'kind': draft.kind.name,
      'title': draft.title,
      'description': draft.description,
      'steps': isBug ? filledSteps(draft) : const <String>[],
      'expected': isBug ? draft.expected : '',
      'githubUsername': normalizeGithubUsername(draft.githubUsername),
      'environment': {
        'appVersion': environment.appVersion,
        'platform': environment.platform,
        'osVersion': environment.osVersion,
      },
      'textHash': formatReport(draft, environment, hasLog: hasLog).hash,
      if (hasLog) 'log': base64Encode(sealedLog),
      'target': switch (target) {
        TargetUndecided() => {'type': 'undecided'},
        TargetNewIssue() => {'type': 'new'},
        TargetComment(:final issueNumber) => {
          'type': 'comment',
          'issueNumber': issueNumber,
        },
      },
    }, timeout: hasLog ? logTimeout : timeout);
    return _read(
      () => switch (answer['result']) {
        'published' => _published(answer),
        'similar' => SendNeedsChoice([
          for (final issue in answer['issues'] as List)
            SimilarIssue(
              number: issue['number'] as int,
              title: issue['title'] as String,
              url: _githubUrl(issue['url']),
            ),
        ]),
        _ => throw const FormatException('Unknown result'),
      },
    );
  }

  /// The state of each report the relay still knows, by token.
  Future<Map<String, SentReportState>> status(List<String> tokens) async {
    final states = <String, SentReportState>{};
    for (var i = 0; i < tokens.length; i += _tokensPerRequest) {
      final reports = await _statusOf(
        tokens.skip(i).take(_tokensPerRequest).toList(),
      );
      _read(() {
        for (final report in reports) {
          states[report['token'] as String] = SentReportState.values.byName(
            report['state'] as String,
          );
        }
      });
    }
    return states;
  }

  /// The published report behind [token], or null when there is none. Answers
  /// what became of a send whose result was lost.
  Future<SendPublished?> find(String token) async {
    final reports = await _statusOf([token]);
    return _read(
      () => reports.isEmpty
          ? null
          : _published(reports.first as Map<String, dynamic>),
    );
  }

  /// Makes the relay forget the report behind [token].
  Future<void> delete(String token) =>
      _post('reports/delete', {'token': token});

  Future<List<dynamic>> _statusOf(List<String> tokens) async {
    final answer = await _post('reports/status', {'tokens': tokens});
    return _read(() => answer['reports'] as List);
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, Object?> body, {
    Duration? timeout,
  }) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$_base/v1/$path'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(timeout ?? this.timeout);
    } on Object {
      // Timeouts, DNS, TLS and dropped connections. Telling a refused
      // connection from a dropped one is not possible on every platform, and
      // assuming the worst only costs one status request.
      throw const RelayException(RelayError.offline, resultUnknown: true);
    }
    if (response.statusCode == 204) return const {};
    final answer = _read(
      () => jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
    if (response.statusCode == 200) return answer;
    final field = answer['field'];
    throw switch (answer['error']) {
      'invalid' => RelayException(
        RelayError.invalid,
        field: field is String ? field : null,
      ),
      'rate_limited' => const RelayException(RelayError.rateLimited),
      'blocked' => const RelayException(RelayError.blocked),
      'text_mismatch' => const RelayException(RelayError.textMismatch),
      'log_refused' => const RelayException(RelayError.logRefused),
      'target_closed' => const RelayException(RelayError.targetClosed),
      'github_unavailable' => const RelayException(
        RelayError.githubUnavailable,
        resultUnknown: true,
      ),
      _ => const RelayException(RelayError.unexpected, resultUnknown: true),
    };
  }

  SendPublished _published(Map<String, dynamic> json) => SendPublished(
    issueNumber: json['issueNumber'] as int,
    issueUrl: _githubUrl(json['issueUrl']),
    isComment: json['isComment'] as bool,
    textHash: json['textHash'] as String,
  );

  /// The app offers these links to open, so they must lead to the project.
  Uri _githubUrl(Object? value) {
    final url = Uri.parse(value as String);
    if (url.scheme != 'https' ||
        url.authority != 'github.com' ||
        !url.path.startsWith('/submersion-app/submersion/')) {
      throw FormatException('Not an issue of this project', value);
    }
    return url;
  }

  /// Runs [parse]; anything it cannot read is an [RelayError.unexpected].
  T _read<T>(T Function() parse) {
    try {
      return parse();
    } on Object {
      throw const RelayException(RelayError.unexpected, resultUnknown: true);
    }
  }
}
