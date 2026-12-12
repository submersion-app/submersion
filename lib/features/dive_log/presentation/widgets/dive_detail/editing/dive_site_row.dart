import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/utils/dive_type_autofill.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_gear_geofence.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_site_assignment.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_area_anchor_repository.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/models/site_area_anchor.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_suggestion_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_picker/site_picker_sheet.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/site_types/presentation/providers/site_type_providers.dart';
import 'package:submersion/features/weather/domain/services/altitude_resolver.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/form_caption.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

const _log = LoggerService('DiveSiteRow');

/// The site row of the header editor: the site's name, where it is under
/// it, and a clear button. Picking or clearing applies the site's rules to
/// the other cards ([assignDiveSite]).
class DiveSiteRow extends ConsumerWidget {
  const DiveSiteRow({super.key, required this.session});

  final EditSession<Dive> session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final site = session.valueOf(diveSiteField);
    final where = site?.locationString ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        FormRow.picker(
          label: l10n.diveLog_edit_row_site,
          value: site?.name,
          placeholder: l10n.diveLog_edit_row_addSite,
          onTap: () => pickSiteForSitting(
            context,
            ref,
            session,
            near: _suggestedPoint(ref, session),
          ),
          onClear: site == null
              ? null
              : () => readDiveSiteAssigner(context)(session, null),
          clearTooltip: l10n.common_action_remove,
        ),
        if (where.isNotEmpty) FormCaption(where),
      ],
    );
  }
}

/// The point the dive's site suggestion found (its photos' location, say),
/// when the page already holds that suggestion: the suggestion card watches
/// it, so the row reads what the card shows and starts no matching of its
/// own. Null once the diver has turned the suggestion down in the sitting
/// (issue #5627).
GeoPoint? _suggestedPoint(WidgetRef ref, EditSession<Dive> session) {
  if (session.isHeld(siteSuggestionDismissKey)) return null;
  final suggestion = siteSuggestionForDiveProvider(session.working.id);
  if (!ref.exists(suggestion)) return null;
  return ref.read(suggestion).value?.point;
}

/// Puts a site on the dive of a sitting, with its rules ([assignDiveSite]).
typedef DiveSiteAssigner =
    void Function(EditSession<Dive> session, DiveSite? site);

/// An [assignDiveSite] with everything it reads taken from [context]'s
/// providers now: the dive types read and the altitude lookup can answer
/// after the widget that asked has gone.
DiveSiteAssigner readDiveSiteAssigner(BuildContext context) {
  final container = ProviderScope.containerOf(context, listen: false);
  final resolver = AltitudeResolver(
    elevationService: container.read(elevationServiceProvider),
  );
  final sites = container.read(siteRepositoryProvider);
  // The site's own list replaces what its types add under the diver's
  // mapping (issue #2026).
  Future<List<String>> siteDiveTypeIds(DiveSite site) async {
    final own = site.diveTypeIds;
    return resolveSiteDiveTypeIds(
      siteDiveTypeIds: own,
      siteTypes: own != null
          ? const []
          : await container.read(siteTypesForSiteProvider(site.id).future),
      diveTypes: await container.read(diveTypesProvider.future),
      links: own != null
          ? const []
          : await container.read(siteTypeDiveTypeLinksProvider.future),
    );
  }

  return (session, site) {
    final before = session.working.site?.id;
    assignDiveSite(
      session,
      site,
      siteDiveTypeIds: (_) => siteDiveTypeIds(site!),
      resolver: resolver,
      writeSiteAltitude: sites.fillSiteAltitudeIfEmpty,
    );
    // A new site also brings, or offers, its location's equipment set: a
    // rule of the gear's, kept out of the site rules (issue #4527, plan 5).
    if (session.working.site?.id != before) {
      reevaluateGearForSite(session, read: container.read);
    }
  };
}

const _pickerOpenKey = 'sitePickerOpen';

/// Opens the site picker for the dive [session] holds, and puts the site
/// picked or created on the dive. One sheet at a time: a second tap while
/// the first is opening does nothing.
///
/// The picker searches around the dive's own GPS, else around [near] when
/// given (the point a site suggestion found, which may be older than the
/// dive's GPS), else around where its photos place it (issue #5627), else
/// around the sites of its trip, and only lacking all of these around the
/// device's location. A measured fix outranks [near], as it does when the
/// suggestion picks its point. A new site made from the picker starts at
/// the point the picker used; with none, it starts with no location. The
/// lookups run under the one-sheet guard.
///
/// A site created from the picker exists at once and outlives a cancelled
/// sitting; only the dive's link to it is held.
Future<void> pickSiteForSitting(
  BuildContext context,
  WidgetRef ref,
  EditSession<Dive> session, {
  GeoPoint? near,
}) async {
  if (session.recall<bool>(_pickerOpenKey) ?? false) return;
  session.remember(_pickerOpenKey, true);
  try {
    // Read now: the sheet can close after this widget has gone.
    final assign = readDiveSiteAssigner(context);
    final anchors = ref.read(siteAreaAnchorRepositoryProvider);
    final media = ref.read(mediaRepositoryProvider);
    final dive = session.working;
    var gps = _ownGpsOf(dive) ?? near;
    if (gps == null) {
      final photo = await _photoPointOf(media, dive.id);
      // GPS that reached the dive during the lookup comes first.
      gps = _ownGpsOf(session.working) ?? photo;
    }
    // A known point needs no inference.
    final area = gps == null ? await _areaOf(ref, anchors, dive) : null;
    // A sitting saved or cancelled while the photos or the area loaded
    // opens no picker.
    if (!context.mounted || session.isDisposed || session.isFrozen) return;
    final site = await pickOrCreateSite(
      context,
      ref,
      selectedSiteId: dive.site?.id,
      diveLocation: gps,
      areaAnchor: area,
      newSiteSeedLocation: gps,
    );
    if (site == null || session.isDisposed || session.isFrozen) return;
    assign(session, site);
  } finally {
    if (!session.isDisposed) session.remember(_pickerOpenKey, false);
  }
}

/// The dive's own GPS: its entry fix, else its exit fix.
GeoPoint? _ownGpsOf(Dive dive) => dive.entryLocation ?? dive.exitLocation;

/// Where the photos of the dive [diveId] place it: the fix nearest its
/// entry time, the point its site suggestion uses too. Read directly, so it
/// holds when the dive has no suggestion (a located site, or one the diver
/// dismissed). Null when there is none; never fails the picker.
Future<GeoPoint?> _photoPointOf(MediaRepository media, String diveId) async {
  try {
    final fixes = await media.getBestPhotoGpsForDives([diveId]);
    return fixes[diveId]?.location;
  } catch (error, stackTrace) {
    _log.warning(
      'Could not read where the dive\'s photos place it for the site picker',
      error: error,
      stackTrace: stackTrace,
    );
    return null;
  }
}

/// Where [dive] probably was, from its trip's sites: the trip it is filed
/// in, else the one covering its day. Null when there is none; never fails
/// the picker.
Future<SiteAreaAnchor?> _areaOf(
  WidgetRef ref,
  SiteAreaAnchorRepository anchors,
  Dive dive,
) async {
  try {
    final diverId =
        dive.diverId ?? await ref.read(validatedCurrentDiverIdProvider.future);
    return await anchors.forDive(
      at: dive.effectiveEntryTime,
      tripId: dive.tripId ?? dive.trip?.id,
      diverId: diverId,
      excludeDiveIds: [dive.id],
    );
  } catch (error, stackTrace) {
    _log.warning(
      'Could not work out the area of the dive for the site picker',
      error: error,
      stackTrace: stackTrace,
    );
    return null;
  }
}
