import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A linked dive's group label in the By dive view: its number and site,
/// else its date. Shared by the group header and the Library's scrubber,
/// so the two always name a group alike (issue #5449).
///
/// Unlinked has no plain header: its section heading names it (issue
/// #4224).
String mediaDiveGroupLabel({
  required int? diveNumber,
  required String? siteName,
  required DateTime? diveDateTime,
  required UnitFormatter units,
  required AppLocalizations l10n,
}) {
  final parts = <String>[
    if (diveNumber != null) '#$diveNumber',
    if (siteName != null && siteName.isNotEmpty) siteName,
  ];
  if (parts.isEmpty) {
    if (diveDateTime != null) return units.formatDate(diveDateTime);
    // A linked dive with no number, site or date still needs a visible
    // label: the header is this view's only route to that dive, and an
    // empty string renders a zero-size, untappable target.
    return l10n.media_library_untitledDiveHeader;
  }
  return parts.join(' · ');
}

/// [template] around [name] when it has text, else [fallback] on its own:
/// an empty label renders a zero-size, untappable header, and the fallback
/// inside the template would read "Site: Site".
String mediaNamedGroupLabel(
  String? name,
  String Function(String name) template,
  String fallback,
) {
  final trimmed = name?.trim();
  return trimmed == null || trimmed.isEmpty ? fallback : template(trimmed);
}
