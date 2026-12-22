import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_price_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/domain/services/dive_center_price_sort.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The price list store (issue #5286).
final diveCenterPriceRepositoryProvider = Provider<DiveCenterPriceRepository>(
  (ref) => DiveCenterPriceRepository(),
);

/// A centre's prices in list order, refreshed on any price change.
final diveCenterPricesProvider =
    FutureProvider.family<List<DiveCenterPrice>, String>((ref, centerId) async {
      final repository = ref.watch(diveCenterPriceRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchChanges());
      return repository.getForCenter(centerId);
    });

/// Each centre's price per dive, for the centre list's tiles and its price
/// sort (issues #5286, #5671): its single-dive price, else its cheapest
/// package rate. A centre with neither has no entry.
final centerListPricesProvider = FutureProvider<Map<String, CenterListPrice>>((
  ref,
) async {
  final repository = ref.watch(diveCenterPriceRepositoryProvider);
  final defaultCurrency = ref.watch(defaultCurrencyProvider);
  ref.invalidateSelfWhen(repository.watchChanges());
  final kinds = await Future.wait([
    repository.getOfKind(PriceKind.singleDive),
    repository.getOfKind(PriceKind.divePackage),
  ]);
  return listPriceByCenter(
    kinds.expand((prices) => prices),
    defaultCurrency: defaultCurrency,
  );
});
