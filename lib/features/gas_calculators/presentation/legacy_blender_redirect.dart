import 'package:submersion/features/gas_calculators/presentation/gas_calculator_tools.dart';

const String _legacyPath = '$kGasCalculatorsRoutePrefix/$kLegacyBlenderId';

/// Where a location from before the Gas blender hub leads now: the Trimix
/// blender as a page, its invoice archive, or the calculator selected in the
/// Gas Calculators split view. Null for every other location.
String? legacyBlenderRedirect(Uri uri) {
  if (uri.path == _legacyPath || uri.path.startsWith('$_legacyPath/')) {
    return uri
        .replace(
          path:
              '$kGasBlenderRoutePrefix/$kTrimixBlenderId'
              '${uri.path.substring(_legacyPath.length)}',
        )
        .toString();
  }
  if (uri.path == kGasCalculatorsRoutePrefix &&
      uri.queryParameters['calc'] == kLegacyBlenderId) {
    return uri
        .replace(
          path: kGasBlenderRoutePrefix,
          queryParameters: {
            ...uri.queryParametersAll,
            'calc': kTrimixBlenderId,
          },
        )
        .toString();
  }
  return null;
}
