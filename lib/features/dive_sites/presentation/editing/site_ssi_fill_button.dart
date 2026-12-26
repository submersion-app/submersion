import 'package:flutter/material.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_plain_fields.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_ssi_fill.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_ssi_fill_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

/// Reads a dive site from SSI's locator and fills the empty details of the
/// site being edited from it (issue #5659): one more way to place a site,
/// beside Use my location and Pick from map.
///
/// Its parent rebuilds it as [enabled] changes.
class SiteSsiFillButton extends StatelessWidget {
  const SiteSsiFillButton({
    super.key,
    required this.session,
    required this.enabled,
    required this.onMoved,
  });

  final EditSession<DiveSite> session;

  /// False while another way of placing the site is at work: its position
  /// would land on top of this one.
  final bool enabled;

  /// Told the position the fill gave the site, as a move by any other way.
  final ValueChanged<GeoPoint> onMoved;

  Future<void> _fill(BuildContext context) async {
    // The card may have closed by the time the site is read.
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final controller = RecordEditScope.maybeOf<DiveSite>(context);
    // Else the field the diver was in takes the focus back as the sheet
    // closes, and a phone's keyboard covers what was filled.
    FocusManager.instance.primaryFocus?.unfocus();
    final pick = await showSiteSsiFillSheet(
      context,
      // A position the site keeps needs no place looked up for SSI's.
      lookUpPlace: siteTakesSsiPosition(session),
    );
    if (pick == null || session.isDisposed || session.isFrozen) return;
    final fill = fillSiteFromSsi(session, pick.site, place: pick.place);
    if (pick.site.location case final point? when fill.filledPosition) {
      onMoved(point);
    }
    // The website is on a card a new site does not lay out: shown, so what
    // was filled is in view, without taking the diver there.
    if (fill.filledWebsite) {
      controller?.openCard(siteWebsiteField.cardId, focus: false);
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            fill.count == 0
                ? l10n.diveSites_ssiFill_nothingToFill
                : l10n.diveSites_ssiFill_filled(fill.count),
          ),
          persist: false,
          action: fill.count == 0
              ? null
              : SnackBarAction(
                  label: l10n.diveSites_list_merge_undo,
                  onPressed: () => _undo(fill),
                ),
        ),
      );
  }

  /// Takes [fill] back. A site the diver has moved since keeps their
  /// position and loses the altitude of the place SSI gave; theirs is then
  /// looked up, as after any move, which no move did while the altitude
  /// was not empty.
  void _undo(SiteSsiFill fill) {
    final altitude = session.valueOf(siteAltitudeField);
    fill.undo();
    final point = session.valueOf(siteLocationField);
    final tookAltitude =
        altitude != null && session.valueOf(siteAltitudeField) == null;
    if (tookAltitude && point != null) onMoved(point);
  }

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      key: const ValueKey('site-edit-from-ssi'),
      onPressed: enabled ? () => _fill(context) : null,
      icon: const Icon(Icons.link, size: 16),
      label: Text(context.l10n.diveSites_edit_gps_fromSsi),
    );
  }
}
