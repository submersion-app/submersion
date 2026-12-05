import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_service_status_repository.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';

final equipmentServiceStatusRepositoryProvider =
    Provider<EquipmentServiceStatusRepository>(
      (ref) => EquipmentServiceStatusRepository(),
    );

/// Mirrors [activeEquipmentClocksProvider] into the local cache the
/// `serviceDue` query field reads (#2365 PR 3). The engine lists statuses
/// worst first, so the first is the item's verdict, the same one
/// [equipmentWorstClockProvider] and the row badges show. Re-runs whenever
/// the clocks do (a ledger write, a share, a diver switch). It runs only on
/// demand: every provider whose query reads the cache awaits it through
/// `awaitQueryCachesIfRead`, and `queryCachesKeeperProvider` keeps it
/// alive while any live filter names `serviceDue`, so a diver who never
/// filters on service pays for no evaluation.
// no-tick: a WRITE of derived data, not a cached query. It re-runs whenever
// activeEquipmentClocksProvider does, and that provider subscribes to the
// equipment, share, attribute and service-ledger ticks the verdicts come
// from; its only repository call writes the cache and renders nothing.
// autoDispose: once no reader or keeper watches it, it is released and
// stops following the clocks.
final equipmentServiceStatusCacheProvider = FutureProvider.autoDispose<void>((
  ref,
) async {
  final evaluated = await ref.watch(activeEquipmentClocksProvider.future);
  await ref.read(equipmentServiceStatusRepositoryProvider).replaceAll({
    for (final e in evaluated)
      e.item.id: e.statuses.isEmpty
          ? (
              severity: ServiceClockSeverity.ok.name,
              dueDate: null,
              soonestDueDate: null,
            )
          : (
              severity: e.statuses.first.severity.name,
              dueDate: e.statuses.first.dueDate?.millisecondsSinceEpoch,
              soonestDueDate: soonestDueDateMs(e.statuses),
            ),
  }, computedAt: DateTime.now().millisecondsSinceEpoch);
});

/// The earliest date trigger across [statuses], epoch ms, or null when no
/// clock has one (issue #1713). The engine sorts by severity first, so the
/// worst clock can be a dive or hour clock with no date while a dated one
/// falls due sooner; "due within N days" must see that one.
int? soonestDueDateMs(List<ServiceClockStatus> statuses) {
  int? soonest;
  for (final s in statuses) {
    final ms = s.dueDate?.millisecondsSinceEpoch;
    if (ms != null && (soonest == null || ms < soonest)) soonest = ms;
  }
  return soonest;
}
