import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';

import 'package:submersion/core/constants/units.dart';

/// NOAA's dynamic chart export endpoint. The service's tiled and WMTS
/// endpoints answer 400 or 404; the export endpoint renders any box, and it
/// is the only one that honours the depth unit (issue #5356).
const String kNoaaChartExportUrl =
    'https://gis.charttools.noaa.gov/arcgis/rest/services/MCS/'
    'NOAAChartDisplay/MapServer/exts/MaritimeChartService/MapServer/export';

/// NOAA renders any zoom; past this the chart only grows blurrier, so the
/// map stretches zoom 17 and downloads stop there.
const int kNoaaChartMaxNativeZoom = 17;

const String kNoaaChartCredit =
    'NOAA Office of Coast Survey. Not for navigation.';

/// The chart service's `DisplayDepthUnits`: 1 is metres, 2 is feet (the
/// service default).
int noaaDisplayDepthUnits(DepthUnit unit) => unit == DepthUnit.feet ? 2 : 1;

/// WMS-style options that make flutter_map ask the export endpoint for one
/// 256 px tile per request. The export endpoint ignores the WMS parameters
/// flutter_map always adds, and reads its own from [otherParameters].
WMSTileLayerOptions noaaChartWmsOptions({required DepthUnit unit}) =>
    WMSTileLayerOptions(
      baseUrl: '$kNoaaChartExportUrl?',
      format: 'png',
      otherParameters: {
        'f': 'image',
        'size': '256,256',
        'bboxSR': '3857',
        'imageSR': '3857',
        'display_params': jsonEncode({
          'ECDISParameters': {
            'version': '10.9.1',
            'DynamicParameters': {
              'Parameter': [
                {
                  'name': 'DisplayDepthUnits',
                  'value': noaaDisplayDepthUnits(unit),
                },
              ],
            },
          },
        }),
      },
    );

/// The key NOAA tiles are cached and downloaded under. One per depth unit,
/// so a unit change never shows a tile drawn in the other unit.
String noaaChartCacheKey(DepthUnit unit) =>
    '$kNoaaChartExportUrl#DisplayDepthUnits=${noaaDisplayDepthUnits(unit)}';
