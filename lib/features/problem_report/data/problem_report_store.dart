import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'package:submersion/core/platform/cross_tab_lock.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/problem_report/data/problem_report_storage.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';

const _logger = LoggerService('ProblemReportStore');

/// Held while a browser tab reads and replaces what is stored.
const _lockName = 'submersion-problem-report';

/// Everything the feature keeps on this device.
class ProblemReportData {
  const ProblemReportData({
    required this.installationId,
    this.draft,
    this.sent = const [],
    this.unsettled = const [],
  });

  /// A random ID for the relay's limits, unrelated to the device.
  final String installationId;

  /// The report being written, if any.
  final ProblemReportDraft? draft;

  /// Newest first.
  final List<SentReport> sent;

  /// Reports that may be public, although their drafts are gone.
  final List<UnsettledReport> unsettled;

  ProblemReportData withDraft(ProblemReportDraft? draft) => ProblemReportData(
    installationId: installationId,
    draft: draft,
    sent: sent,
    unsettled: unsettled,
  );

  ProblemReportData copyWith({
    List<SentReport>? sent,
    List<UnsettledReport>? unsettled,
  }) => ProblemReportData(
    installationId: installationId,
    draft: draft,
    sent: sent == null ? this.sent : List.unmodifiable(sent),
    unsettled: unsettled == null
        ? this.unsettled
        : List.unmodifiable(unsettled),
  );

  /// What changed between [from] and this, applied to [stored]. Another
  /// browser tab may have written that since, and a whole copy from here would
  /// take the reports it sent with it.
  ProblemReportData rebased(
    ProblemReportData stored, {
    required ProblemReportData from,
  }) {
    final before = {for (final report in from.sent) report.reportId: report};
    final now = {for (final report in sent) report.reportId: report};
    final known = {
      ...before.keys,
      for (final report in stored.sent) report.reportId,
    };
    final pending = _rebasedPending(stored, from);
    final merged = List<SentReport>.unmodifiable([
      for (final report in sent)
        if (!known.contains(report.reportId)) report,
      for (final report in stored.sent)
        if (!before.containsKey(report.reportId))
          report
        else if (now[report.reportId] case final mine?)
          identical(mine, before[report.reportId]) ? report : mine,
    ]);
    final settled = {for (final report in merged) report.reportId};
    var draft = _rebasedDraft(stored.draft, from.draft);
    // Its report is public, so what was written since is another one.
    if (settled.contains(draft?.reportId)) draft = draft?.asNewReport();
    return ProblemReportData(
      installationId: stored.installationId,
      draft: draft?.withUnconfirmed(pending[draft.reportId]?.sends ?? const []),
      sent: merged,
      unsettled: List.unmodifiable([
        for (final report in pending.values)
          if (report.reportId != draft?.reportId &&
              !settled.contains(report.reportId))
            report,
      ]),
    );
  }

  /// The unconfirmed sends by report ID, whether or not the draft is still
  /// there.
  Map<String, UnsettledReport> get _pending => {
    for (final report in [...unsettled, ?draft?.unanswered])
      report.reportId: report,
  };

  /// [_pending] with what was noted and settled on both sides. It is merged
  /// apart from the draft: there is room for one draft only, and the one that
  /// has to go may be public by now.
  Map<String, UnsettledReport> _rebasedPending(
    ProblemReportData stored,
    ProblemReportData from,
  ) {
    final theirs = stored._pending;
    final before = from._pending;
    final mine = _pending;
    final merged = <String, UnsettledReport>{};
    for (final MapEntry(key: id, value: report) in {
      ...theirs,
      ...mine,
    }.entries) {
      final old = before[id]?.sends ?? const [];
      final now = mine[id]?.sends ?? const [];
      final kept = theirs[id]?.sends ?? const [];
      // Another tab discarded the draft, and this one brings it back.
      final isRestored =
          !theirs.containsKey(id) &&
          stored.draft?.reportId != id &&
          draft?.reportId == id &&
          !identical(draft, from.draft);
      final sends = isRestored
          ? now
          : [
              for (final send in kept)
                if (!old.contains(send) || now.contains(send)) send,
              for (final send in now)
                if (!old.contains(send) && !kept.contains(send)) send,
            ];
      if (sends.isEmpty) continue;
      merged[id] = UnsettledReport(
        reportId: id,
        token: report.token,
        sends: List.unmodifiable(sends),
      );
    }
    return merged;
  }

  /// There is one draft, so the last edit wins. Being done with it ends only
  /// the draft that was meant, not one begun elsewhere since.
  ///
  /// A send changes the draft without editing it: it notes what is on its way
  /// and ends the draft once that is public. Neither may cost the text another
  /// tab wrote meanwhile, which then goes on under a new report ID.
  /// [_rebasedPending] sees to the notes.
  ProblemReportDraft? _rebasedDraft(
    ProblemReportDraft? stored,
    ProblemReportDraft? from,
  ) {
    final draft = this.draft;
    if (identical(draft, from)) return stored;
    if (stored == null || from == null) return draft ?? stored;
    if (stored.draftId != from.draftId) {
      return draft == null || draft.hasSameText(from) ? stored : draft;
    }
    if (sent.any((report) => report.reportId == from.reportId)) {
      return stored.hasSameText(from) ? draft : stored;
    }
    if (draft == null || draft.draftId != from.draftId) return draft;
    if (!draft.hasSameText(from)) return draft;
    return draft.includeLog == from.includeLog
        ? stored
        : stored.copyWith(includeLog: draft.includeLog);
  }

  Map<String, dynamic> toJson() => {
    'installationId': installationId,
    'draft': draft?.toJson(),
    'sent': [for (final report in sent) report.toJson()],
    'unsettled': [for (final report in unsettled) report.toJson()],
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

  /// The data as last loaded or saved here.
  ProblemReportData? _base;

  /// Whether [load] could not read all of the stored text. The first write
  /// then moves it aside rather than replace it.
  bool _keepStored = false;

  /// The stored data. The first call stores a new installation ID.
  Future<ProblemReportData> load() async {
    final data = await withCrossTabLock(_lockName, _load);
    _base = data;
    return data;
  }

  Future<ProblemReportData> _load() async {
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
      await _write(data);
    } on Object catch (e) {
      // A full disk must not keep the form from opening.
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
      unsettled: List.unmodifiable([
        // Not in files written before there was such a list.
        if (json != null && json['unsettled'] != null)
          for (final report
              in read(() => json['unsettled'] as List) ?? const [])
            ?read(
              () => UnsettledReport.fromJson(report as Map<String, dynamic>),
            ),
      ]),
    );
    return (data: data, isComplete: isComplete);
  }

  /// Stores what changed in [data] since the last load or save here.
  /// Overlapping calls are written in the order they came.
  Future<void> save(ProblemReportData data) {
    final write = _lastWrite.then(
      (_) => withCrossTabLock(_lockName, () => _merge(data)),
    );
    // A failed write reaches its own caller, not the next one in line.
    _lastWrite = write.then((_) {}, onError: (_) {});
    return write;
  }

  Future<void> _merge(ProblemReportData data) async {
    final base = _base;
    var merged = data;
    try {
      final text = await _storage.read();
      if (text != null) {
        final (data: stored, :isComplete) = _parse(text);
        if (!isComplete) {
          _keepStored = true;
        } else if (base != null) {
          merged = data.rebased(stored, from: base);
        }
      }
    } on Object catch (e) {
      _logger.warning('Problem report file could not be read', error: e);
      _keepStored = true;
    }
    await _write(merged);
    _base = data;
  }

  Future<void> _write(ProblemReportData data) async {
    await _storage.write(jsonEncode(data.toJson()), keepStored: _keepStored);
    _keepStored = false;
  }
}
