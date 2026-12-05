import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/dive_spending_repository.dart';
import 'package:submersion/features/insights/domain/dive_spending.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The Dive spending store (issue #5286).
final diveSpendingRepositoryProvider = Provider<DiveSpendingRepository>(
  (ref) => DiveSpendingRepository(),
);

/// The currency the Dive spending section shows; null shows the largest.
final spendingCurrencyProvider = StateProvider<String?>((ref) => null);

/// The active diver's Dive spending report. Like the gear cost report it
/// ignores the Insights filter: money is not a dive statistic.
final diveSpendingProvider = FutureProvider<DiveSpending>((ref) async {
  final repository = ref.watch(diveSpendingRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchChanges());
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  final fallback = ref.watch(defaultCurrencyProvider);
  if (diverId == null) return const DiveSpending(byCurrency: []);
  final data = await repository.load(diverId);
  return buildDiveSpending(
    sources: data.sources,
    loggedDivesByTrip: data.loggedDivesByTrip,
    parentOfTrip: data.parentOfTrip,
    defaultCurrency: fallback,
  );
});
