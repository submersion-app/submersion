import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/problem_report/data/problem_report_storage.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';

const _logger = LoggerService('ProblemReportStore');

/// Everything the feature keeps on this device.
class ProblemReportData {
  const ProblemReportData({
    required this.installationId,
    this.draft,
    this.sent = const [],
  });

  factory ProblemReportData.fromJson(Map<String, dynamic> json) =>
      ProblemReportData(
        installationId: json['installationId'] as String,
        draft: json['draft'] == null
            ? null
            : ProblemReportDraft.fromJson(
                json['draft'] as Map<String, dynamic>,
              ),
        sent: List.unmodifiable([
          for (final report in json['sent'] as List)
            SentReport.fromJson(report as Map<String, dynamic>),
        ]),
      );

  /// A random ID for the relay's limits, unrelated to the device.
  final String installationId;

  /// The report being written, if any.
  final ProblemReportDraft? draft;

  /// Newest first.
  final List<SentReport> sent;

  ProblemReportData withDraft(ProblemReportDraft? draft) => ProblemReportData(
    installationId: installationId,
    draft: draft,
    sent: sent,
  );

  ProblemReportData copyWith({List<SentReport>? sent}) => ProblemReportData(
    installationId: installationId,
    draft: draft,
    sent: sent == null ? this.sent : List.unmodifiable(sent),
  );

  Map<String, dynamic> toJson() => {
    'installationId': installationId,
    'draft': draft?.toJson(),
    'sent': [for (final report in sent) report.toJson()],
  };
}

/// Reads and writes [ProblemReportData]. Device-local on purpose: it is in
/// neither the dive database, sync nor the app's backups.
class ProblemReportStore {
  /// [directory] replaces the application support directory in tests.
  ProblemReportStore({String? directory})
    : _storage = ProblemReportStorage(directory: directory);

  final ProblemReportStorage _storage;
  Future<void> _lastWrite = Future.value();

  /// The stored data. The first call stores a new installation ID.
  Future<ProblemReportData> load() async {
    try {
      final text = await _storage.read();
      if (text != null) {
        return ProblemReportData.fromJson(
          jsonDecode(text) as Map<String, dynamic>,
        );
      }
    } on Object catch (e) {
      // Damaged text must not keep the diver from reporting a problem.
      _logger.warning('Problem report file is unreadable', error: e);
      try {
        await _storage.setAside();
      } on Object catch (e) {
        _logger.warning('It could not be set aside either', error: e);
      }
    }
    final fresh = ProblemReportData(installationId: const Uuid().v4());
    try {
      await save(fresh);
    } on Object catch (e) {
      // A full disk is one of the problems worth reporting.
      _logger.warning('Problem report file could not be written', error: e);
    }
    return fresh;
  }

  /// Stores [data]. Overlapping calls are written in the order they came.
  Future<void> save(ProblemReportData data) {
    final text = jsonEncode(data.toJson());
    final write = _lastWrite.then((_) => _storage.write(text));
    // A failed write reaches its own caller, not the next one in line.
    _lastWrite = write.then((_) {}, onError: (_) {});
    return write;
  }
}
