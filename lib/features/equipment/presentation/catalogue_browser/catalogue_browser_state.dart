import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';

/// The type the catalogue browser last showed, so it opens there again
/// while the app runs (issue #5301). In memory only: nothing is stored or
/// synced.
final catalogueBrowserLastTypeProvider = StateProvider<EquipmentType?>(
  (ref) => null,
);

/// The most models Compare puts side by side.
const int kCatalogueCompareMax = 4;
