import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/voice_actions/domain/voice_answer.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Past this many days a date says more than a day count.
const int _maxDaysAgo = 30;

/// When and where [dive] was, how deep and how long.
///
/// Whatever the dive does not have is left out. Dive times are wall clock
/// stored as UTC, so [nowWallClockUtc] has to be in that frame too.
String lastDiveSentence({
  required AppLocalizations l10n,
  required UnitFormatter units,
  required Dive dive,
  required DateTime nowWallClockUtc,
}) {
  final site = dive.site?.name.trim() ?? '';
  final when = _when(l10n, units, dive.effectiveEntryTime, nowWallClockUtc);
  final details = [
    ?_depth(units, dive.maxDepth),
    ?_runtime(l10n, dive.measuredRuntime),
  ];
  final text = details.fold(
    site.isEmpty ? when : l10n.voiceActions_lastDive_atSite(when, site),
    l10n.voiceActions_lastDive_withDetail,
  );
  return l10n.voiceActions_lastDive_sentence(text);
}

String divesThisYearSentence(AppLocalizations l10n, int count) =>
    l10n.voiceActions_yearCount(count);

/// Why there is no answer, for every kind except [VoiceAnswerKind.answered].
String voiceRefusalSentence(AppLocalizations l10n, VoiceAnswerKind kind) =>
    switch (kind) {
      VoiceAnswerKind.answered => throw ArgumentError.value(
        kind,
        'kind',
        'is not a refusal',
      ),
      VoiceAnswerKind.noDives => l10n.voiceActions_noDives,
      VoiceAnswerKind.locked => l10n.voiceActions_locked,
      VoiceAnswerKind.demoMode => l10n.voiceActions_demoMode,
      VoiceAnswerKind.unreadable => l10n.voiceActions_unreadable,
      VoiceAnswerKind.folderUnreachable => l10n.voiceActions_folderUnreachable,
      VoiceAnswerKind.upgradePending => l10n.voiceActions_upgradePending,
    };

String _when(
  AppLocalizations l10n,
  UnitFormatter units,
  DateTime entry,
  DateTime now,
) {
  // Calendar days: a dive at 23:30 is yesterday's ten minutes past midnight.
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(entry.year, entry.month, entry.day)).inDays;
  return switch (days) {
    <= 0 => l10n.voiceActions_lastDive_today,
    1 => l10n.voiceActions_lastDive_yesterday,
    <= _maxDaysAgo => l10n.voiceActions_lastDive_daysAgo(days),
    _ => l10n.voiceActions_lastDive_onDate(units.formatDate(entry)),
  };
}

/// With a space before the unit, which a voice reads better than "18.3m".
String? _depth(UnitFormatter units, double? meters) {
  if (meters == null || meters <= 0) return null;
  return '${formatFixedForDisplay(units.convertDepth(meters), 1)} '
      '${units.depthSymbol}';
}

String? _runtime(AppLocalizations l10n, Duration? runtime) {
  final minutes = runtime?.inMinutes ?? 0;
  return minutes <= 0 ? null : l10n.voiceActions_lastDive_minutes(minutes);
}
