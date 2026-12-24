import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The words for a pause choice, in Settings and in the sync conflict dialog.
String checklistRecheckPauseLabel(
  ChecklistRecheckPause pause,
  AppLocalizations l10n,
) => switch (pause) {
  ChecklistRecheckPause.off => l10n.settings_checklistRecheck_off,
  _ => l10n.settings_checklistRecheck_minutes(pause.minutes),
};
