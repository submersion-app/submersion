import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/maps/presentation/widgets/submersion_map_layers.dart';
import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/maps/presentation/providers/map_tile_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/features/maps/presentation/widgets/map_credits_button.dart';
import 'package:submersion/features/maps/presentation/widgets/trackpad_zoom_map.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/app_bar_text_action.dart';
import 'package:submersion/features/maps/presentation/widgets/map_interaction_options.dart';

/// Result from the location picker
class PickedLocation {
  final double latitude;
  final double longitude;

  /// What the coordinates reverse-geocoded to.
  final PlaceLookup place;

  const PickedLocation({
    required this.latitude,
    required this.longitude,
    required this.place,
  });
}

/// A full-screen map for picking a location
class LocationPickerMap extends ConsumerStatefulWidget {
  /// Initial location to center the map on (optional)
  final LatLng? initialLocation;

  const LocationPickerMap({super.key, this.initialLocation});

  @override
  ConsumerState<LocationPickerMap> createState() => _LocationPickerMapState();
}

class _LocationPickerMapState extends ConsumerState<LocationPickerMap> {
  /// Space kept clear at the right for the floating button: its margin, the
  /// button and a gap.
  static const double _besideFab = Spacing.s16 + 56 + Spacing.s16;

  final MapController _mapController = MapController();
  LatLng? _selectedLocation;
  bool _isGeocoding = false;
  String? _locationPreview;

  @override
  void initState() {
    super.initState();
    _selectedLocation = widget.initialLocation;
    if (_selectedLocation != null) {
      _updateLocationPreview();
    }
  }

  Future<void> _updateLocationPreview() async {
    if (_selectedLocation == null) return;

    setState(() => _isGeocoding = true);

    try {
      final result = await LocationService.instance.reverseGeocode(
        _selectedLocation!.latitude,
        _selectedLocation!.longitude,
        languageCode: ref.read(placeNameLanguageProvider),
      );

      if (mounted) {
        final parts = <String>[];
        if (result.locality != null) parts.add(result.locality!);
        if (result.region != null) parts.add(result.region!);
        if (result.country != null) parts.add(result.country!);

        setState(() {
          _locationPreview = parts.isNotEmpty ? parts.join(', ') : null;
          _isGeocoding = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isGeocoding = false);
      }
    }
  }

  void _onMapTap(TapPosition tapPosition, LatLng point) {
    setState(() {
      _selectedLocation = point;
      _locationPreview = null;
    });
    _updateLocationPreview();
  }

  Future<void> _confirmSelection() async {
    if (_selectedLocation == null) return;

    // Get geocoding data before returning
    final result = await LocationService.instance.reverseGeocode(
      _selectedLocation!.latitude,
      _selectedLocation!.longitude,
      languageCode: ref.read(placeNameLanguageProvider),
    );

    if (mounted) {
      Navigator.of(context).pop(
        PickedLocation(
          latitude: _selectedLocation!.latitude,
          longitude: _selectedLocation!.longitude,
          place: result,
        ),
      );
    }
  }

  Future<void> _useCurrentLocation() async {
    final location = await LocationService.instance.getCurrentLocation(
      includeGeocoding: false,
    );

    if (location != null && mounted) {
      final newLocation = LatLng(location.latitude, location.longitude);
      setState(() {
        _selectedLocation = newLocation;
        _locationPreview = null;
      });
      _mapController.move(newLocation, 14.0);
      _updateLocationPreview();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final units = ref.watch(unitFormatterProvider);
    final maxZoom = ref.watch(mapTileMaxZoomProvider);

    // Default to a world view if no initial location
    final initialCenter = widget.initialLocation ?? const LatLng(20.0, 0.0);
    final initialZoom = widget.initialLocation != null ? 12.0 : 2.0;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.diveSites_locationPicker_appBar_title),
        actions: [
          if (_selectedLocation != null)
            Tooltip(
              message: context.l10n.diveSites_locationPicker_confirmTooltip,
              child: AppBarTextAction(
                label: context.l10n.diveSites_locationPicker_confirmButton,
                onPressed: _confirmSelection,
                icon: const Icon(Icons.check),
              ),
            ),
        ],
      ),
      body: Semantics(
        label: context.l10n.diveSites_locationPicker_semantics_map,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // By the map's own height: the app's bottom bar takes its share of
            // the window first.
            final low = constraints.maxHeight < kLowMapHeight;
            // The corner controls are a column of two, or a row on a low map.
            final cornerWidth = MapCornerControls.extent(low ? 2 : 1);
            final cornerHeight = MapCornerControls.extent(low ? 1 : 2);
            return Stack(
              children: [
                TrackpadZoomMap(
                  controller: _mapController,
                  child: FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: initialCenter,
                      initialZoom: initialZoom,
                      minZoom: 2.0,
                      maxZoom: maxZoom,
                      onTap: _onMapTap,
                      interactionOptions: northUpMapInteraction(),
                    ),
                    children: [
                      const SubmersionMapLayers(overlays: MapOverlayScope.all),
                      if (_selectedLocation != null)
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: _selectedLocation!,
                              width: 50,
                              height: 50,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: colorScheme.primary,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: colorScheme.onPrimary,
                                    width: 3,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.3,
                                      ),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: Icon(
                                    Icons.location_on,
                                    size: 28,
                                    color: colorScheme.onPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),

                // Map style switcher and the map's credits, which the controls
                // below would cover in the map's own corner. No compass: this map
                // does not rotate.
                Positioned(
                  top: Spacing.s16,
                  right: Spacing.s16,
                  child: MapCornerControls(
                    direction: low ? Axis.horizontal : Axis.vertical,
                    moreButton: const MapCreditsButton(),
                  ),
                ),

                // Instructions overlay, short of the right edge so it leaves
                // room for the corner controls.
                Positioned(
                  top: Spacing.s16,
                  left: Spacing.s16,
                  right: Spacing.s16 + cornerWidth + Spacing.s12,
                  child: Semantics(
                    liveRegion: true,
                    label: _selectedLocation == null
                        ? context
                              .l10n
                              .diveSites_locationPicker_instruction_tapToSelect
                        : _isGeocoding
                        ? context
                              .l10n
                              .diveSites_locationPicker_semantics_lookingUp
                        : _locationPreview ??
                              context
                                  .l10n
                                  .diveSites_locationPicker_instruction_locationSelected,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            ExcludeSemantics(
                              child: Icon(
                                Icons.touch_app,
                                color: colorScheme.primary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _selectedLocation == null
                                    ? context
                                          .l10n
                                          .diveSites_locationPicker_instruction_tapToSelect
                                    : _isGeocoding
                                    ? context
                                          .l10n
                                          .diveSites_locationPicker_instruction_lookingUp
                                    : _locationPreview ??
                                          context
                                              .l10n
                                              .diveSites_locationPicker_instruction_locationSelected,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ),
                            if (_isGeocoding)
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Coordinates display: above the floating button, or beside it on
                // a low map. It ends under the corner controls and scrolls when
                // large text needs more, so it never covers them.
                if (_selectedLocation != null)
                  Positioned(
                    top: Spacing.s16 + cornerHeight + Spacing.s8,
                    bottom: low ? Spacing.s24 : 100,
                    left: Spacing.s16,
                    right: low ? _besideFab : Spacing.s16,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: SingleChildScrollView(
                        child: Semantics(
                          // Per-axis rather than the combined grid reference: this is
                          // read aloud, and "16Q DH 96898 51535" is far harder to
                          // follow by ear than degrees. Grid formats degrade to
                          // decimal degrees here by design.
                          label: context.l10n
                              .diveSites_locationPicker_semantics_coordinates(
                                units.formatLatitude(
                                  _selectedLocation!.latitude,
                                ),
                                units.formatLongitude(
                                  _selectedLocation!.longitude,
                                ),
                              ),
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              context
                                                  .l10n
                                                  .diveSites_locationPicker_label_latitude,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color: colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                            Text(
                                              units.formatLatitude(
                                                _selectedLocation!.latitude,
                                              ),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium
                                                  ?.copyWith(
                                                    fontFamily: 'monospace',
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              context
                                                  .l10n
                                                  .diveSites_locationPicker_label_longitude,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color: colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                            Text(
                                              units.formatLongitude(
                                                _selectedLocation!.longitude,
                                              ),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium
                                                  ?.copyWith(
                                                    fontFamily: 'monospace',
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                // FAB for current location
                Positioned(
                  bottom: 24,
                  right: 16,
                  child: FloatingActionButton(
                    onPressed: _useCurrentLocation,
                    tooltip: context.l10n.diveSites_locationPicker_fab_tooltip,
                    child: const Icon(Icons.my_location),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
