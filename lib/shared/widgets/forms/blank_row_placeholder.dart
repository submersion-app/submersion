import 'package:flutter/widgets.dart';

import 'package:submersion/l10n/arb/app_localizations.dart';

/// What a blank editable row shows: the row's [own] placeholder, or else a
/// muted "Not set" (issue #5936). Without it a blank row showed its label
/// and nothing beside it, so nothing said the space took input.
///
/// The default gives way while the field is [focused]: the caret then marks
/// where to type, and "Not set" beside a unit read as "Not set m". A row's
/// own placeholder stays, since it can carry a value (a site's altitude).
/// A [BlankRowCue] above can turn the default off.
///
/// Looked up without throwing: a host with no app localizations (a consumer
/// test that pumps a bare MaterialApp) gets no cue rather than a build
/// error, as `context.l10n` would give it.
String? blankRowPlaceholder(
  BuildContext context,
  String? own, {
  bool focused = false,
}) {
  if (own != null) return own;
  if (focused) return null;
  final cue = context.dependOnInheritedWidgetOfExactType<BlankRowCue>();
  if (cue != null && !cue.shown) return null;
  return Localizations.of<AppLocalizations>(
    context,
    AppLocalizations,
  )?.common_placeholder_notSet;
}

/// Whether blank rows below show the default "Not set" of
/// [blankRowPlaceholder]. Bulk edit turns it off for a field it leaves
/// alone: there a blank field writes nothing, so "Not set" would misread
/// as the dives having no value. Kept in the tree whatever [shown] is, so
/// flipping it keeps the rows below, and their focus, in place.
class BlankRowCue extends InheritedWidget {
  const BlankRowCue({super.key, required this.shown, required super.child});

  final bool shown;

  @override
  bool updateShouldNotify(BlankRowCue oldWidget) => shown != oldWidget.shown;
}
