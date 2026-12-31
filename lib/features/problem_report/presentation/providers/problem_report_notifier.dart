import 'dart:async';
import 'dart:typed_data';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/problem_report/data/debug_log/log_sealer.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/debug_log_snapshot.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';

const _logger = LoggerService('ProblemReportNotifier');

enum SendPhase {
  idle,
  sending,

  /// Similar issues are on offer; nothing has been published.
  choosing,
  published,
}

/// What became of removing a report.
enum RemoveResult {
  removed,

  /// The relay could not be asked, so nothing was removed.
  relayFailed,

  /// The relay has forgotten the report, but this device could not save that
  /// and still lists it. Asking the relay again does no harm.
  notSaved,
}

class ProblemReportState {
  const ProblemReportState({
    required this.data,
    this.phase = SendPhase.idle,
    this.similar = const [],
    this.error,
    this.published,
    this.saveFailed = false,
    this.target = const TargetUndecided(),
    this.logNotSent = false,
  });

  final ProblemReportData data;
  final SendPhase phase;
  final List<SimilarIssue> similar;

  /// Why the last send failed; null once the draft changes or is sent again.
  final RelayException? error;

  /// The report just sent, in [SendPhase.published]. With a draft beside it,
  /// an earlier version turned out to be public and the draft holds what was
  /// written since.
  final SentReport? published;

  /// Whether the last save failed, so that [data] is only in memory.
  final bool saveFailed;

  /// What the last send was to do with the report, for a retry. Kept here
  /// because a browser's Back button ends the page that knew it.
  final SendTarget target;

  /// Whether [published] had arrived earlier without the log that was to go
  /// with this send. The relay cannot add one to it.
  final bool logNotSent;

  /// The reports that got no answer, so that nobody knows whether they are
  /// public. The draft is one of them after such a send, but not during the
  /// next: that one may still be answered.
  List<UnsettledReport> get unanswered => [
    if (phase != SendPhase.sending) ?data.draft?.unanswered,
    ...data.unsettled,
  ];

  /// The same phase with other [data] or another outcome of saving it.
  ProblemReportState copyWith({ProblemReportData? data, bool? saveFailed}) =>
      ProblemReportState(
        data: data ?? this.data,
        saveFailed: saveFailed ?? this.saveFailed,
        phase: phase,
        similar: similar,
        error: error,
        published: published,
        target: target,
        logNotSent: logNotSent,
      );
}

/// The report being written and the ones already sent.
class ProblemReportNotifier extends AsyncNotifier<ProblemReportState> {
  static const _saveDelay = Duration(milliseconds: 500);

  Timer? _pendingSave;

  /// The data as last loaded or saved here.
  late ProblemReportData _stored;

  ProblemReportStore get _store => ref.read(problemReportStoreProvider);

  @override
  Future<ProblemReportState> build() async {
    ref.onDispose(() => _pendingSave?.cancel());
    final data = await ref.watch(problemReportStoreProvider).load();
    _stored = data;
    return ProblemReportState(data: data);
  }

  /// Takes a change to the draft and saves it after a short pause. Similar
  /// issues and errors belonged to the old text, so they go.
  void edit(ProblemReportDraft draft) {
    final current = state.requireValue;
    if (current.phase == SendPhase.sending) return;
    state = AsyncData(
      ProblemReportState(
        data: current.data.withDraft(draft),
        saveFailed: current.saveFailed,
      ),
    );
    _pendingSave?.cancel();
    _pendingSave = Timer(_saveDelay, () => unawaited(flush()));
  }

  /// Saves now, for when the page closes or the app goes to the background.
  /// Without a change nothing is written: a file that was locked when it was
  /// read must not make way for the empty form shown in its place. False when
  /// the data is still only in memory.
  Future<bool> flush() async {
    _pendingSave?.cancel();
    _pendingSave = null;
    if (!ref.mounted) return false;
    final data = state.value?.data;
    if (data == null || identical(data, _stored)) return true;
    final failed = !await _save(data);
    if (!ref.mounted) return !failed;
    final current = state.requireValue;
    if (current.saveFailed != failed) {
      state = AsyncData(current.copyWith(saveFailed: failed));
    }
    return !failed;
  }

  Future<bool> _save(ProblemReportData data) async {
    try {
      await _store.save(data);
    } on Object catch (e) {
      _logger.warning('Problem report could not be saved', error: e);
      return false;
    }
    _stored = data;
    return true;
  }

  /// Saves what [remove] leaves before showing it. The other way round, a save
  /// that fails would hide something that is back after a restart. False when
  /// it failed; nothing has changed then.
  Future<bool> _saveRemoval(
    ProblemReportData Function(ProblemReportData data) remove,
  ) async {
    final before = state.requireValue.data;
    final after = remove(before);
    if (!await _save(after)) return false;
    if (!ref.mounted) return true;
    final current = state.requireValue;
    state = AsyncData(
      current.copyWith(
        // Something else may have changed during the save.
        data: identical(current.data, before) ? after : remove(current.data),
        saveFailed: false,
      ),
    );
    await flush();
    return true;
  }

  /// Deletes the draft. One on its way can no longer be taken back. False when
  /// it is still there, because this device could not save the change.
  Future<bool> discard() async {
    if (state.requireValue.phase == SendPhase.sending) return false;
    final isSaved = await _saveRemoval((data) => data.withDraft(null));
    // A draft that was never stored cannot come back either.
    if (!isSaved && _stored.draft != null) return false;
    if (!ref.mounted) return true;
    final current = state.requireValue;
    state = AsyncData(
      ProblemReportState(
        data: isSaved ? current.data : current.data.withDraft(null),
        saveFailed: current.saveFailed,
      ),
    );
    return true;
  }

  /// Starts a new visit to the preview. What an earlier one left behind, such
  /// as an error to retry, must not send without the diver agreeing again. Nor
  /// must an earlier copy of the debug log.
  void startPreview() {
    final current = state.requireValue;
    if (current.phase == SendPhase.sending) return;
    ref.invalidate(debugLogSnapshotProvider);
    state = AsyncData(
      ProblemReportState(data: current.data, saveFailed: current.saveFailed),
    );
  }

  /// Sends the draft, with the debug log if it is to go along. Every failure
  /// keeps the draft.
  Future<void> send(SendTarget target) async {
    final before = state.requireValue;
    final draft = before.data.draft;
    if (draft == null || before.phase == SendPhase.sending) return;
    state = AsyncData(
      ProblemReportState(
        data: before.data,
        saveFailed: before.saveFailed,
        phase: SendPhase.sending,
        similar: before.similar,
        target: target,
      ),
    );

    final earlier = draft.unconfirmed;
    var sends = earlier;
    try {
      final relay = ref.read(reportRelayClientProvider);
      final log = await _logFor(draft);
      if (earlier.isNotEmpty) {
        final found = await relay.find(draft.token);
        if (found != null) {
          return await _published(
            draft,
            found,
            earlier,
            wantedLog: log != null,
          );
        }
      }
      final environment = await ref.read(reportEnvironmentProvider.future);
      final textHash = formatReport(
        draft,
        environment,
        hasLog: log != null,
      ).hash;
      final sealed = log == null ? null : await _seal(log, draft.reportId);
      // Stored before the request: if the answer is lost and the app closed,
      // only this can find the report again, and sending it anew would publish
      // it twice.
      sends = [
        for (final send in earlier)
          if (send.textHash != textHash) send,
        (
          title: draft.title.trim(),
          fingerprint: draftFingerprint(draft),
          textHash: textHash,
          hasLog: log != null,
          sentAt: DateTime.now().toUtc(),
        ),
      ];
      if (!await _replaceDraft(draft.withUnconfirmed(sends))) {
        throw const RelayException(RelayError.notSaved);
      }
      final result = await relay.send(
        draft: draft,
        environment: environment,
        installationId: before.data.installationId,
        target: target,
        sealedLog: sealed,
      );
      switch (result) {
        case SendPublished():
          await _published(draft, result, sends, wantedLog: log != null);
        case SendNeedsChoice(:final issues):
          await _replaceDraft(draft.withUnconfirmed(const []));
          state = AsyncData(
            ProblemReportState(
              data: state.requireValue.data,
              saveFailed: state.requireValue.saveFailed,
              phase: SendPhase.choosing,
              similar: issues,
            ),
          );
      }
    } on Object catch (e, stackTrace) {
      if (e is! RelayException) {
        _logger.error('Sending failed', error: e, stackTrace: stackTrace);
      }
      final error = e is RelayException
          ? e
          : const RelayException(RelayError.unexpected, resultUnknown: true);
      // A refusal settles this send only: the relay limits and blocks before
      // it looks at what became of an earlier one.
      await _replaceDraft(
        draft.withUnconfirmed(error.resultUnknown ? sends : earlier),
      );
      state = AsyncData(
        ProblemReportState(
          data: state.requireValue.data,
          saveFailed: state.requireValue.saveFailed,
          phase: before.phase == SendPhase.choosing
              ? SendPhase.choosing
              : SendPhase.idle,
          similar: [
            for (final issue in before.similar)
              if (error.error != RelayError.targetClosed ||
                  target is! TargetComment ||
                  issue.number != target.issueNumber)
                issue,
          ],
          error: error,
          target: target,
        ),
      );
    }
  }

  /// Switches the log off and repeats the last send.
  Future<void> sendWithoutLog() async {
    final current = state.requireValue;
    final draft = current.data.draft;
    if (draft == null || current.phase == SendPhase.sending) return;
    state = AsyncData(
      current.copyWith(
        data: current.data.withDraft(draft.copyWith(includeLog: false)),
      ),
    );
    await send(current.target);
  }

  /// The log that goes with [draft]: the one the preview showed. Null when
  /// there is none, which the preview has said as well.
  Future<DebugLogSnapshot?> _logFor(ProblemReportDraft draft) async {
    if (!draft.wantsLog || !ref.read(isLogOfferedProvider)) {
      return null;
    }
    try {
      final log = await ref.read(debugLogSnapshotProvider.future);
      return log.isEmpty ? null : log;
    } on Object {
      return null;
    }
  }

  /// Seals [log] before anything is on its way, so a failure is no send whose
  /// outcome is unknown. The report can still go without the log.
  Future<Uint8List> _seal(DebugLogSnapshot log, String reportId) async {
    try {
      return await sealLog(
        text: log.text,
        reportId: reportId,
        publicKeys: ref.read(maintainerLogKeysProvider),
      );
    } on Object catch (e, stackTrace) {
      _logger.error(
        'Debug log could not be sealed',
        error: e,
        stackTrace: stackTrace,
      );
      throw const RelayException(RelayError.logRefused);
    }
  }

  /// Asks the relay where each report stands, in one request. False when it
  /// could not be asked; the last known states then stay. The relay forgets a
  /// report 30 days after its issue is closed, so a sent one it no longer
  /// knows counts as closed.
  ///
  /// An unanswered one it does not know stays as it is, because the relay may
  /// still be publishing it. The diver can [remove] it, or [discard] it with
  /// its draft.
  Future<bool> refreshStatuses() async {
    final sent = state.requireValue.data.sent;
    final unanswered = state.requireValue.unanswered;
    if (sent.isEmpty && unanswered.isEmpty) return true;
    final Map<String, SentReportState> known;
    try {
      known = await ref.read(reportRelayClientProvider).status([
        for (final report in sent) report.token,
        for (final report in unanswered) report.token,
      ]);
    } on RelayException {
      return false;
    }
    if (!ref.mounted) return false;
    if (sent.isNotEmpty) {
      // Only for reports that were asked about: one sent in the meantime is
      // missing from the answer as well.
      final states = {
        for (final report in sent)
          report.token: known[report.token] ?? SentReportState.closed,
      };
      await _replaceSent([
        for (final report in state.requireValue.data.sent)
          report.copyWith(state: states[report.token]),
      ]);
    }
    for (final report in unanswered) {
      final reportState = known[report.token];
      if (reportState == null) continue;
      if (!await _settle(report, reportState)) return false;
    }
    return true;
  }

  /// Lists [asked], which turned out to be public. False when the relay could
  /// not be asked where.
  Future<bool> _settle(
    UnsettledReport asked,
    SentReportState reportState,
  ) async {
    final SendPublished? found;
    try {
      if (!ref.mounted) return false;
      found = await ref.read(reportRelayClientProvider).find(asked.token);
    } on RelayException {
      return false;
    }
    if (!ref.mounted) return false;
    final current = state.requireValue;
    // The diver may have removed it meanwhile, or be sending it again.
    final report = current.unanswered
        .where((report) => report.reportId == asked.reportId)
        .firstOrNull;
    if (found == null || report == null) return true;
    final (:data, entry: _) = _withPublished(report, found, reportState);
    state = AsyncData(
      current.data.draft?.reportId == report.reportId
          // An error or a choice left by its last send is settled as well.
          ? ProblemReportState(data: data, saveFailed: current.saveFailed)
          : current.copyWith(data: data),
    );
    await flush();
    return true;
  }

  /// The entry for [report], titled as the text that became public.
  SentReport _sentReport(UnsettledReport report, SendPublished result) {
    final arrived = report.sends
        .where((send) => send.textHash == result.textHash)
        .firstOrNull;
    return SentReport(
      reportId: report.reportId,
      token: report.token,
      title: (arrived ?? report.sends.first).title,
      issueNumber: result.issueNumber,
      issueUrl: result.issueUrl,
      sentAt: arrived?.sentAt ?? DateTime.now().toUtc(),
      isComment: result.isComment,
      hasLog: arrived?.hasLog ?? false,
    );
  }

  /// Forgets a sent or unsettled report, at the relay first: without its token
  /// the diver could never ask for that again.
  Future<RemoveResult> remove(String reportId) async {
    final ProblemReportData(:sent, :unsettled) = state.requireValue.data;
    final token = [
      for (final report in sent)
        if (report.reportId == reportId) report.token,
      for (final report in unsettled)
        if (report.reportId == reportId) report.token,
    ].firstOrNull;
    if (token == null) return RemoveResult.removed;
    try {
      await ref.read(reportRelayClientProvider).delete(token);
    } on RelayException {
      return RemoveResult.relayFailed;
    }
    final isSaved = await _saveRemoval(
      (data) => data.copyWith(
        sent: [
          for (final other in data.sent)
            if (other.reportId != reportId) other,
        ],
        unsettled: [
          for (final other in data.unsettled)
            if (other.reportId != reportId) other,
        ],
      ),
    );
    return isSaved ? RemoveResult.removed : RemoveResult.notSaved;
  }

  /// The data once [report] is known to be public, and its entry in the list.
  /// What became public is the text of one of its sends, or one that another
  /// browser tab sent. If the draft says something else by now, it stays as a
  /// report of its own.
  ///
  /// The report is listed already if that other tab sent it before this one
  /// loaded the list. Its entry then stays: it has the title that is public.
  ({ProblemReportData data, SentReport entry}) _withPublished(
    UnsettledReport report,
    SendPublished result, [
    SentReportState reportState = SentReportState.open,
  ]) {
    final data = state.requireValue.data;
    final listed = data.sent
        .where((other) => other.reportId == report.reportId)
        .firstOrNull;
    final entry =
        listed ?? _sentReport(report, result).copyWith(state: reportState);
    final text = report.sends
        .where((send) => send.textHash == result.textHash)
        .firstOrNull;
    final draft = data.draft;
    final ProblemReportDraft? left;
    if (draft == null || draft.reportId != report.reportId) {
      left = draft;
    } else {
      left = text?.fingerprint == draftFingerprint(draft)
          ? null
          : draft.asNewReport();
    }
    return (
      data: data
          .withDraft(left)
          .copyWith(
            sent: [if (listed == null) entry, ...data.sent],
            unsettled: [
              for (final other in data.unsettled)
                if (other.reportId != report.reportId) other,
            ],
          ),
      entry: entry,
    );
  }

  /// Ends a send of [draft] whose report is public. [wantedLog] tells whether
  /// this send was to take the debug log along.
  Future<void> _published(
    ProblemReportDraft draft,
    SendPublished result,
    List<UnconfirmedSend> sends, {
    required bool wantedLog,
  }) {
    final (:data, :entry) = _withPublished(
      UnsettledReport(
        reportId: draft.reportId,
        token: draft.token,
        sends: sends,
      ),
      result,
    );
    state = AsyncData(
      ProblemReportState(
        data: data,
        saveFailed: state.requireValue.saveFailed,
        phase: SendPhase.published,
        published: entry,
        logNotSent:
            wantedLog &&
            sends.any(
              (send) => send.textHash == result.textHash && !send.hasLog,
            ),
      ),
    );
    return flush();
  }

  Future<bool> _replaceDraft(ProblemReportDraft draft) {
    final current = state.requireValue;
    state = AsyncData(current.copyWith(data: current.data.withDraft(draft)));
    return flush();
  }

  Future<bool> _replaceSent(List<SentReport> sent) {
    final current = state.requireValue;
    state = AsyncData(
      current.copyWith(data: current.data.copyWith(sent: sent)),
    );
    return flush();
  }
}
