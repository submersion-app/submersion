import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/agent_access/data/diver_context.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/voice_actions/data/last_done_dive.dart';
import 'package:submersion/features/voice_actions/domain/voice_answer.dart';
import 'package:submersion/features/voice_actions/domain/voice_question.dart';
import 'package:submersion/features/voice_actions/domain/voice_sentences.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Answers a [VoiceQuestion] from the open database, in the active diver's
/// language and units.
///
/// A failed read throws. "No dives" is only ever said after a read that
/// worked.
class VoiceAnswerer {
  VoiceAnswerer({DateTime Function()? nowWallClockUtc})
    : _now = nowWallClockUtc ?? NoFlyService.wallClockNowUtc;

  final DateTime Function() _now;
  final DiveRepository _dives = DiveRepository();
  final DiverRepository _divers = DiverRepository();
  final DiverSettingsRepository _settings = DiverSettingsRepository();
  final InsightsRepository _insights = InsightsRepository();

  Future<VoiceAnswer> answer(VoiceQuestion question) async {
    final diverId = await _diverId();
    if (diverId == null) return _noDives(l10nForLocaleTag('system'));

    final settings =
        await _settings.getSettingsForDiver(diverId) ?? const AppSettings();
    final l10n = l10nForLocaleTag(settings.locale);
    final now = _now();

    switch (question) {
      case VoiceQuestion.lastDive:
        final dive = await _lastDive(diverId, now);
        if (dive == null) return _noDives(l10n);
        // Loads the month names, which a running app gets from its delegates.
        await GlobalMaterialLocalizations.delegate.load(
          Locale(l10n.localeName),
        );
        // Dates and decimals follow Intl's locale, which only a running app
        // sets. Scoped to this sentence, so nothing else sees it.
        return Intl.withLocale(
              l10n.localeName,
              () => VoiceAnswer(
                VoiceAnswerKind.answered,
                lastDiveSentence(
                  l10n: l10n,
                  units: UnitFormatter(settings),
                  dive: dive,
                  nowWallClockUtc: now,
                ),
              ),
            )
            as VoiceAnswer;
      case VoiceQuestion.divesThisYear:
        final year = await _insights.getYearStats(now.year, diverId: diverId);
        if (year.diveCount == 0 && await _lastDive(diverId, now) == null) {
          return _noDives(l10n);
        }
        return VoiceAnswer(
          VoiceAnswerKind.answered,
          divesThisYearSentence(l10n, year.diveCount),
        );
    }
  }

  Future<Dive?> _lastDive(String diverId, DateTime now) =>
      lastDoneDive(dives: _dives, diverId: diverId, nowWallClockUtc: now);

  /// The active diver, else the default one, else null.
  Future<String?> _diverId() async {
    try {
      return await DiverContextLoader(
        db: () => DatabaseService.instance.database,
        divers: _divers,
        settings: _settings,
        localeTag: 'system',
        activeDiverId: _divers.getActiveDiverIdFromSettings,
      ).resolveDiverId(null);
    } on AgentToolException catch (e) {
      if (e.code != AgentToolErrorCode.unknownDiver) rethrow;
      return null;
    }
  }

  VoiceAnswer _noDives(AppLocalizations l10n) => VoiceAnswer(
    VoiceAnswerKind.noDives,
    voiceRefusalSentence(l10n, VoiceAnswerKind.noDives),
  );
}
