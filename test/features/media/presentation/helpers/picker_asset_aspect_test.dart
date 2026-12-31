// Issue #5178: the Select Photos grid lays each asset out at its own shape.

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/presentation/helpers/media_layout_aspect.dart';
import 'package:submersion/features/media/presentation/helpers/picker_asset_aspect.dart';

AssetInfo _asset(int width, int height, {int orientation = 0}) => AssetInfo(
  id: 'a',
  type: AssetType.image,
  createDateTime: DateTime.utc(2024, 1, 1),
  width: width,
  height: height,
  orientation: orientation,
);

void main() {
  group('pickerAssetRawAspect', () {
    test('is the stored width over height', () {
      expect(pickerAssetRawAspect(_asset(4000, 3000)), closeTo(4 / 3, 1e-9));
      expect(pickerAssetRawAspect(_asset(3000, 4000)), closeTo(3 / 4, 1e-9));
    });

    test('turns the stored size for a quarter-turn orientation', () {
      expect(
        pickerAssetRawAspect(_asset(4000, 3000, orientation: 90)),
        closeTo(3 / 4, 1e-9),
      );
      expect(
        pickerAssetRawAspect(_asset(4000, 3000, orientation: 270)),
        closeTo(3 / 4, 1e-9),
      );
      expect(
        pickerAssetRawAspect(_asset(4000, 3000, orientation: 180)),
        closeTo(4 / 3, 1e-9),
      );
    });

    test('falls back to 4:3 when the size is unknown', () {
      expect(pickerAssetRawAspect(_asset(0, 0)), kMediaFallbackAspect);
      expect(pickerAssetRawAspect(_asset(4000, 0)), kMediaFallbackAspect);
    });
  });

  group('pickerAssetLayoutRatio', () {
    test('prefers a learned shape over the stored size', () {
      expect(
        pickerAssetLayoutRatio(_asset(4000, 3000), learned: 0.5),
        closeTo(0.5, 1e-9),
      );
    });

    test('holds a panorama and a sliver within the tile limits', () {
      expect(pickerAssetLayoutRatio(_asset(10000, 1000)), kMediaMaxAspect);
      expect(pickerAssetLayoutRatio(_asset(1000, 10000)), kMediaMinAspect);
    });
  });
}
