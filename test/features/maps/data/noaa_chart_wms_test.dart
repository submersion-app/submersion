import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/maps/data/noaa_chart_wms.dart';

void main() {
  test('asks for metres for a metric diver and feet otherwise', () {
    final metres = noaaChartWmsOptions(unit: DepthUnit.meters);
    final feet = noaaChartWmsOptions(unit: DepthUnit.feet);
    expect(metres.otherParameters['display_params'], contains('"value":1'));
    expect(feet.otherParameters['display_params'], contains('"value":2'));
    expect(
      noaaChartCacheKey(DepthUnit.meters),
      isNot(noaaChartCacheKey(DepthUnit.feet)),
    );
  });

  test('a tile URL hits the export endpoint with a Web Mercator bbox', () {
    final options = noaaChartWmsOptions(unit: DepthUnit.meters);
    final url = Uri.parse(
      options.getUrl(const TileCoordinates(1133, 1753, 12), 256, false),
    );
    expect(
      '${url.origin}${url.path}',
      'https://gis.charttools.noaa.gov/arcgis/rest/services/MCS/'
          'NOAAChartDisplay/MapServer/exts/MaritimeChartService/MapServer/export',
    );
    final q = url.queryParameters;
    expect(q['f'], 'image');
    expect(q['format'], 'png');
    expect(q['transparent'], 'true');
    expect(q['bboxSR'], '3857');
    expect(q['imageSR'], '3857');
    expect(q['size'], '256,256');
    final bbox = q['bbox']!.split(',').map(double.parse).toList();
    expect(bbox, hasLength(4));
    // Key Largo sits near x -8.95e6, y 2.88e6 in EPSG:3857.
    expect(bbox[0], closeTo(-8.95e6, 3e4));
    expect(bbox[1], closeTo(2.87e6, 3e4));
    expect(bbox[2], greaterThan(bbox[0]));
    expect(bbox[3], greaterThan(bbox[1]));
  });

  test('credits NOAA and says the chart is not for navigation', () {
    expect(
      kNoaaChartCredit,
      'NOAA Office of Coast Survey. Not for navigation.',
    );
  });
}
