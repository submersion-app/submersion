import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/media/data/repositories/shared_album_video_repository.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/serial_preference_writes.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// When a server video opens at its original (issue #6158). Per device: a
/// phone on mobile data and a desktop on Ethernet want different answers.
class PlayOriginalsNotifier extends StateNotifier<PlayOriginals>
    with SerialPreferenceWrites {
  PlayOriginalsNotifier(SharedPreferences prefs)
    : _prefs = prefs,
      super(_stored(prefs.getString(SettingsKeys.playOriginals)));

  /// Fixed state with nothing behind it.
  PlayOriginalsNotifier.unstored(super.choice) : _prefs = null;

  final SharedPreferences? _prefs;

  static PlayOriginals _stored(String? name) => PlayOriginals.values.firstWhere(
    (choice) => choice.name == name,
    orElse: () => PlayOriginals.never,
  );

  Future<void> set(PlayOriginals choice) {
    if (state == choice) return Future<void>.value();
    state = choice;
    final prefs = _prefs;
    if (prefs == null) return Future<void>.value();
    return writeInTurn(
      () => prefs.setString(SettingsKeys.playOriginals, choice.name),
    );
  }
}

/// Never, with no storage behind it; `rootProviderOverrides` gives it the
/// stored preference.
final playOriginalsProvider =
    StateNotifierProvider<PlayOriginalsNotifier, PlayOriginals>(
      (ref) => PlayOriginalsNotifier.unstored(PlayOriginals.never),
    );

/// Whether Analyse reads a server video's original rather than its smaller
/// copy (issue #6158). Per device, and only for Analyse: automatic scans
/// and Find species runs never fetch an original.
class ScanAtOriginalNotifier extends StateNotifier<bool>
    with SerialPreferenceWrites {
  ScanAtOriginalNotifier(SharedPreferences prefs)
    : _prefs = prefs,
      super(prefs.getBool(SettingsKeys.scanVideosAtOriginal) ?? false);

  /// Fixed state with nothing behind it.
  ScanAtOriginalNotifier.unstored(super.original) : _prefs = null;

  final SharedPreferences? _prefs;

  Future<void> set(bool original) {
    if (state == original) return Future<void>.value();
    state = original;
    final prefs = _prefs;
    if (prefs == null) return Future<void>.value();
    return writeInTurn(
      () => prefs.setBool(SettingsKeys.scanVideosAtOriginal, original),
    );
  }
}

/// The smaller copy, with no storage behind it; `rootProviderOverrides`
/// gives it the stored preference.
final scanAtOriginalProvider =
    StateNotifierProvider<ScanAtOriginalNotifier, bool>(
      (ref) => ScanAtOriginalNotifier.unstored(false),
    );

/// The platform's network check. A seam so tests can answer without the
/// plugin.
final networkStatusProvider = Provider<Future<NetworkKind> Function()>(
  (ref) => NetworkStatusService().current,
);

/// The network this device is on, or null when the check failed.
final networkKindProvider = Provider<Future<NetworkKind?> Function()>((ref) {
  final status = ref.watch(networkStatusProvider);
  return () async {
    try {
      return await status();
    } on Object {
      return null;
    }
  };
});

final sharedAlbumVideoRepositoryProvider = Provider<SharedAlbumVideoRepository>(
  (ref) => SharedAlbumVideoRepository(),
);

/// Whether this device can have videos with two versions on a server: an
/// Immich account signed in here, or a Synology shared album, whether its
/// subscription is on or not: importing one without subscribing keeps an
/// inactive one. An album's videos stay, and go by these settings, when its
/// subscription is deleted, so they count by themselves. The settings show
/// only then, and never in a browser, whose player sends no key.
final serverVideosHereProvider = FutureProvider<bool>((ref) async {
  if (ref.watch(deviceCapabilitiesProvider).isBrowser) return false;
  final signedIn = await ref.watch(immichSignedInIdsProvider.future);
  if (signedIn.isNotEmpty) return true;
  final repository = ref.watch(manifestSubscriptionRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchSubscriptionsChanges());
  final subscriptions = await repository.listAll();
  if (subscriptions.any(
    (s) => SynologyShareLink.tryParseShareUrl(s.manifestUrl) != null,
  )) {
    return true;
  }
  ref.invalidateSelfWhen(
    ref.watch(mediaRepositoryProvider).watchMediaChanges(),
  );
  return ref.watch(sharedAlbumVideoRepositoryProvider).any();
});
