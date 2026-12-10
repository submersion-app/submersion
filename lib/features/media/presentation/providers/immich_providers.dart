import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/held_media_releaser.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/data/immich/immich_links.dart';
import 'package:submersion/features/media/data/immich/immich_media.dart';
import 'package:submersion/features/media/data/immich/immich_settings.dart';
import 'package:submersion/features/media/data/immich/immich_window.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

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

/// The dive's Immich photos as media items; null when Immich is not set up.
/// Searches again only when the dive's time window changes, not on every
/// write to the dive.
final immichDiveMediaProvider = FutureProvider.autoDispose
    .family<List<MediaItem>?, String>((ref, diveId) async {
      final api = ref.watch(immichApiProvider);
      if (api == null) return null;
      final window = await ref.watch(
        diveProvider(diveId).selectAsync(
          (dive) => dive == null
              ? null
              : immichDiveWindow(
                  dive,
                  minutesBefore: api.settings.minutesBefore,
                  minutesAfter: api.settings.minutesAfter,
                ),
        ),
      );
      if (window == null) return null;
      final items = [
        for (final asset in await api.assetsIn(window))
          immichMediaItem(asset, api, diveId: diveId),
      ];
      ref.read(immichShownProvider).remember(items);
      return items;
    });

/// The Immich items shown on dive pages, for [immichLinkerProvider].
final immichShownProvider = Provider<ImmichShown>((ref) => ImmichShown());

/// Stores a shown Immich item when a species is accepted on it.
final immichLinkerProvider = Provider<ImmichLinker>(
  (ref) => ImmichLinker(
    shown: ref.watch(immichShownProvider),
    media: ref.watch(mediaRepositoryProvider),
    releaser: HeldMediaReleaser(
      db: DatabaseService.instance.database,
      sync: ref.watch(syncRepositoryProvider),
    ),
  ),
);
