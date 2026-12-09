import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/data/immich/immich_settings.dart';
import 'package:submersion/features/media/data/immich/immich_window.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/media/data/immich/immich_media.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

final immichSettingsStoreProvider = Provider<ImmichSettingsStore>(
  (ref) => ImmichSettingsStore(),
);

final immichSettingsProvider =
    AsyncNotifierProvider<ImmichSettingsNotifier, ImmichSettings?>(
      ImmichSettingsNotifier.new,
    );

class ImmichSettingsNotifier extends AsyncNotifier<ImmichSettings?> {
  @override
  Future<ImmichSettings?> build() =>
      ref.watch(immichSettingsStoreProvider).load();

  Future<void> save(ImmichSettings settings) async {
    await ref.read(immichSettingsStoreProvider).save(settings);
    state = AsyncData(settings);
  }

  Future<void> clear() async {
    await ref.read(immichSettingsStoreProvider).clear();
    state = const AsyncData(null);
  }
}

/// Null while no server is set up on this device.
final immichApiProvider = Provider<ImmichApi?>((ref) {
  final settings = ref.watch(immichSettingsProvider).value;
  if (settings == null) return null;
  return ImmichApi(client: ref.watch(httpClientProvider), settings: settings);
});

/// The Immich photos taken during a dive; null when Immich is not set up.
final immichDivePhotosProvider = FutureProvider.autoDispose
    .family<List<ImmichAsset>?, String>((ref, diveId) async {
      final api = ref.watch(immichApiProvider);
      if (api == null) return null;
      final dive = await ref.watch(diveProvider(diveId).future);
      if (dive == null) return null;
      return api.assetsIn(
        immichDiveWindow(
          dive,
          minutesBefore: api.settings.minutesBefore,
          minutesAfter: api.settings.minutesAfter,
        ),
      );
    });

/// The Immich photos taken during a trip; null when Immich is not set up.
final immichTripPhotosProvider = FutureProvider.autoDispose
    .family<List<ImmichAsset>?, String>((ref, tripId) async {
      final api = ref.watch(immichApiProvider);
      if (api == null) return null;
      final trip = await ref.watch(tripByIdProvider(tripId).future);
      if (trip == null) return null;
      return api.assetsIn(immichTripWindow(trip));
    });

/// The dive's Immich photos as media items, by capture time; empty when
/// Immich is not set up, while they load, or when the server fails.
final immichDiveMediaProvider = Provider.autoDispose
    .family<AsyncValue<List<MediaItem>>, String>((ref, diveId) {
      final api = ref.watch(immichApiProvider);
      return ref
          .watch(immichDivePhotosProvider(diveId))
          .whenData(
            (assets) => api == null || assets == null
                ? const <MediaItem>[]
                : [
                    for (final asset in assets)
                      immichMediaItem(asset, api, diveId: diveId),
                  ],
          );
    });
