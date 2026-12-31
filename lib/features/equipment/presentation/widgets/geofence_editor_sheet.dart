import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/location_picker_map.dart';
import 'package:submersion/features/equipment/domain/services/geofence_radius_scale.dart';
import 'package:submersion/features/equipment/presentation/widgets/geofence_edit_map.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// Result of the geofence editor: a center + radius (+ optional label).
class GeofenceDraft {
  final double latitude;
  final double longitude;
  final String? label;
  final double radiusMeters;

  const GeofenceDraft({
    required this.latitude,
    required this.longitude,
    this.label,
    required this.radiusMeters,
  });
}

/// Opens the geofence editor and returns the draft, or null if cancelled.
Future<GeofenceDraft?> showGeofenceEditor(
  BuildContext context, {
  GeofenceDraft? initial,
}) {
  return showModalBottomSheet<GeofenceDraft>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _GeofenceEditorSheet(initial: initial),
  );
}

class _GeofenceEditorSheet extends ConsumerStatefulWidget {
  final GeofenceDraft? initial;
  const _GeofenceEditorSheet({this.initial});

  @override
  ConsumerState<_GeofenceEditorSheet> createState() =>
      _GeofenceEditorSheetState();
}

class _GeofenceEditorSheetState extends ConsumerState<_GeofenceEditorSheet> {
  /// The map's height: room to see the circle and grab its handle, with the
  /// fields below still in reach on a phone.
  static const double _mapHeight = 220;

  double? _latitude;
  double? _longitude;
  double _radiusMeters = GeofenceRadiusScale.defaultMeters;

  /// Bumped to have the map frame the circle again (see [GeofenceEditMap]).
  int _fitGeneration = 0;
  String? _selectedSiteId;
  final _labelController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _latitude = widget.initial?.latitude;
    _longitude = widget.initial?.longitude;
    _radiusMeters =
        widget.initial?.radiusMeters ?? GeofenceRadiusScale.defaultMeters;
    _labelController.text = widget.initial?.label ?? '';
  }

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  Future<void> _dropPin() async {
    final result = await Navigator.of(context).push<PickedLocation>(
      MaterialPageRoute(
        builder: (_) => LocationPickerMap(
          initialLocation: _latitude != null && _longitude != null
              ? LatLng(_latitude!, _longitude!)
              : null,
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _selectedSiteId = null;
        _latitude = result.latitude;
        _longitude = result.longitude;
        _fitGeneration++;
        if (_labelController.text.isEmpty) {
          _labelController.text =
              result.place.locality ?? result.place.region ?? '';
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final formatter = ref.watch(unitFormatterProvider);
    final sitesAsync = ref.watch(sitesProvider);
    final hasCenter = _latitude != null && _longitude != null;

    // Scrollable body so the controls stay reachable when the keyboard opens
    // on small phones (the sheet's bottom padding grows by the keyboard inset).
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: Spacing.s16,
        right: Spacing.s16,
        top: Spacing.s16,
        bottom: MediaQuery.of(context).viewInsets.bottom + Spacing.s16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.equipment_geofenceEditor_title,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: Spacing.s16),
          sitesAsync.maybeWhen(
            data: (sites) {
              final withCoords = sites.where((s) => s.hasCoordinates).toList();
              if (withCoords.isEmpty) return const SizedBox.shrink();
              return DropdownButtonFormField<String>(
                // Keyed by the choice so a centre set on the map or by a
                // dropped pin clears the site shown here.
                key: ValueKey(_selectedSiteId),
                initialValue: _selectedSiteId,
                decoration: InputDecoration(
                  labelText: context.l10n.equipment_geofenceEditor_fromSite,
                ),
                items: [
                  for (final s in withCoords)
                    DropdownMenuItem(value: s.id, child: Text(s.name)),
                ],
                onChanged: (id) {
                  if (id == null) return;
                  final site = withCoords.firstWhere((s) => s.id == id);
                  setState(() {
                    _selectedSiteId = id;
                    _latitude = site.location!.latitude;
                    _longitude = site.location!.longitude;
                    _fitGeneration++;
                    if (_labelController.text.isEmpty) {
                      _labelController.text = site.name;
                    }
                  });
                },
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),
          const SizedBox(height: Spacing.s8),
          OutlinedButton.icon(
            onPressed: _dropPin,
            icon: const Icon(Icons.map_outlined),
            label: Text(context.l10n.equipment_geofenceEditor_dropPin),
          ),
          const SizedBox(height: Spacing.s8),
          SizedBox(
            height: _mapHeight,
            child: GeofenceEditMap(
              center: hasCenter ? LatLng(_latitude!, _longitude!) : null,
              radiusMeters: _radiusMeters,
              fitGeneration: _fitGeneration,
              onCenterChanged: (point) => setState(() {
                // A first centre is framed like a site pick; the world view
                // shows no circle and no room for its handle.
                if (!hasCenter) _fitGeneration++;
                _selectedSiteId = null;
                _latitude = point.latitude;
                _longitude = point.longitude;
              }),
              onRadiusChanged: (meters) =>
                  setState(() => _radiusMeters = meters),
            ),
          ),
          const SizedBox(height: Spacing.s8),
          Text(
            hasCenter
                ? formatter.formatCoordinates(_latitude, _longitude)
                : context.l10n.equipment_geofenceEditor_noCenter,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: Spacing.s16),
          TextField(
            controller: _labelController,
            decoration: InputDecoration(
              labelText: context.l10n.equipment_geofenceEditor_labelLabel,
            ),
          ),
          const SizedBox(height: Spacing.s16),
          Text(
            context.l10n.equipment_setEdit_geofenceRadius(
              formatter.formatGeoDistance(_radiusMeters),
            ),
          ),
          // Logarithmic: 500 m to 500 km, with the small radii most fences
          // use spread over most of the track (issue #5380).
          Slider(
            value: GeofenceRadiusScale.toPosition(_radiusMeters),
            onChanged: AppHaptics.of(context).slider(
              (v) => setState(
                () => _radiusMeters = GeofenceRadiusScale.fromPosition(v),
              ),
            ),
            onChangeEnd: (_) => setState(() => _fitGeneration++),
          ),
          const SizedBox(height: Spacing.s8),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: hasCenter
                  ? () => Navigator.of(context).pop(
                      GeofenceDraft(
                        latitude: _latitude!,
                        longitude: _longitude!,
                        label: _labelController.text.trim().isEmpty
                            ? null
                            : _labelController.text.trim(),
                        radiusMeters: _radiusMeters,
                      ),
                    )
                  : null,
              child: Text(context.l10n.equipment_geofenceEditor_save),
            ),
          ),
        ],
      ),
    );
  }
}
