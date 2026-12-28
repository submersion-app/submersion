import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/router/track_locations.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_track_map_providers.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';
import 'package:submersion/features/tracks/application/tracks_match_controller.dart';
import 'package:submersion/features/tracks/domain/track_kind.dart';
import 'package:submersion/features/tracks/domain/track_list_item.dart';
import 'package:submersion/features/tracks/presentation/providers/tracks_providers.dart';
import 'package:submersion/features/tracks/presentation/track_item_location.dart';
import 'package:submersion/features/tracks/presentation/tracks_import.dart';
import 'package:submersion/features/tracks/presentation/widgets/delete_track_dialog.dart';
import 'package:submersion/features/tracks/presentation/widgets/tracks_list_pane.dart';
import 'package:submersion/features/tracks/presentation/widgets/tracks_map_pane.dart';
import 'package:submersion/features/tracks/presentation/widgets/tracks_match_snackbar.dart';
import 'package:submersion/features/tracks/presentation/widgets/tracks_link_proposals_dialog.dart';
import 'package:submersion/features/tracks/presentation/widgets/tracks_overview_map.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/providers/map_list_selection_provider.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/shared/widgets/map_list_layout/map_list_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

/// The Tracks area (spec 2026-10-02-tracks-navigation-consolidation-design):
/// GPS surface tracks and underwater tracks in one list and one map.
///
/// Below the master-detail breakpoint it is one column and a row opens its
/// track. At desktop width the list sits beside the overview map, a row
/// selects its track, and the map's info card opens it.
class TracksPage extends ConsumerStatefulWidget {
  const TracksPage({super.key, this.initialKind});

  /// The kind a link asked for (`/tracks?kind=...`); null leaves the
  /// current filter alone.
  final TrackKindFilter? initialKind;

  @override
  ConsumerState<TracksPage> createState() => _TracksPageState();
}

class _TracksPageState extends ConsumerState<TracksPage> {
  final _log = LoggerService.forClass(TracksPage);
  final MapController _mapController = MapController();

  /// A sweep is running: Match is disabled until it finishes, so a double
  /// tap cannot start a second sweep writing the same dives.
  bool _matching = false;

  @override
  void initState() {
    super.initState();
    // Riverpod 3 forbids provider mutation inside lifecycle callbacks; defer
    // the filter seed and the orphan recovery to a microtask.
    Future.microtask(() async {
      if (!mounted) return;
      _seedKind(widget.initialKind);
      await _recoverOrphanedTracks();
    });
  }

  @override
  void didUpdateWidget(TracksPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final kind = widget.initialKind;
    if (kind != oldWidget.initialKind) {
      Future.microtask(() {
        if (mounted) _seedKind(kind);
      });
    }
  }

  void _seedKind(TrackKindFilter? kind) {
    if (kind == null) return;
    ref.read(trackKindFilterProvider.notifier).state = kind;
  }

  /// Surfaces tracks a crash left open.
  Future<void> _recoverOrphanedTracks() async {
    if (ref.read(gpsTrackRecorderProvider).isRecording) return;
    try {
      final recovered = await ref
          .read(gpsTrackRepositoryProvider)
          .recoverOrphanedTracks();
      if (recovered.isNotEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.gpsLogger_interruptedNotice)),
        );
      }
    } catch (e, stackTrace) {
      // Recovery is best-effort; the page must render regardless.
      _log.error(
        'Orphan track recovery failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _matchNow() async {
    if (_matching) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() => _matching = true);
    final controller = ref.read(tracksMatchControllerProvider);
    var outcome = await controller.matchAll();
    // Underwater tracks with one overlapping dive are linked only once the
    // diver confirms them (#2394, #4851); the button stays disabled until
    // the answer is in.
    final proposals = outcome.linkProposals;
    if (proposals.isNotEmpty && mounted) {
      final confirmed = await showTracksLinkProposalsDialog(context, proposals);
      if (confirmed) {
        final result = await controller.linkProposals(proposals);
        outcome = outcome.afterLinking(
          linked: result.linked,
          failed: result.failed,
        );
      }
    }
    if (!mounted) return;
    setState(() => _matching = false);
    showTracksMatchOutcome(
      messenger: messenger,
      l10n: l10n,
      router: router,
      outcome: outcome,
    );
  }

  Future<void> _delete(TrackListItem item) async {
    final confirmed = await confirmDeleteTrack(context, item);
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    try {
      switch (item) {
        case GpsTrackItem():
          await ref.read(deleteTrackProvider)(item.id);
        case UnderwaterTrackItem():
          await ref.read(navTrackRepositoryProvider).delete(item.id);
      }
    } catch (e, stackTrace) {
      _log.error('Track delete failed', error: e, stackTrace: stackTrace);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.common_error_tryAgain)),
      );
      return;
    }
    if (!mounted) return;
    // A deleted track must not stay picked on the map.
    forgetDeletedTrack(ref, item);
  }

  void _open(TrackListItem item) => openTrack(context, ref, item);

  void _select(TrackListItem item) => ref
      .read(mapListSelectionProvider(kTracksSectionKey).notifier)
      .select(item.selectionKey);

  Widget _title() =>
      FeatureAppBarTitle(featureId: 'tracks', title: context.l10n.nav_tracks);

  /// Imports a track file and, where a dive computer download is offered
  /// (it needs Bluetooth, so not in the browser), opens Transfer >
  /// Navigation consoles, where routes download straight from a console.
  /// One action rather than two, so the many divers without a console see
  /// no Bluetooth button.
  Widget _importAction() {
    if (!offersLogbookChanges) return const SizedBox.shrink();
    final l10n = context.l10n;
    if (!ref.watch(deviceCapabilitiesProvider).diveComputerDownload) {
      return IconButton(
        key: const ValueKey('tracks-import'),
        icon: const Icon(Icons.file_open_outlined),
        tooltip: l10n.gpsTrack_import_action,
        onPressed: () => importTrackFile(context, ref),
      );
    }
    return PopupMenuButton<_ImportSource>(
      key: const ValueKey('tracks-import'),
      icon: const Icon(Icons.file_open_outlined),
      tooltip: l10n.gpsTrack_import_action,
      onSelected: (source) => switch (source) {
        _ImportSource.file => importTrackFile(context, ref),
        _ImportSource.navConsole => context.go(_navConsolesLocation),
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          key: const ValueKey('tracks-import-file'),
          value: _ImportSource.file,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.file_open_outlined),
            title: Text(l10n.gpsTrack_import_fromFile),
          ),
        ),
        PopupMenuItem(
          key: const ValueKey('tracks-import-nav-console'),
          value: _ImportSource.navConsole,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.route),
            title: Text(l10n.tracks_import_fromNavConsole),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveBreakpoints.isMasterDetail(context)
        ? _buildSplit(context)
        : _buildColumn(context);
  }

  Widget _buildSplit(BuildContext context) {
    final selection = ref.watch(mapListSelectionProvider(kTracksSectionKey));
    return MapListScaffold(
      sectionKey: kTracksSectionKey,
      title: context.l10n.nav_tracks,
      titleWidget: _title(),
      actions: [_importAction()],
      listPane: TracksListPane(
        selectedKey: selection.selectedId,
        onTap: _select,
        onMatch: _matching ? null : _matchNow,
        onDelete: offersLogbookChanges ? _delete : null,
      ),
      mapPane: TracksMapPane(controller: _mapController),
      infoCard: TracksInfoCard(onOpen: _open),
    );
  }

  Widget _buildColumn(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: _title(),
        actions: [
          IconButton(
            icon: const Icon(Icons.map_outlined),
            tooltip: l10n.gpsTrack_map_showMap,
            onPressed: () => context.push(kTracksMapLocation),
          ),
          _importAction(),
        ],
      ),
      body: TracksListPane(
        selectedKey: null,
        onTap: _open,
        onMatch: _matching ? null : _matchNow,
        onDelete: offersLogbookChanges ? _delete : null,
      ),
    );
  }
}

/// Where the Tracks import action brings a track in from.
enum _ImportSource { file, navConsole }

/// Transfer's Navigation consoles section, which lists every console the app
/// downloads from.
const _navConsolesLocation = '/transfer?selected=navConsoles';
