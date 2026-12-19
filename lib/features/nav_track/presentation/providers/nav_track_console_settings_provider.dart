import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_data_retention.dart';
import 'package:submersion/features/nav_track/data/repositories/nav_track_repository.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_settings_parser.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';

const _log = LoggerService('NavTrackConsoleSettings');

/// The Seacraft ENC console's settings and dive plan for route [id], read
/// from the `.T` file in the route's stored bundle (issue #5921, design spec
/// 2026-12-19-seacraft-enc-plan-and-source-names-design.md, D3).
///
/// Null for a route that is not from a Seacraft ENC, keeps no file, keeps a
/// CSV rather than the console's files, or whose bundle has no `.T`. A file
/// that cannot be read also yields null: the route was readable when it was
/// imported, and its page must not fail over an extra card (D11).
// no-tick: rebuilds through navTrackByIdProvider, which subscribes to
// watchRouteChanges; every write of the row stamps updatedAt or hlc.
final navTrackConsoleSettingsProvider = FutureProvider.autoDispose
    .family<SeacraftEncSettings?, String>((ref, id) async {
      retainDiveData(ref);
      final route = await ref.watch(navTrackByIdProvider(id).future);
      if (route == null) return null;
      return loadNavTrackConsoleSettings(
        ref.watch(navTrackRepositoryProvider),
        route,
      );
    });

/// [navTrackConsoleSettingsProvider]'s read of [route]'s `.T` file from
/// [repository]; see there for when it is null.
///
/// The plan's upload time comes back on the route's own clock, as a UTC
/// value holding the wall-clock time (the way the route's samples are
/// kept): the console writes real UTC, and the bundle records the offset the
/// route was put on. Without one, the device's zone at that time is used.
Future<SeacraftEncSettings?> loadNavTrackConsoleSettings(
  NavTrackRepository repository,
  NavTrack route,
) async {
  if (route.source != NavTrackSource.seacraftEnc || !route.hasSourceFile) {
    return null;
  }
  try {
    final file = await repository.getSourceFile(route.id);
    if (file == null || !isSeacraftEncBundleBytes(file)) return null;
    final bundle = readSeacraftEncBundle(file);
    final settingsFile = bundle.settings;
    if (settingsFile == null) return null;
    final settings = readSeacraftEncSettings(settingsFile);
    final loadedAt = settings.planLoadedAt;
    if (loadedAt == null) return settings;
    return SeacraftEncSettings(
      values: settings.values,
      plan: settings.plan,
      planLoadedAt: _onRouteClock(loadedAt, bundle.utcOffsetMinutes),
    );
  } catch (e, stackTrace) {
    _log.warning(
      'Console settings of route ${route.id} cannot be read',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  }
}

/// [utc] as wall-clock time held in a UTC value: shifted by
/// [offsetMinutes], or by the device's zone at that time without one.
DateTime _onRouteClock(DateTime utc, int? offsetMinutes) {
  final offset = offsetMinutes == null
      ? utc.toLocal().timeZoneOffset
      : Duration(minutes: offsetMinutes);
  return utc.toUtc().add(offset);
}
