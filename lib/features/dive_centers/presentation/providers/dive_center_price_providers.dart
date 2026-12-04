import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_price_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';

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
