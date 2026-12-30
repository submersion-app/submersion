import 'dart:typed_data';

import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';

const fakeEnvironment = ReportEnvironment(
  appVersion: '1.8.9.10192',
  platform: 'android',
  osVersion: '16',
);

Uri _issueUrl(int number) =>
    Uri.parse('https://github.com/submersion-app/submersion/issues/$number');

/// [text] is the draft the relay published; without one it is unknown text.
SendPublished fakePublished(
  int number, {
  ProblemReportDraft? text,
  bool hasLog = false,
}) => SendPublished(
  issueNumber: number,
  issueUrl: _issueUrl(number),
  isComment: false,
  textHash: text == null
      ? ''
      : formatReport(text, fakeEnvironment, hasLog: hasLog).hash,
);

SimilarIssue fakeSimilar(int number) => SimilarIssue(
  number: number,
  title: 'Similar issue $number',
  url: _issueUrl(number),
);

/// A relay that publishes everything until told otherwise.
class FakeReportRelay implements ReportRelayClient {
  final sends = <ProblemReportDraft>[];
  final targets = <SendTarget>[];
  final deleted = <String>[];

  /// The log of each send, or null.
  final logs = <Uint8List?>[];

  /// Replaces the answer to a send.
  Future<SendResult> Function(ProblemReportDraft draft)? onSend;

  /// Runs before a lookup answers with [found].
  void Function()? onFind;
  SendPublished? found;
  Map<String, SentReportState> states = {};

  /// Runs while a status request is on its way.
  Future<void> Function()? onStatus;
  int statusCalls = 0;

  /// The tokens of the last status request.
  List<String> statusTokens = const [];
  bool offline = false;

  void _connect() {
    if (offline) {
      throw const RelayException(RelayError.offline, resultUnknown: true);
    }
  }

  @override
  Duration get timeout => Duration.zero;

  @override
  Duration get logTimeout => Duration.zero;

  @override
  Future<SendResult> send({
    required ProblemReportDraft draft,
    required ReportEnvironment environment,
    required String installationId,
    required SendTarget target,
    Uint8List? sealedLog,
  }) async {
    _connect();
    sends.add(draft);
    targets.add(target);
    logs.add(sealedLog);
    return onSend == null
        ? fakePublished(6071, text: draft, hasLog: sealedLog != null)
        : onSend!(draft);
  }

  @override
  Future<SendPublished?> find(String token) async {
    _connect();
    onFind?.call();
    return found;
  }

  @override
  Future<Map<String, SentReportState>> status(List<String> tokens) async {
    statusCalls++;
    statusTokens = tokens;
    _connect();
    await onStatus?.call();
    return states;
  }

  @override
  Future<void> delete(String token) async {
    _connect();
    deleted.add(token);
  }
}
