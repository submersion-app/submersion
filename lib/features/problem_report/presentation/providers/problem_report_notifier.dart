import 'dart:async';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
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

class ProblemReportState {
  const ProblemReportState({
    required this.data,
    this.phase = SendPhase.idle,
    this.similar = const [],
    this.error,
    this.published,
  });

  final ProblemReportData data;
  final SendPhase phase;
  final List<SimilarIssue> similar;

  /// Why the last send failed; null once the draft changes or is sent again.
  final RelayException? error;

  /// The report just sent, in [SendPhase.published].
  final SentReport? published;

  /// The same phase with other [data].
  ProblemReportState withData(ProblemReportData data) => ProblemReportState(
    data: data,
    phase: phase,
    similar: similar,
    error: error,
    published: published,
  );
}

/// The report being written and the ones already sent.
class ProblemReportNotifier extends AsyncNotifier<ProblemReportState> {
  static const _saveDelay = Duration(milliseconds: 500);

  Timer? _pendingSave;

  ProblemReportStore get _store => ref.read(problemReportStoreProvider);

  @override
  Future<ProblemReportState> build() async {
    ref.onDispose(() => _pendingSave?.cancel());
    return ProblemReportState(
      data: await ref.watch(problemReportStoreProvider).load(),
    );
  }

  /// Takes a change to the draft and saves it after a short pause. Similar
  /// issues and errors belonged to the old text, so they go.
  void edit(ProblemReportDraft draft) {
    final current = state.requireValue;
    if (current.phase == SendPhase.sending) return;
    state = AsyncData(ProblemReportState(data: current.data.withDraft(draft)));
    _pendingSave?.cancel();
    _pendingSave = Timer(_saveDelay, () => unawaited(flush()));
  }

  /// Saves now, for when the page closes or the app goes to the background.
  Future<void> flush() async {
    _pendingSave?.cancel();
    _pendingSave = null;
    if (!ref.mounted) return;
    final data = state.value?.data;
    if (data == null) return;
    try {
      await _store.save(data);
    } on Object catch (e) {
      _logger.warning('Problem report could not be saved', error: e);
    }
  }

  Future<void> discard() async {
    state = AsyncData(
      ProblemReportState(data: state.requireValue.data.withDraft(null)),
    );
    await flush();
  }

  /// Sends the draft. Every failure keeps it.
  Future<void> send(SendTarget target) async {
    final before = state.requireValue;
    final draft = before.data.draft;
    if (draft == null || before.phase == SendPhase.sending) return;
    state = AsyncData(
      ProblemReportState(
        data: before.data,
        phase: SendPhase.sending,
        similar: before.similar,
      ),
    );

    final relay = ref.read(reportRelayClientProvider);
    try {
      if (draft.sendUnconfirmed) {
        final earlier = await relay.find(draft.token);
        if (earlier != null) return await _published(draft, earlier);
      }
      final environment = await ref.read(reportEnvironmentProvider.future);
      // On disk before the request, so a crash in between cannot lead to a
      // second report either.
      await _replaceDraft(draft.copyWith(sendUnconfirmed: true));
      final result = await relay.send(
        draft: draft,
        environment: environment,
        installationId: before.data.installationId,
        target: target,
      );
      switch (result) {
        case SendPublished():
          await _published(draft, result);
        case SendNeedsChoice(:final issues):
          await _replaceDraft(draft.copyWith(sendUnconfirmed: false));
          state = AsyncData(
            ProblemReportState(
              data: state.requireValue.data,
              phase: SendPhase.choosing,
              similar: issues,
            ),
          );
      }
    } on RelayException catch (e) {
      await _replaceDraft(draft.copyWith(sendUnconfirmed: e.resultUnknown));
      state = AsyncData(
        ProblemReportState(
          data: state.requireValue.data,
          phase: before.phase == SendPhase.choosing
              ? SendPhase.choosing
              : SendPhase.idle,
          similar: [
            for (final issue in before.similar)
              if (e.error != RelayError.targetClosed ||
                  target is! TargetComment ||
                  issue.number != target.issueNumber)
                issue,
          ],
          error: e,
        ),
      );
    }
  }

  /// Asks the relay where each sent report stands. False when it could not be
  /// asked; the last known states then stay.
  Future<bool> refreshStatuses() async {
    final sent = state.requireValue.data.sent;
    if (sent.isEmpty) return true;
    final Map<String, SentReportState> states;
    try {
      states = await ref.read(reportRelayClientProvider).status([
        for (final report in sent) report.token,
      ]);
    } on RelayException {
      return false;
    }
    await _replaceSent([
      for (final report in state.requireValue.data.sent)
        report.copyWith(state: states[report.token]),
    ]);
    return true;
  }

  /// Forgets a sent report, at the relay first: without its token the diver
  /// could never ask for that again.
  Future<bool> remove(String reportId) async {
    final report = state.requireValue.data.sent
        .where((r) => r.reportId == reportId)
        .firstOrNull;
    if (report == null) return true;
    try {
      await ref.read(reportRelayClientProvider).delete(report.token);
    } on RelayException {
      return false;
    }
    await _replaceSent([
      for (final other in state.requireValue.data.sent)
        if (other.reportId != reportId) other,
    ]);
    return true;
  }

  Future<void> _published(ProblemReportDraft draft, SendPublished result) {
    final report = SentReport(
      reportId: draft.reportId,
      token: draft.token,
      title: draft.title.trim(),
      issueNumber: result.issueNumber,
      issueUrl: result.issueUrl,
      sentAt: DateTime.now().toUtc(),
      isComment: result.isComment,
    );
    final data = state.requireValue.data;
    state = AsyncData(
      ProblemReportState(
        data: data.withDraft(null).copyWith(sent: [report, ...data.sent]),
        phase: SendPhase.published,
        published: report,
      ),
    );
    return flush();
  }

  Future<void> _replaceDraft(ProblemReportDraft draft) {
    final current = state.requireValue;
    state = AsyncData(current.withData(current.data.withDraft(draft)));
    return flush();
  }

  Future<void> _replaceSent(List<SentReport> sent) {
    final current = state.requireValue;
    state = AsyncData(current.withData(current.data.copyWith(sent: sent)));
    return flush();
  }
}
