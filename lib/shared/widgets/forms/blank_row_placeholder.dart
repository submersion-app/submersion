import 'package:flutter/widgets.dart';

import 'package:submersion/l10n/arb/app_localizations.dart';

/// What a blank editable row shows: the row's [own] placeholder, or else a
/// muted "Not set" (issue #5936). Without it a blank row showed its label
/// and nothing beside it, so nothing said the space took input.
///
/// Looked up without throwing: a host with no app localizations (a consumer
/// test that pumps a bare MaterialApp) gets no cue rather than a build
/// error, as `context.l10n` would give it.
String? blankRowPlaceholder(BuildContext context, String? own) =>
    own ??
    Localizations.of<AppLocalizations>(
      context,
      AppLocalizations,
    )?.common_placeholder_notSet;
