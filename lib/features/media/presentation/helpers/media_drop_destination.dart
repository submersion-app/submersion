import 'package:equatable/equatable.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/value_objects/media_attach_target.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/providers/table_details_pane_provider.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

/// Where photos and videos dropped onto the app window are imported.
///
/// A null [target] is the Media section's library importer, which matches
/// each file to a dive by its capture time. A non-null one is the dive,
/// site or gear item on screen, which owns the files the way it does when
/// its own "add photos" action is used.
class MediaDropDestination extends Equatable {
  const MediaDropDestination({this.target});

  final MediaAttachTarget? target;

  @override
  List<Object?> get props => [target];
}

/// The [MediaDropDestination] for the screen on show at [context]: the
/// dive, site or gear item it shows, or the Media section's library importer
/// anywhere else.
MediaDropDestination mediaDropDestinationFor(
  BuildContext context,
  WidgetRef ref,
) {
  final state = GoRouterState.of(context);
  final wideWindow = ResponsiveBreakpoints.isMasterDetail(context);
  return mediaDropDestinationForRoute(
    routeName: state.topRoute?.name,
    pathParameters: state.pathParameters,
    uri: state.uri,
    isDetailVisible: (sectionKey) => isListDetailVisible(
      wideWindow: wideWindow,
      tableMode:
          ref.read(switch (sectionKey) {
            'sites' => siteListViewModeProvider,
            'equipment' => equipmentListViewModeProvider,
            'trips' => tripListViewModeProvider,
            _ => diveListViewModeProvider,
          }) ==
          ListViewMode.table,
      tableDetailsPane: ref.read(tableDetailsPaneProvider(sectionKey)),
      uri: state.uri,
    ),
  );
}

/// Whether a dive or site list is showing its selected item's detail, which
/// is what makes that item a drop's destination. Mirrors the two layouts:
///
/// - Both need a window wide enough for a detail pane ([wideWindow]); below
///   it the list stands alone, and the id left in the URL names a dive or
///   site the user cannot see.
/// - The table layout shows the pane only while its per-section toggle
///   ([tableDetailsPane]) is on, and keeps it beside the map.
/// - The list layout swaps the detail for the map (`view=map`).
bool isListDetailVisible({
  required bool wideWindow,
  required bool tableMode,
  required bool tableDetailsPane,
  required Uri uri,
}) {
  if (!wideWindow) return false;
  if (tableMode) return tableDetailsPane;
  return uri.queryParameters['view'] != 'map';
}

/// Pure form of [mediaDropDestinationFor], keyed on the deepest matched
/// route's name rather than on the path, so a sibling route such as
/// `/dives/new` or a page under a dive such as its profile editor never reads
/// as a dive detail.
///
/// On wide layouts the dive, site and equipment lists show the selected item
/// beside the list (`?selected=<id>`). That item is the destination only
/// while its detail is on screen, which [isDetailVisible] answers for the
/// route's section (`dives`, `sites` or `equipment`; see
/// [isListDetailVisible]). It still is while
/// the pane edits it (`&mode=edit`): the pane shows the item's own page,
/// unlocked, whose open sitting holds the files until Save. The dive list's
/// pane can show a site in the dive's place (`&site=<id>`), and then that
/// site is the destination. A gear item takes photos of itself, held in its
/// open sitting; the equipment page's Sets tab (`?setSelected=`) shows a
/// set, which owns none.
///
/// Every other screen, a create pane among them (its record is not saved,
/// so it cannot own files), takes photos and videos into the library, where
/// the importer matches each one to a dive by its capture time (issue
/// #5374). Before that they earned a hint naming where to drop them.
MediaDropDestination mediaDropDestinationForRoute({
  required String? routeName,
  required Map<String, String> pathParameters,
  required Uri uri,
  required bool Function(String sectionKey) isDetailVisible,
}) {
  const library = MediaDropDestination();
  switch (routeName) {
    case 'diveDetail':
      final diveId = pathParameters['diveId'];
      return diveId == null
          ? library
          : MediaDropDestination(target: DiveAttachTarget(diveId));
    case 'siteDetail':
      final siteId = pathParameters['siteId'];
      return siteId == null
          ? library
          : MediaDropDestination(target: SiteAttachTarget(siteId));
    case 'dives':
      final diveId = isDetailVisible('dives') ? _selectedDetailId(uri) : null;
      if (diveId == null) return library;
      final siteId = _nonEmpty(uri.queryParameters['site']);
      return MediaDropDestination(
        target: siteId == null
            ? DiveAttachTarget(diveId)
            : SiteAttachTarget(siteId),
      );
    case 'sites':
      final siteId = isDetailVisible('sites') ? _selectedDetailId(uri) : null;
      return siteId == null
          ? library
          : MediaDropDestination(target: SiteAttachTarget(siteId));
    // A trip takes photos of its own (issue #1746), held in its open sitting.
    case 'tripDetail':
      final tripId = pathParameters['tripId'];
      return tripId == null
          ? library
          : MediaDropDestination(target: TripAttachTarget(tripId));
    case 'trips':
      final tripId = isDetailVisible('trips') ? _selectedDetailId(uri) : null;
      return tripId == null
          ? library
          : MediaDropDestination(target: TripAttachTarget(tripId));
    case 'equipmentDetail':
      final equipmentId = pathParameters['equipmentId'];
      return equipmentId == null
          ? library
          : MediaDropDestination(target: EquipmentAttachTarget(equipmentId));
    case 'equipment':
      if (uri.queryParameters.containsKey('setSelected')) return library;
      final equipmentId = isDetailVisible('equipment')
          ? _selectedDetailId(uri)
          : null;
      return equipmentId == null
          ? library
          : MediaDropDestination(target: EquipmentAttachTarget(equipmentId));
  }
  return library;
}

/// The id of the item a list's pane shows, viewed or edited, if any. A
/// create pane (`mode=new`) shows a record that does not exist yet.
String? _selectedDetailId(Uri uri) {
  final query = uri.queryParameters;
  final mode = query['mode'];
  if (mode != null && mode != 'edit') return null;
  return _nonEmpty(query['selected']);
}

String? _nonEmpty(String? value) =>
    value == null || value.isEmpty ? null : value;
