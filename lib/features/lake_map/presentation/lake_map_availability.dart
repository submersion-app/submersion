import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_renderer_probe.dart';

/// The 3D lake map (issue #5327) is in every native build (issue #6183).
/// While it is new, a build can still leave it out:
/// `flutter run --dart-define=LAKE_MAP=false`.
const lakeMapFlag = bool.fromEnvironment('LAKE_MAP', defaultValue: true);

/// Whether this build offers the 3D lake map at all. Never on the web: the
/// lake pack's release assets send no CORS headers. Whether this device can
/// also draw it is [lakeMapUsableProvider].
bool get lakeMapOffered => lakeMapFlag && !kIsWeb;

/// [lakeMapOffered] for widgets that decide on it at runtime, so a test can
/// switch the lake map on or off without the compile-time flag.
final lakeMapOfferedProvider = Provider<bool>((ref) => lakeMapOffered);

/// Set once a lake view found that this device cannot draw it (no Flutter
/// GPU): from then on every view that would use the lake renderer keeps its
/// own, for the rest of the session.
final lakeRendererUnsupportedProvider = StateProvider<bool>((ref) => false);

/// Whether this device has what the lake renderer needs, found out once,
/// before any lake view was tried.
final lakeRendererAvailableProvider = Provider<bool>((ref) => canDrawLakes());

/// Whether to show the ways into the 3D lake map: the build has it and this
/// device can draw it. Without Flutter GPU they would all end at a message
/// that says it cannot.
final lakeMapUsableProvider = Provider<bool>(
  (ref) =>
      ref.watch(lakeMapOfferedProvider) &&
      !ref.watch(lakeRendererUnsupportedProvider) &&
      ref.watch(lakeRendererAvailableProvider),
);

/// The device's network, now and as it changes, for [LakeTerrainMissNotifier].
final lakeNetworkProvider = StreamProvider.autoDispose<NetworkKind>((
  ref,
) async* {
  final network = NetworkStatusService();
  yield await network.current();
  yield* network.changes;
}, retry: (_, _) => null);

/// A lake view that found no terrain: the checksum of the [archive] it read,
/// and whether that archive answered without data ([blank]) or its tiles
/// were out of reach.
typedef LakeTerrainMiss = ({String archive, bool blank});

/// The last miss a view of the water with this id reported. Kept only while
/// a view watches it, so the lake is tried again the next time one opens.
final lakeTerrainMissNotifierProvider = NotifierProvider.autoDispose
    .family<LakeTerrainMissNotifier, LakeTerrainMiss?, String>(
      LakeTerrainMissNotifier.new,
    );

class LakeTerrainMissNotifier extends Notifier<LakeTerrainMiss?> {
  LakeTerrainMissNotifier(this.waterId);

  final String waterId;

  @override
  LakeTerrainMiss? build() {
    // Only a change counts: the first report says what was already so when
    // the lake failed.
    ref.listen(lakeNetworkProvider, (previous, next) {
      final before = previous?.value;
      final now = next.value;
      if (before == null || now == null || now == before) return;
      if (now != NetworkKind.offline) _retry();
    });
    String? revision(AsyncValue<LakePackManifest?>? copy) =>
        copy?.value?.waters.single.asset.sha256;
    ref.listen(offlineLakeCopyProvider(waterId), (previous, next) {
      final now = revision(next);
      if (now != null && now != revision(previous)) _retry();
    });
    return null;
  }

  /// Records that a view which [drawn] was given found no terrain in it.
  void report(LakeWater drawn, {required bool blank}) =>
      state = (archive: drawn.asset.sha256, blank: blank);

  /// The tiles may be in reach now. An archive that did answer, without any
  /// data, would only answer the same again.
  void _retry() {
    if (state?.blank == false) state = null;
  }
}

/// Whether the archive a view of the water with this id would read is known
/// to give no terrain (its tiles out of reach, or with nothing to draw): a
/// view with terrain of its own, the site's seascape, shows that instead.
///
/// An open view tries the lake again when it would read another archive (a
/// release replaced it, or an older copy read in its place was removed), and
/// one whose tiles were out of reach also when the network changes to one
/// that can be used or a copy of the lake is downloaded.
final lakeTerrainUnavailableProvider = Provider.autoDispose
    .family<bool, String>((ref, waterId) {
      final miss = ref.watch(lakeTerrainMissNotifierProvider(waterId));
      if (miss == null) return false;
      // Compared with what would be read now, not cleared on a change: a
      // view can still report on the archive it had when the next one is
      // already known.
      final copy = ref.watch(offlineLakeCopyProvider(waterId));
      final published = ref
          .watch(lakeLocatorProvider)
          .value
          ?.manifest
          .waterById(waterId);
      if (!copy.hasSettled || published == null) return true;
      return lakeToDraw(published, copy.value).asset.sha256 == miss.archive;
    });
