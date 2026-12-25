import 'dart:convert';

import 'package:intl/intl.dart' show Bidi;

import 'package:submersion/features/safety/domain/entities/surface_status.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Raised when the document changes in a way an older widget cannot read.
const _version = 1;

/// Where the widget puts a clock time, which only it can format: the phone's
/// zone may change without the app running.
const _time = '{time}';

/// What the iOS widget and Live Activity show for [status], as JSON.
///
/// The labels travel with it, in the language the app is set to, so the
/// widget has no translations of its own to drift. `SurfacePayload.swift`
/// reads this document. The same status always gives the same text, which is
/// how the coordinator knows there is nothing new to publish.
String surfaceStatusPayload(
  SurfaceStatus status, {
  required AppLocalizations l10n,
  required String language,
  required bool use24Hour,
}) => jsonEncode({
  'version': _version,
  'lastDiveEnd': status.lastDiveEnd?.millisecondsSinceEpoch,
  'noFlyUntil': status.noFly?.until.millisecondsSinceEpoch,
  'inWaterSince': status.inWaterSince?.millisecondsSinceEpoch,
  'use24Hour': use24Hour,
  'language': language,
  'rightToLeft': Bidi.isRtlLanguage(language),
  'labels': {
    'surfaceInterval': l10n.plannerSeries_surfaceInterval,
    'surfaceIntervalShort': l10n.surfaceStatus_surfaceIntervalShort,
    'noFly': l10n.surfaceStatus_noFly,
    'since': l10n.surfaceStatus_since(_time),
    'until': l10n.safetyHub_noFly_until(_time),
    'guideline': _guideline(status.noFly, l10n),
    'clear': l10n.safetyHub_noFly_clear_title,
    'noRecentDives': l10n.surfaceStatus_noRecentDives,
    'inWater': l10n.surfaceStatus_inWater,
    'didYouSurface': l10n.surfaceStatus_didYouSurface,
  },
});

String? _guideline(NoFlyStatus? noFly, AppLocalizations l10n) {
  if (noFly == null) return null;
  final hours = noFly.interval.inHours;
  return switch (noFly.category) {
    NoFlyCategory.single => l10n.surfaceStatus_guideline_single(hours),
    NoFlyCategory.repetitive => l10n.surfaceStatus_guideline_repetitive(hours),
    NoFlyCategory.deco => l10n.surfaceStatus_guideline_deco(hours),
  };
}
