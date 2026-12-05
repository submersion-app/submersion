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

/// Each centre's single-dive price, for the centre list's tiles and its
/// price sort (issue #5286), from one query. A centre with no single-dive
/// price has no entry.
final singleDivePricesProvider = FutureProvider<Map<String, DiveCenterPrice>>((
  ref,
) async {
  final repository = ref.watch(diveCenterPriceRepositoryProvider);
  final defaultCurrency = ref.watch(defaultCurrencyProvider);
  ref.invalidateSelfWhen(repository.watchChanges());
  return cheapestSingleDiveByCenter(
    await repository.getOfKind(PriceKind.singleDive),
    defaultCurrency: defaultCurrency,
  );
});
