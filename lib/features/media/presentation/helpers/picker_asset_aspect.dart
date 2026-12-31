import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/presentation/helpers/media_layout_aspect.dart';

/// The shape [asset] is shown at, width over height, before clamping: its
/// stored size turned by its [AssetInfo.orientation], or
/// [kMediaFallbackAspect] when the size is unknown (issue #5178).
double pickerAssetRawAspect(AssetInfo asset) {
  final width = asset.width;
  final height = asset.height;
  if (width <= 0 || height <= 0) return kMediaFallbackAspect;
  final quarterTurn = asset.orientation % 180 == 90;
  return quarterTurn ? height / width : width / height;
}

/// The shape the Select Photos grid lays [asset] out at: a [learned] shape
/// read from its decoded thumbnail when there is one, else
/// [pickerAssetRawAspect], held within the tile limits the library uses.
double pickerAssetLayoutRatio(AssetInfo asset, {double? learned}) =>
    clampMediaAspect(learned ?? pickerAssetRawAspect(asset));
