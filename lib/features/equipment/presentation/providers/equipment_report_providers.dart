import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/services/inventory_photo_fetch.dart';
import 'package:submersion/features/equipment/data/services/inventory_photo_loader.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/domain/reports/inventory_report.dart';
import 'package:submersion/features/equipment/domain/reports/report_gear_sets.dart';
import 'package:submersion/features/equipment/domain/reports/service_report.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_location_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_photo_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_sweep_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_gear_ids_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';

/// Reads the photos an inventory export prints (issues #2024, #2148). A
/// provider so tests can stand it in: a real file read never completes in a
/// widget test's fake zone.
final inventoryPhotoLoaderProvider = Provider<InventoryPhotoLoader>((ref) {
  final photos = ref.watch(gearPhotoRepositoryProvider);
  final network = ref.watch(networkUrlResolverProvider);
  // Taken now, not read from [ref] at download time: a rebuild mid-export
  // disposes this ref, and the loader already handed out must keep working.
  // A store that fails to start is no store, and so is one still starting
  // after the app's usual wait: a build that keeps failing is retried and
  // never answers, which would hold the export forever.
  final runtime = ref
      .watch(mediaStoreRuntimeProvider.future)
      .timeout(ref.watch(mediaStoreRuntimeWaitProvider))
      .then<MediaStoreRuntime?>((r) => r, onError: (Object _) => null);
  return InventoryPhotoLoader(
    identificationPhotos: photos.identificationPhotos,
    coverFor: photos.coverFor,
    registry: ref.watch(mediaSourceResolverRegistryProvider),
    // The original, not the store's thumb: 512 px cannot show a serial label.
    remote: (item) async =>
        (await runtime)?.resolver.tryResolveRemote(item, thumbnail: false),
    fetch: (url) => fetchInventoryPhoto(network, url),
    stagingFile: () async => File(
      p.join(
        Directory.systemTemp.path,
        'inventory_photo_${const Uuid().v4()}.jpg',
      ),
    ),
  );
});

/// The inventory for [options]. Read once per export and released.
final inventoryReportProvider = FutureProvider.autoDispose
    .family<InventoryReport, InventoryReportOptions>((ref, options) async {
      final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
      final fallback = ref.watch(defaultCurrencyProvider);
      final loaded = await (
        ref.watch(allEquipmentProvider.future),
        ref.watch(equipmentComponentsIndexProvider.future),
        ref.watch(currentEquipmentLocationsProvider.future),
      ).wait;
      return buildInventoryReport(
        items: withAssemblyParents(loaded.$1, loaded.$2),
        locations: loaded.$3,
        options: options,
        diverId: diverId,
        fallbackCurrency: fallback,
      );
    });

/// The gear a service report covers, what its dues are judged against, and
/// the name printed under the title.
typedef _ServiceScope = ({
  List<EquipmentItem> gear,
  DateTime? tripEnd,
  String? label,
});

Future<_ServiceScope> _scopeOf(
  Ref ref,
  ServiceReportOptions options,
  List<EquipmentItem> all,
  ComponentsIndex index,
) async {
  switch (options.scope) {
    case ServiceReportScope.all:
      return (
        gear: all.where(isServiceable).toList(),
        tripEnd: null,
        label: null,
      );
    case ServiceReportScope.trip:
      final tripId = options.tripId!;
      final trip = await ref.watch(tripByIdProvider(tripId).future);
      final onTrip = await ref.watch(tripGearIdsProvider(tripId).future);
      return (
        gear: gearWithParts(onTrip, all, index),
        tripEnd: trip?.endDate,
        label: trip?.name,
      );
    case ServiceReportScope.item:
      final itemId = options.itemId!;
      return (
        gear: gearWithParts({itemId}, all, index),
        tripEnd: null,
        label: all.where((item) => item.id == itemId).firstOrNull?.name,
      );
  }
}

/// The service report for [options]. Read once per export and released.
final serviceReportProvider = FutureProvider.autoDispose
    .family<ServiceReport, ServiceReportOptions>((ref, options) async {
      final repository = ref.watch(equipmentRepositoryProvider);
      final recordRepository = ref.watch(serviceRecordRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchEquipmentChanges());
      ref.invalidateSelfWhen(recordRepository.watchServiceRecordsChanges());
      final fallback = ref.watch(defaultCurrencyProvider);

      final stored = await ref.watch(allEquipmentProvider.future);
      final index = await ref.watch(equipmentComponentsIndexProvider.future);
      final arranged = withAssemblyParents(stored, index);
      final scope = await _scopeOf(ref, options, arranged, index);
      final ids = [for (final item in scope.gear) item.id];
      final clocks = await evaluateServiceClocksForIds(ref, ids);
      final kinds = await ref.watch(allServiceKindsByIdProvider.future);
      final records = options.includeHistory
          ? await recordRepository.getRecordsForEquipmentIds(ids)
          : const <String, List<ServiceRecord>>{};
      final exposed = {
        for (final id in records.keys)
          ...withInstalledParts(id, arranged, index: index),
      };
      // The stored rows: exposure reads the parent as install history, which
      // is how a cell inherits the dives of the rebreather it sits in.
      final exposures = await repository.getItemExposures([
        for (final item in stored)
          if (exposed.contains(item.id)) item,
      ]);
      final dives = {
        for (final entry in exposures.entries)
          entry.key: entry.value.samples.length,
      };
      return buildServiceReport(
        gear: scope.gear,
        clocks: clocks,
        records: records,
        kindsById: kinds,
        diveCounts: {
          for (final id in records.keys)
            id:
                dives[usageSourceOf(
                  id,
                  arranged,
                  index,
                  (part) => dives[part] ?? 0,
                )] ??
                0,
        },
        options: options,
        fallbackCurrency: fallback,
        tripEnd: scope.tripEnd,
        scopeLabel: scope.label,
      );
    });
