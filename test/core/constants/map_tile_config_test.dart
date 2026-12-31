import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/map_tile_config.dart';

void main() {
  group('Nautical', () {
    test('uses Esri Ocean Base with its labels drawn above it', () {
      expect(
        MapTileConfig.urlTemplate(MapStyle.nautical),
        'https://services.arcgisonline.com/ArcGIS/rest/services/Ocean/'
        'World_Ocean_Base/MapServer/tile/{z}/{y}/{x}',
      );
      expect(
        MapTileConfig.labelsUrlTemplate(MapStyle.nautical),
        'https://services.arcgisonline.com/ArcGIS/rest/services/Ocean/'
        'World_Ocean_Reference/MapServer/tile/{z}/{y}/{x}',
      );
    });

    test('caps native zoom at 13 and lets the map zoom to 17', () {
      expect(MapTileConfig.nativeMaxZoom(MapStyle.nautical), 13);
      expect(MapTileConfig.maxZoom(MapStyle.nautical), 17);
    });

    test('tileUrl never asks Ocean for a placeholder zoom', () {
      // z15 (x 100, y 200) is inside z13 tile (x 25, y 50); Esri orders y/x.
      expect(
        MapTileConfig.tileUrl(MapStyle.nautical, 15, 100, 200),
        'https://services.arcgisonline.com/ArcGIS/rest/services/Ocean/'
        'World_Ocean_Base/MapServer/tile/13/50/25',
      );
    });

    test('credits Esri and its sources', () {
      expect(
        MapTileConfig.attribution(MapStyle.nautical),
        'Esri, Garmin, GEBCO, NOAA NGDC, and other contributors',
      );
    });

    test('round trips through its stored name', () {
      expect(MapStyle.fromName('nautical'), MapStyle.nautical);
    });
  });

  group('other styles', () {
    test('have no labels layer and fetch up to their map zoom', () {
      for (final style in [
        MapStyle.openStreetMap,
        MapStyle.openTopoMap,
        MapStyle.esriSatellite,
      ]) {
        expect(MapTileConfig.labelsUrlTemplate(style), isNull);
        expect(
          MapTileConfig.nativeMaxZoom(style),
          MapTileConfig.maxZoom(style),
        );
      }
    });

    test('tileUrl keeps a zoom within reach', () {
      expect(
        MapTileConfig.tileUrl(MapStyle.openStreetMap, 15, 100, 200),
        'https://tile.openstreetmap.org/15/100/200.png',
      );
    });
  });
}
