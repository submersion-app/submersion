import 'dart:convert';

import 'package:equatable/equatable.dart';

import 'package:submersion/features/insights/domain/map/map_time_range.dart';

/// A saved view of the Insights map (issue #6431): a named setup the diver
/// can come back to.

/// The longest name a view can have.
const int kMapViewNameMax = 60;

/// Where the map was looking.
class MapViewCamera extends Equatable {
  const MapViewCamera({
    required this.latitude,
    required this.longitude,
    required this.zoom,
    required this.rotation,
  });

  final double latitude;
  final double longitude;
  final double zoom;

  /// In degrees.
  final double rotation;

  @override
  List<Object?> get props => [latitude, longitude, zoom, rotation];
}

/// How the map is set up: the layers that are on, every layer's options as
/// it writes them, and the stretch of time asked for. Where the map looks
/// is no part of it, so moving the map does not leave a view.
class MapViewSetup extends Equatable {
  const MapViewSetup({required this.layers, required this.options, this.time});

  final Set<String> layers;

  /// Layer id to option key to value, as JSON holds it.
  final Map<String, Map<String, Object?>> options;

  /// The dates the diver asked for, not what the time slider made of them.
  final MapTimeRange? time;

  @override
  List<Object?> get props => [layers, options, time];
}

/// A view the diver saved.
class InsightsMapView extends Equatable {
  const InsightsMapView({
    required this.id,
    required this.name,
    required this.setup,
    this.camera,
  });

  final String id;
  final String name;
  final MapViewSetup setup;

  /// Where applying the view takes the map; null leaves the map where it is.
  final MapViewCamera? camera;

  @override
  List<Object?> get props => [id, name, setup, camera];
}

const int _version = 1;

/// [setup] and [camera] as a view's stored config.
String encodeMapViewConfig(MapViewSetup setup, MapViewCamera? camera) {
  final time = setup.time;
  return jsonEncode({
    'v': _version,
    'layers': setup.layers.toList()..sort(),
    'options': setup.options,
    if (time != null) 'time': {'from': _day(time.start), 'to': _day(time.end)},
    if (camera != null)
      'camera': {
        'lat': camera.latitude,
        'lon': camera.longitude,
        'zoom': camera.zoom,
        'rotation': camera.rotation,
      },
  });
}

/// What a stored config holds, or null when it is not one. A part of the
/// wrong shape is left out and the rest is read: a view written by another
/// build is worth what this one can make of it. Layers and options this
/// build does not know are kept here, and dropped where the map applies
/// them.
({MapViewSetup setup, MapViewCamera? camera})? decodeMapViewConfig(
  String config,
) {
  final Object? json;
  try {
    json = jsonDecode(config);
  } on FormatException {
    return null;
  }
  if (json is! Map<String, Object?>) return null;
  final layers = json['layers'];
  final options = json['options'];
  return (
    setup: MapViewSetup(
      layers: {
        if (layers is List)
          for (final l in layers)
            if (l is String) l,
      },
      options: {
        if (options is Map<String, Object?>)
          for (final MapEntry(:key, :value) in options.entries)
            if (value is Map<String, Object?>) key: value,
      },
      time: _time(json['time']),
    ),
    camera: _camera(json['camera']),
  );
}

String _day(DateTime day) => [
  '${day.year}'.padLeft(4, '0'),
  '${day.month}'.padLeft(2, '0'),
  '${day.day}'.padLeft(2, '0'),
].join('-');

MapTimeRange? _time(Object? json) {
  if (json is! Map<String, Object?>) return null;
  DateTime? day(Object? value) =>
      value is String ? DateTime.tryParse('${value}T00:00:00Z') : null;
  final from = day(json['from']);
  final to = day(json['to']);
  return from == null || to == null || to.isBefore(from)
      ? null
      : MapTimeRange(from, to);
}

MapViewCamera? _camera(Object? json) {
  if (json is! Map<String, Object?>) return null;
  double? number(String key) {
    final value = json[key];
    return value is num && value.isFinite ? value.toDouble() : null;
  }

  final lat = number('lat');
  final lon = number('lon');
  final zoom = number('zoom');
  if (lat == null || lon == null || zoom == null) return null;
  if (lat.abs() > 90 || lon.abs() > 180) return null;
  return MapViewCamera(
    latitude: lat,
    longitude: lon,
    zoom: zoom,
    rotation: number('rotation') ?? 0,
  );
}

/// What is wrong with a name for a view.
enum MapViewNameProblem { needed, tooLong, inUse }

/// What is wrong with [name], or null when it will do. [taken] are the
/// names of the diver's other views; two that differ only in case would
/// read as one in the menu.
MapViewNameProblem? mapViewNameProblem(String name, Iterable<String> taken) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return MapViewNameProblem.needed;
  if (trimmed.runes.length > kMapViewNameMax) return MapViewNameProblem.tooLong;
  return sameMapViewName(trimmed, taken) == null
      ? null
      : MapViewNameProblem.inUse;
}

/// The one of [names] that is [name] but for case and outer spaces.
String? sameMapViewName(String name, Iterable<String> names) {
  final wanted = name.trim().toLowerCase();
  return names.where((n) => n.trim().toLowerCase() == wanted).firstOrNull;
}
