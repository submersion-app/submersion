import 'dart:async';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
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
  /// as an error to retry, must not send without the diver agreeing again.
  void startPreview() {
    final current = state.requireValue;
    if (current.phase == SendPhase.sending) return;
    state = AsyncData(
      ProblemReportState(data: current.data, saveFailed: current.saveFailed),
    );
  }

  /// Sends the draft. Every failure keeps it.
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
      if (earlier.isNotEmpty) {
        final found = await relay.find(draft.token);
        if (found != null) return await _published(draft, found, earlier);
      }
      final environment = await ref.read(reportEnvironmentProvider.future);
      final textHash = formatReport(draft, environment).hash;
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
      );
      switch (result) {
        case SendPublished():
          await _published(draft, result, sends);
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

  /// Asks the relay where each report stands, in one request. False when it
  /// could not be asked; the last known states then stay. The relay forgets a
  /// report 30 days after its issue is closed, so a sent one it no longer
  /// knows counts as closed.
  ///
  /// An unsettled one it does not know stays as it is, because the relay may
  /// still be publishing it. The diver can [remove] it.
  Future<bool> refreshStatuses() async {
    final ProblemReportData(:sent, :unsettled) = state.requireValue.data;
    if (sent.isEmpty && unsettled.isEmpty) return true;
    final Map<String, SentReportState> known;
    try {
      known = await ref.read(reportRelayClientProvider).status([
        for (final report in sent) report.token,
        for (final report in unsettled) report.token,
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
    for (final report in unsettled) {
      final reportState = known[report.token];
      if (reportState == null) continue;
      if (!await _settle(report, reportState)) return false;
    }
    return true;
  }

  /// Lists [report], which turned out to be public. False when the relay could
  /// not be asked where.
  Future<bool> _settle(
    UnsettledReport report,
    SentReportState reportState,
  ) async {
    final SendPublished? found;
    try {
      if (!ref.mounted) return false;
      found = await ref.read(reportRelayClientProvider).find(report.token);
    } on RelayException {
      return false;
    }
    if (!ref.mounted) return false;
    final current = state.requireValue;
    final data = current.data;
    // The diver may have removed it meanwhile.
    final isPending = data.unsettled.any((r) => r.reportId == report.reportId);
    if (found == null || !isPending) return true;
    state = AsyncData(
      current.copyWith(
        data: data.copyWith(
          sent: [
            if (!data.sent.any((r) => r.reportId == report.reportId))
              _sentReport(report, found).copyWith(state: reportState),
            ...data.sent,
          ],
          unsettled: [
            for (final other in data.unsettled)
              if (other.reportId != report.reportId) other,
          ],
        ),
      ),
    );
    await flush();
    return true;
  }

  /// The entry for [report], titled as the text that became public.
  SentReport _sentReport(UnsettledReport report, SendPublished result) =>
      SentReport(
        reportId: report.reportId,
        token: report.token,
        title: report.sends
            .firstWhere(
              (send) => send.textHash == result.textHash,
              orElse: () => report.sends.first,
            )
            .title,
        issueNumber: result.issueNumber,
        issueUrl: result.issueUrl,
        sentAt: DateTime.now().toUtc(),
        isComment: result.isComment,
      );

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

  /// Records what became public. That is the text of one of [sends], or one
  /// that another browser tab sent. If [draft] says something else by now, it
  /// stays as a report of its own.
  ///
  /// The report is listed already if that other tab sent it before this one
  /// loaded the list. Its entry then stays: it has the title that is public.
  Future<void> _published(
    ProblemReportDraft draft,
    SendPublished result,
    List<UnconfirmedSend> sends,
  ) {
    final fingerprint = draftFingerprint(draft);
    final sent = sends
        .where((send) => send.textHash == result.textHash)
        .firstOrNull;
    final isCurrent = sent?.fingerprint == fingerprint;
    final data = state.requireValue.data;
    final listed = data.sent
        .where((report) => report.reportId == draft.reportId)
        .firstOrNull;
    final report =
        listed ??
        _sentReport(
          UnsettledReport(
            reportId: draft.reportId,
            token: draft.token,
            sends: sends,
          ),
          result,
        );
    state = AsyncData(
      ProblemReportState(
        data: data
            .withDraft(isCurrent ? null : draft.asNewReport())
            .copyWith(sent: [if (listed == null) report, ...data.sent]),
        saveFailed: state.requireValue.saveFailed,
        phase: SendPhase.published,
        published: report,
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
