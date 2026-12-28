import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/maps/presentation/widgets/submersion_map_layers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/features/site_scape/presentation/site_feature_marker_layer.dart';
import 'package:submersion/features/site_scape/presentation/site_scape_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/built_in_overlay_view.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/built_in_layers_button.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/built_in_map_selection.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_list_content.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_edit_routes.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/sites_map_attribution.dart';
import 'package:submersion/features/maps/presentation/providers/heat_map_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/heat_map_controls.dart';
import 'package:submersion/features/maps/presentation/widgets/heat_map_layer.dart';
import 'package:submersion/features/maps/presentation/widgets/map_camera_animator.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/features/maps/presentation/widgets/map_interaction_options.dart';
import 'package:submersion/features/maps/presentation/widgets/trackpad_zoom_map.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_button.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_outline_layer.dart';
import 'package:submersion/features/maps/presentation/widgets/world_copies.dart';
import 'package:submersion/features/maps/presentation/widgets/my_location_layer.dart';
import 'package:submersion/shared/providers/map_list_selection_provider.dart';
import 'package:submersion/shared/widgets/map_list_layout/map_info_card.dart';
import 'package:submersion/shared/widgets/map_list_layout/map_list_scaffold.dart';

class SiteMapPage extends ConsumerStatefulWidget {
  /// Deep-link seed: preselect this site on entry (`/sites/map?site=<id>`).
  final String? initialSiteId;

  /// Deep-link seed: start morphed to 3D (`&scape=3d`).
  final bool initialScape3d;

  const SiteMapPage({
    super.key,
    this.initialSiteId,
    this.initialScape3d = false,
  });

  @override
  ConsumerState<SiteMapPage> createState() => _SiteMapPageState();
}

class _SiteMapPageState extends ConsumerState<SiteMapPage>
    with TickerProviderStateMixin, BuiltInMapSelection<SiteMapPage> {
  final MapController _mapController = MapController();
  late final MapCameraAnimator _camera = MapCameraAnimator(
    controller: _mapController,
    vsync: this,
  );

  SiteScapeMode _scapeMode = SiteScapeMode.map2d;
  bool _seedZoomPending = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialScape3d) _scapeMode = SiteScapeMode.terrain3d;
    final seed = widget.initialSiteId;
    if (seed != null) {
      _seedZoomPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(mapListSelectionProvider('sites').notifier).select(seed);
      });
    }
  }

  // Default to a nice ocean view (Pacific)
  static const _defaultCenter = LatLng(20.0, -157.0);
  static const _defaultZoom = 3.0;

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sitesAsync = ref.watch(sitesWithCountsProvider);
    final selectionState = ref.watch(mapListSelectionProvider('sites'));

    // A built-in card never outlives its pin (see BuiltInMapSelection).
    listenForBuiltInSelectionReset();

    // Find selected site from sitesAsync using selectionState.selectedId
    final selectedSite = sitesAsync.whenOrNull(
      data: (sitesWithCounts) {
        if (selectionState.selectedId == null) return null;
        final match = sitesWithCounts.where(
          (s) => s.site.id == selectionState.selectedId,
        );
        return match.isNotEmpty ? match.first.site : null;
      },
    );

    // Center the 2D map on the DEEP-LINKED site once the data lands. The
    // seed resolves exactly once, against the seeded id (never the live
    // selection), so an unknown or coordinate-less seed cannot leave the
    // flag armed to zoom on a later unrelated user selection.
    if (_seedZoomPending && sitesAsync.hasValue) {
      _seedZoomPending = false;
      final seeded = sitesAsync.value!
          .where((s) => s.site.id == widget.initialSiteId)
          .firstOrNull
          ?.site;
      if (seeded?.hasCoordinates == true) {
        final loc = seeded!.location!;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _camera.animateTo(LatLng(loc.latitude, loc.longitude)),
        );
      }
    }

    return MapListScaffold(
      sectionKey: 'sites',
      title: context.l10n.diveSites_map_appBar_title,
      // Opened as a nav shortcut (#2936) the map is the only page and is a
      // top-level destination, so it has no arrow back into /sites.
      onBackPressed: Navigator.of(context).canPop()
          ? () => context.go('/sites')
          : null,
      listPane: SiteListContent(
        showAppBar: false,
        isMapMode: true,
        selectedId: selectionState.selectedId,
        onItemTapForMap: (site) {
          if (site.hasCoordinates) {
            _camera.animateTo(
              LatLng(site.location!.latitude, site.location!.longitude),
            );
          }
        },
        onItemSelected: (id) {
          if (id != null) {
            ref.read(mapListSelectionProvider('sites').notifier).select(id);
          } else {
            ref.read(mapListSelectionProvider('sites').notifier).deselect();
          }
        },
      ),
      mapPane: sitesAsync.when(
        data: (sitesWithCounts) => SiteScapeView(
          mode: _scapeMode,
          onModeChanged: (m) => setState(() => _scapeMode = m),
          selectedSiteId: selectedSite?.id,
          selectedSiteLocation: selectedSite?.location,
          mapController: _mapController,
          mapBuilder: (context) => _buildMap(context, sitesWithCounts),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 16),
              Text(
                context.l10n.diveSites_map_error_loadingSites(error.toString()),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => ref.invalidate(sitesWithCountsProvider),
                child: Text(context.l10n.diveSites_map_error_retry),
              ),
            ],
          ),
        ),
      ),
      // The info card overlays the pane area; in 3D it would collide with
      // the terrain pane's own chrome, and the toggle is the way back.
      infoCard: _scapeMode == SiteScapeMode.terrain3d
          ? null
          : selectedBuiltInId != null
          ? buildBuiltInInfoCard(context)
          : (selectedSite != null
                ? _buildMapInfoCard(context, selectedSite)
                : null),
      // For the same reason: it would hide the grip that folds the terrain's
      // switches and the credit of its data.
      floatingActionButton:
          !offersLogbookChanges || _scapeMode == SiteScapeMode.terrain3d
          ? null
          : FloatingActionButton.extended(
              onPressed: () => openNewSite(context),
              icon: const Icon(Icons.add_location),
              label: Text(context.l10n.diveSites_fab_label),
            ),
      actions: [
        const BuiltInLayersButton(),
        const HeatMapToggleButton(),
        if (!_lakesOnMap(context)) const LakeMapButton(),
        IconButton(
          icon: const Icon(Icons.list),
          tooltip: context.l10n.diveSites_map_tooltip_listView,
          onPressed: () => context.go('/sites'),
        ),
        IconButton(
          icon: const Icon(kFitAllIcon),
          tooltip: context.l10n.diveSites_map_tooltip_fitAllSites,
          onPressed: () => _camera.fitAll(
            _sitePoints(sitesAsync.value?.map((s) => s.site) ?? const []),
          ),
        ),
      ],
    );
  }

  /// Whether the 3D lake map opens from a button on the map and not from the
  /// app bar: a phone held upright has no room for it there beside the
  /// title. A phone on its side has, and none for one more button below
  /// the others.
  static bool _lakesOnMap(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 600;

  Widget _buildMapInfoCard(BuildContext context, DiveSite site) {
    final colorScheme = Theme.of(context).colorScheme;
    final sitesWithCounts = ref.read(sitesWithCountsProvider).value ?? [];
    final diveCount =
        sitesWithCounts
            .where((s) => s.site.id == site.id)
            .firstOrNull
            ?.diveCount ??
        0;

    String subtitle = site.locationString;
    if (diveCount > 0) {
      subtitle += subtitle.isNotEmpty ? ' \u2022 ' : '';
      subtitle += context.l10n.diveSites_map_infoCard_diveCount(diveCount);
    }
    if (site.rating != null) {
      subtitle += subtitle.isNotEmpty ? ' \u2022 ' : '';
      subtitle += '\u2605 ${formatRatingForDisplay(site.rating!)}';
    }

    return MapInfoCard(
      title: site.name,
      subtitle: subtitle.isNotEmpty ? subtitle : null,
      leading: CircleAvatar(
        backgroundColor: colorScheme.primaryContainer,
        child: Icon(Icons.location_on, color: colorScheme.primary),
      ),
      // Same seascape entry point as the master-detail map's info card.
      trailing: site.hasCoordinates
          ? IconButton(
              icon: const Icon(Icons.terrain),
              tooltip: context.l10n.dive3d_seascape_siteTitle,
              onPressed: () =>
                  setState(() => _scapeMode = SiteScapeMode.terrain3d),
            )
          : null,
      onDetailsTap: () => context.push('/sites/${site.id}'),
    );
  }

  Widget _buildMap(
    BuildContext context,
    List<SiteWithDiveCount> sitesWithCounts,
  ) {
    final selectionState = ref.watch(mapListSelectionProvider('sites'));
    final selectedSite = sitesWithCounts
        .where((s) => s.site.id == selectionState.selectedId)
        .firstOrNull
        ?.site;

    // Filter sites with valid coordinates (lat: -90 to 90, lng: -180 to 180)
    final sitesWithLocation = sitesWithCounts.where((s) {
      if (!s.site.hasCoordinates) return false;
      final lat = s.site.location!.latitude;
      final lng = s.site.location!.longitude;
      return lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;
    }).toList();

    // Open framed on every site the way the fit-all button frames them,
    // across the date line when that is tighter (#2516). With no site to
    // frame the fit is null and the map falls back to the default view.
    final initialFit = MapCameraAnimator.fitAllCameraFit(
      _sitePoints(sitesWithLocation.map((s) => s.site)),
    );

    final settings = ref.watch(heatMapSettingsProvider);

    return Stack(
      children: [
        TrackpadZoomMap(
          controller: _mapController,
          child: FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _defaultCenter,
              initialZoom: _defaultZoom,
              initialCameraFit: initialFit,
              minZoom: 2.0,
              maxZoom: 18.0,
              interactionOptions: rotatableMapInteraction,
              onTap: (_, _) {
                ref.read(mapListSelectionProvider('sites').notifier).deselect();
                selectBuiltIn(null);
              },
              cameraConstraint: worldMapCameraConstraint,
            ),
            children: [
              const SubmersionMapLayers(overlays: MapOverlayScope.all),
              // The lakes of the 3D lake map, below the site markers.
              if (ref.watch(lakeMapUsableProvider)) const LakeOutlineLayer(),
              // Depth overlay for the selected site: same layer the
              // master-detail map and site detail render, so the app-bar
              // toggle actually shows something on this page too.
              SiteFeatureMarkerLayer(siteId: selectionState.selectedId),
              // Built-in catalogue layers, below the diver's own markers so
              // those always draw on top. Only the sites in view are read.
              ...builtInMapLayers(
                onTap: (site) {
                  ref
                      .read(mapListSelectionProvider('sites').notifier)
                      .deselect();
                  _camera.animateTo(
                    LatLng(site.location!.latitude, site.location!.longitude),
                  );
                },
              ),
              // Markers layer - always shown
              WorldWrappedMarkerClusterLayer(
                options: MarkerClusterLayerOptions(
                  maxClusterRadius: 80,
                  size: const Size(50, 50),
                  markers: sitesWithLocation.map((siteWithCount) {
                    final site = siteWithCount.site;
                    final diveCount = siteWithCount.diveCount;
                    final isSelected = selectionState.selectedId == site.id;
                    return Marker(
                      point: LatLng(
                        site.location!.latitude,
                        site.location!.longitude,
                      ),
                      width: isSelected ? 50 : 40,
                      height: isSelected ? 50 : 40,
                      child: Semantics(
                        button: true,
                        label: context.l10n
                            .diveSites_map_semantics_diveSiteMarker(site.name),
                        child: GestureDetector(
                          onTap: () => _onMarkerTapped(site),
                          child: _buildMarker(
                            context,
                            site,
                            diveCount,
                            isSelected,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                  builder: (context, markers) {
                    return _buildClusterMarker(context, markers.length);
                  },
                  zoomToBoundsOnClick: false,
                  onClusterTap: (node) {
                    // Animate to cluster bounds with generous padding
                    _camera.animateToBounds(node.bounds);
                  },
                ),
              ),
              // Heat map layer - rendered on top of markers when visible
              if (settings.isVisible)
                Consumer(
                  builder: (context, ref, child) {
                    final heatMapAsync = ref.watch(siteCoverageHeatMapProvider);

                    return heatMapAsync.when(
                      data: (points) => HeatMapLayer(
                        points: points,
                        radius: settings.radius,
                        opacity: settings.opacity,
                      ),
                      loading: () => const SizedBox.shrink(),
                      error: (_, _) => const SizedBox.shrink(),
                    );
                  },
                ),
              // The device, once Show my location has found it (#4808).
              const MyLocationLayer(),
              const SitesMapAttribution(),
            ],
          ),
        ),

        // Pane mode controls. Docked top-right so the 2D/3D pair sits where
        // the terrain pane's own actions sit in 3D, rather than jumping
        // corners with the mode.
        Positioned(
          top: 8,
          right: 8,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: SiteScapeModeToggle(
                mode: _scapeMode,
                onModeChanged: (m) => setState(() => _scapeMode = m),
                selectedSiteId: selectedSite?.id,
                selectedSiteLocation: selectedSite?.location,
              ),
            ),
          ),
        ),

        // Map style switcher, Show my location (here rather than in the app
        // bar, which a phone has no room left in, #4808), on a phone the 3D
        // lake map for the same reason, and reset-to-north compass (hidden until the map is rotated), tucked under the
        // controls card as on the master-detail map.
        Positioned(
          top: 64,
          right: 8,
          child: MapCornerControls(
            controller: _mapController,
            onLocated: _camera.animateTo,
            moreButton: _lakesOnMap(context) && ref.watch(lakeMapUsableProvider)
                ? const LakeMapButton(iconSize: 22)
                : null,
          ),
        ),
        const BuiltInOverlayCaptionSlot(),

        // Empty state overlay, unless built-in pins are on the map.
        if (sitesWithLocation.isEmpty) const SitesMapEmptyCard(),
      ],
    );
  }

  Widget _buildMarker(
    BuildContext context,
    DiveSite site,
    int diveCount,
    bool isSelected,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final markerColor = _getMarkerColor(context, diveCount, site.rating);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: isSelected ? colorScheme.primary : markerColor,
        shape: BoxShape.circle,
        border: Border.all(
          color: isSelected ? colorScheme.onPrimary : Colors.white,
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: isSelected ? 8 : 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Center(
        child: Icon(
          Icons.scuba_diving,
          size: isSelected ? 24 : 20,
          color: isSelected ? colorScheme.onPrimary : Colors.white,
        ),
      ),
    );
  }

  Widget _buildClusterMarker(BuildContext context, int count) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.secondary,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Center(
        child: Text(
          count.toString(),
          style: TextStyle(
            color: colorScheme.onSecondary,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
      ),
    );
  }

  Color _getMarkerColor(BuildContext context, int diveCount, double? rating) {
    // Priority: Use rating if available, otherwise use dive count
    if (rating != null) {
      // Color based on rating (1-5 stars)
      if (rating >= 4.5) return Colors.green.shade700;
      if (rating >= 4.0) return Colors.green.shade500;
      if (rating >= 3.0) return Colors.blue.shade500;
      if (rating >= 2.0) return Colors.orange.shade500;
      return Colors.red.shade500;
    }

    // Color based on dive count
    if (diveCount == 0) return Colors.grey.shade500;
    if (diveCount >= 10) return Colors.purple.shade700;
    if (diveCount >= 5) return Colors.blue.shade700;
    if (diveCount >= 3) return Colors.blue.shade500;
    return Colors.blue.shade300;
  }

  void _onMarkerTapped(DiveSite site) {
    selectBuiltIn(null);
    final currentId = ref.read(mapListSelectionProvider('sites')).selectedId;
    if (currentId == site.id) {
      ref.read(mapListSelectionProvider('sites').notifier).deselect();
    } else {
      ref.read(mapListSelectionProvider('sites').notifier).select(site.id);
      // Smooth animate to the tapped marker location
      _camera.animateTo(
        LatLng(site.location!.latitude, site.location!.longitude),
      );
    }
  }

  /// Where [sites] sit on the map, skipping any without coordinates.
  static List<LatLng> _sitePoints(Iterable<DiveSite> sites) => [
    for (final site in sites)
      if (site.hasCoordinates)
        LatLng(site.location!.latitude, site.location!.longitude),
  ];
}
