import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';

/// The 3D lake map is built behind a compile-time flag while it is new
/// (issue #5327): `flutter run --dart-define=LAKE_MAP=true`.
const lakeMapFlag = bool.fromEnvironment('LAKE_MAP');

/// Whether this build offers the 3D lake map at all. Never on the web: the
/// lake pack's release assets send no CORS headers. A native device without
/// Flutter GPU is told so by the page itself, when the renderer fails to
/// start.
bool get lakeMapOffered => lakeMapFlag && !kIsWeb;

/// [lakeMapOffered] for widgets that decide on it at runtime, so a test can
/// switch the lake map on without the compile-time flag.
final lakeMapOfferedProvider = Provider<bool>((ref) => lakeMapOffered);

/// Set once a lake view found that this device cannot draw it (no Flutter
/// GPU): from then on every view that would use the lake renderer keeps its
/// own, for the rest of the session.
final lakeRendererUnsupportedProvider = StateProvider<bool>((ref) => false);

/// The device's network, now and as it changes, for
/// [lakeTerrainUnavailableProvider].
final lakeNetworkProvider = StreamProvider.autoDispose<NetworkKind>((
  ref,
) async* {
  final network = NetworkStatusService();
  yield await network.current();
  yield* network.changes;
}, retry: (_, _) => null);

/// Set when a lake view could load no terrain of the water with this id
/// (its tiles out of reach, or with nothing to draw): a view with terrain of
/// its own, the site's seascape, shows that instead.
///
/// Cleared, so an open view tries the lake again, when the network changes
/// to one that can be used, a copy of the lake is downloaded, or the view
/// would read another archive: a release replaced it, or an older copy read
/// in its place was removed. Kept only while a view watches it, so the lake
/// is also tried again the next time one opens.
final lakeTerrainUnavailableProvider = StateProvider.autoDispose
    .family<bool, String>((ref, waterId) {
      // Only a change counts: the first report says what was already so when
      // the lake failed.
      ref.listen(lakeNetworkProvider, (previous, next) {
        final before = previous?.value;
        final now = next.value;
        if (before == null || now == null || now == before) return;
        if (now != NetworkKind.offline) ref.invalidateSelf();
      });
      String? revision(AsyncValue<LakePackManifest?>? copy) =>
          copy?.value?.waters.single.asset.sha256;
      ref.listen(offlineLakeCopyProvider(waterId), (previous, next) {
        final now = revision(next);
        if (now != null && now != revision(previous)) ref.invalidateSelf();
      });
      String? read;
      void onArchive() {
        final now = _archiveRead(ref, waterId);
        if (now == null || now == read) return;
        // The first one known is what the view starts with.
        if (read != null) ref.invalidateSelf();
        read = now;
      }

      ref
        ..listen(lakeLocatorProvider, (_, _) => onArchive())
        ..listen(offlineLakeCopyProvider(waterId), (_, _) => onArchive());
      onArchive();
      return false;
    });

/// The checksum of the archive a view of the water [waterId] reads (see
/// [lakeToDraw]); null while that is not known.
String? _archiveRead(Ref ref, String waterId) {
  final copy = ref.read(offlineLakeCopyProvider(waterId));
  if (!copy.hasSettled) return null;
  final published = ref
      .read(lakeLocatorProvider)
      .value
      ?.manifest
      .waterById(waterId);
  if (published == null) return null;
  return lakeToDraw(published, copy.value).asset.sha256;
}
