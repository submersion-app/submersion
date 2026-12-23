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
  /// [keepOutOfBackup] marks a folder for the system's own device backups.
  ProblemReportStore({
    String? directory,
    Future<void> Function(String folder)? keepOutOfBackup,
  }) : _storage = ProblemReportStorage(
         directory: directory,
         keepOutOfBackup: keepOutOfBackup,
       );

  final ProblemReportStorage _storage;
  Future<void> _lastWrite = Future.value();

  /// Whether the stored text holds something [load] could not read. It is
  /// then moved aside before the first write rather than replaced.
  bool _keepStored = false;

  /// The stored data. The first call stores a new installation ID.
  Future<ProblemReportData> load() async {
    final String? text;
    try {
      text = await _storage.read();
    } on Object catch (e) {
      // The file may be fine and only locked, so nothing is written for now.
      _logger.warning('Problem report file could not be read', error: e);
      _keepStored = true;
      return ProblemReportData(installationId: const Uuid().v4());
    }
    final (:data, :isComplete) = _parse(text);
    if (text != null && isComplete) return data;
    _keepStored = !isComplete;
    try {
      await save(data);
    } on Object catch (e) {
      // A full disk is one of the problems worth reporting.
      _logger.warning('Problem report file could not be written', error: e);
    }
    return data;
  }

  /// Reads each part on its own: a damaged draft must not cost the diver the
  /// tokens of the reports they sent.
  ({ProblemReportData data, bool isComplete}) _parse(String? text) {
    var isComplete = true;
    T? read<T>(T Function() part) {
      try {
        return part();
      } on Object catch (e) {
        // The error quotes the stored text, and people attach the log to
        // public bug reports.
        _logger.warning(
          'Part of the problem report file is damaged (${e.runtimeType})',
        );
        isComplete = false;
        return null;
      }
    }

    final json = text == null
        ? null
        : read(() => jsonDecode(text) as Map<String, dynamic>);
    final data = ProblemReportData(
      installationId:
          (json == null
              ? null
              : read(() => json['installationId'] as String)) ??
          const Uuid().v4(),
      draft: json?['draft'] == null
          ? null
          : read(
              () => ProblemReportDraft.fromJson(
                json!['draft'] as Map<String, dynamic>,
              ),
            ),
      sent: List.unmodifiable([
        if (json != null)
          for (final report in read(() => json['sent'] as List) ?? const [])
            ?read(() => SentReport.fromJson(report as Map<String, dynamic>)),
      ]),
    );
    return (data: data, isComplete: isComplete);
  }

  /// Stores [data]. Overlapping calls are written in the order they came.
  Future<void> save(ProblemReportData data) {
    final text = jsonEncode(data.toJson());
    final write = _lastWrite.then((_) => _write(text));
    // A failed write reaches its own caller, not the next one in line.
    _lastWrite = write.then((_) {}, onError: (_) {});
    return write;
  }

  Future<void> _write(String text) async {
    await _storage.write(text, keepStored: _keepStored);
    _keepStored = false;
  }
}
