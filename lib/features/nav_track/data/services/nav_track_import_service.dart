import 'dart:typed_data';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/nav_track/data/repositories/nav_track_repository.dart';
import 'package:submersion/features/nav_track/data/services/parsers/parsed_nav_track.dart';
import 'package:submersion/features/gps_log/data/services/track_import/track_timezone_resolver.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_csv_parser.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_route_reader.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track_point.dart';
import 'package:submersion/features/nav_track/domain/nav_track_matcher.dart';
import 'package:submersion/features/nav_track/domain/nav_track_segmenter.dart';
import 'package:submersion/features/nav_track/domain/nav_track_stats.dart';

/// A parsed route, ready for the review page: everything it needs to show
/// before anything is written (spec 2026-09-10-underwater-nav-track-design.md,
/// "Import and format detection", "Review page").
class NavTrackImportPreview {
  final ParsedNavTrack parsed;
  final NavTrackStats stats;
  final NavTrackSegmentation segmentation;

  /// Dives whose time window overlaps the route's recording window
  /// (`NavTrackMatcher.candidatesFor`). Empty means no match; more than one
  /// means the diver must choose; exactly one is the pre-selected proposal.
  final List<Dive> candidateDives;

  /// The dives nearest the recording's start by time
  /// (`NavTrackMatcher.nearestByStart`), offered for a manual link only
  /// when [candidateDives] is empty: a recording device's clock set too far
  /// off for any dive to overlap (issue #2691). Empty whenever
  /// [candidateDives] is not, and never pre-selected.
  final List<Dive> nearbyDives;

  /// An existing route already stored from the same file (the same key,
  /// [navTrackFileKey], recorded within
  /// [NavTrackImportService.duplicateWindow] of this one),
  /// or null when this looks like a fresh import. The review page asks
  /// whether to update that route or import a new one (issue #4231).
  final String? duplicateOfRouteId;

  /// True when [duplicateOfRouteId]'s recording overlaps this one in time:
  /// the same recording read again, which the review page proposes to
  /// update. A file of the same name recorded at another time within the
  /// window may be a different dive (a console that started its numbering
  /// over), so the page leaves that choice to the diver.
  final bool duplicateIsSameRecording;

  final String sourceRef;

  /// The bytes to store with the route: the picked file itself, or for a
  /// Seacraft ENC `.dat` or a ZIP without the app's manifest, the bundle
  /// built from it (design spec 2026-12-09-seacraft-enc-ble-import-design.md,
  /// D2, D12).
  final Uint8List sourceFile;

  /// The diver this preview was prepared for: whose dives it proposes and
  /// whose routes it checked for a duplicate. Saving passes it back to
  /// [NavTrackImportService.commit], so switching profile while the review
  /// is open cannot apply this preview to another diver's data. Null with no
  /// diver profile (every dive and route was considered).
  final String? diverId;

  const NavTrackImportPreview({
    required this.parsed,
    required this.stats,
    required this.segmentation,
    required this.candidateDives,
    required this.nearbyDives,
    required this.duplicateOfRouteId,
    this.duplicateIsSameRecording = false,
    required this.sourceRef,
    required this.sourceFile,
    this.diverId,
  });

  /// True when the recording shows no movement at all: distance and speed
  /// stay at zero throughout (the design spec's "no movement recorded"
  /// warning; the ENC3 bench-test fixture is exactly this shape).
  bool get hasNoMovement =>
      stats.totalDistance <= 0 &&
      (stats.maxSpeed == null || stats.maxSpeed == 0);
}

/// A route file read for import: the route, the bytes to keep with it, and
/// the name to keep it under ([NavTrackImportService.readFile]).
typedef NavTrackFileRead = ({
  ParsedNavTrack parsed,
  Uint8List sourceFile,
  String sourceRef,
});

/// The key two routes from the same console recording share, whichever way
/// they arrived (design spec 2026-12-09-seacraft-enc-ble-import-design.md,
/// D6): a name ending in `<nnn>.DAT`, `<nnn>.DAT.csv` or `<nnn>.zip`, in any
/// case and after any prefix, becomes `enc:<nnn>`. Any other name is its
/// own key.
String navTrackSourceKey(String sourceRef) {
  final match = _encRouteName.firstMatch(sourceRef);
  return match == null ? sourceRef : 'enc:${match.group(1)}';
}

/// The key a file read for import ([NavTrackFileRead]) matches stored
/// routes by: for the console's files, the route they hold (`enc:013` for
/// `reef-trip.zip` holding `013.DAT`), else [navTrackSourceKey] of its name.
/// The name a bundle is kept under is the diver's own and may carry no
/// route number (design spec
/// 2026-12-19-seacraft-enc-plan-and-source-names-design.md, D15).
String navTrackFileKey({
  required Uint8List sourceFile,
  required String sourceRef,
}) {
  if (isSeacraftEncBundleBytes(sourceFile)) {
    final number = seacraftEncBundleRouteNumber(sourceFile);
    if (number != null) return 'enc:$number';
  }
  return navTrackSourceKey(sourceRef);
}

/// The key stored [route] matches files by, or null when it keeps no name:
/// [navTrackSourceKey] of its name, or, for a Seacraft ENC route whose name
/// carries no route number (a bundle kept under the name it was picked
/// under, D15), the route its stored bundle holds. Only those routes cost a
/// read of their file; a file that cannot be read keys by the name.
Future<String?> navTrackStoredSourceKey(
  NavTrackRepository repository,
  NavTrack route,
) async {
  final ref = route.sourceRef;
  if (ref == null) return null;
  final byName = navTrackSourceKey(ref);
  if (byName.startsWith('enc:') || route.source != NavTrackSource.seacraftEnc) {
    return byName;
  }
  try {
    final file = await repository.getSourceFile(route.id);
    if (file == null) return byName;
    return navTrackFileKey(sourceFile: file, sourceRef: ref);
  } catch (e, stackTrace) {
    _log.warning(
      'Source file of route ${route.id} cannot be read for its key',
      error: e,
      stackTrace: stackTrace,
    );
    return byName;
  }
}

const _log = LoggerService('NavTrackImportService');

final _encRouteName = RegExp(
  r'(?:^|\D)(\d{3})\.(?:dat(?:\.csv)?|zip)$',
  caseSensitive: false,
);

/// The console's route number in a file name such as `013.DAT`, or `000`
/// without a name ([NavTrackImportService.readFile] turns away a `.dat` whose
/// name has none).
String _routeNumberOf(String? fileName) {
  if (fileName == null) return '000';
  final match = _encRouteName.firstMatch(fileName);
  return match?.group(1) ?? '000';
}

/// Prepares and commits a Seacraft ENC route import in two steps, so the
/// review page can let the diver adjust the dive link, the site and the
/// clock offset before anything is persisted.
class NavTrackImportService {
  final NavTrackRepository _routeRepository;
  final DiveRepository _diveRepository;
  final Future<String?> Function() _currentDiverId;
  final int Function(DateTime utc) _deviceOffsetMinutesAt;

  /// [currentDiverId] resolves the active diver, whose dives the review
  /// proposes and who owns the new route. Omitted (or resolving to null),
  /// every dive is considered and the route is ownerless.
  ///
  /// [deviceOffsetMinutesAt] is the device's time zone offset at an instant,
  /// the fallback for a recording in real UTC that no dive places (D3).
  NavTrackImportService({
    NavTrackRepository? routeRepository,
    DiveRepository? diveRepository,
    Future<String?> Function()? currentDiverId,
    int Function(DateTime utc)? deviceOffsetMinutesAt,
  }) : _routeRepository = routeRepository ?? NavTrackRepository(),
       _diveRepository = diveRepository ?? DiveRepository(),
       _currentDiverId = currentDiverId ?? _noDiver,
       _deviceOffsetMinutesAt = deviceOffsetMinutesAt ?? _deviceOffset;

  static Future<String?> _noDiver() async => null;

  static int _deviceOffset(DateTime utc) =>
      utc.toLocal().timeZoneOffset.inMinutes;

  /// Reads [bytes] as a route for import or for an update: a Seacraft ENC
  /// CSV, a `.dat` (told by [fileName], which must be the console's
  /// `NNN.DAT`; any other `.dat` is not a console log) or a ZIP bundle. A
  /// recording in real UTC is put on the dives' wall clock with the offset
  /// [dives] constrain, otherwise the device's zone at the recording time
  /// (D3), and kept as a bundle that records that offset. Without [dives],
  /// the active diver's are read.
  ///
  /// The route is kept under [fileName], the diver's own name for it, also
  /// when it carries no route number (`reef-trip.zip`): matching reads the
  /// route from the bundle ([navTrackFileKey], D15). Only a bundle whose
  /// name names another route (`014.zip` holding `013.DAT`) becomes
  /// `<nnn>.zip`, since a stored name with a number is matched by it.
  ///
  /// Throws [NavTrackParseException] when [bytes] are not a route.
  Future<NavTrackFileRead> readFile(
    Uint8List bytes, {
    String? fileName,
    List<Dive>? dives,
  }) async {
    final SeacraftEncBundle picked;
    var sourceRef = fileName ?? 'import.csv';
    if (isSeacraftEncBundleBytes(bytes)) {
      picked = readSeacraftEncBundleForImport(bytes);
      // A bundle keeps the name it was picked under (D15 of the plan and
      // source names spec); a name with no route number is matched through
      // the bundle. A name that names another route would be matched as
      // that route, so the route the bundle holds names it instead.
      final key = navTrackSourceKey(sourceRef);
      if (key.startsWith('enc:') && key != 'enc:${picked.routeNumber}') {
        sourceRef = '${picked.routeNumber}.zip';
      }
    } else if (fileName != null && fileName.toLowerCase().endsWith('.dat')) {
      // Other apps write `.dat` files too. A misshapen `NNN.DAT` is left to
      // the parser, which reports its data as bad.
      if (!isSeacraftEncConsoleDatName(fileName)) {
        throw NavTrackParseException(
          '$fileName is not a console recording (NNN.DAT)',
          reason: NavTrackParseReason.unsupportedFormat,
        );
      }
      picked = SeacraftEncBundle(
        routeNumber: _routeNumberOf(fileName),
        dat: bytes,
      );
    } else {
      return (
        parsed: parseSeacraftEncCsv(bytes),
        sourceFile: bytes,
        sourceRef: sourceRef,
      );
    }
    if (picked.utcOffsetMinutes != null) {
      // Re-encoded, so files of a ZIP the reader ignores are not stored.
      return (
        parsed: readSeacraftEncRoute(picked),
        sourceFile: picked.encode(),
        sourceRef: sourceRef,
      );
    }
    final span = seacraftEncUtcSpan(picked.dat);
    final deviceOffset = _deviceOffsetMinutesAt(span.first);
    final offset =
        resolveOffsetFromDives(
          firstFixUtc: span.first,
          lastFixUtc: span.last,
          dives:
              dives ??
              await _diveRepository.getAllDives(
                diverId: await _currentDiverId(),
              ),
          deviceOffsetMinutes: deviceOffset,
        ) ??
        deviceOffset;
    final bundle = picked.copyWith(utcOffsetMinutes: offset);
    return (
      parsed: readSeacraftEncRoute(bundle),
      sourceFile: bundle.encode(),
      sourceRef: sourceRef,
    );
  }

  /// The sample counts of the active diver's stored Seacraft ENC routes, by
  /// route key ([navTrackSourceKey]), for telling which routes on a console
  /// are already in the log (design spec
  /// 2026-12-09-seacraft-enc-ble-import-design.md, D9).
  Future<Map<String, Set<int>>> storedEncPointCounts() async {
    final routes = await _routeRepository.getAll(
      diverId: await _currentDiverId(),
    );
    final counts = <String, Set<int>>{};
    for (final route in routes) {
      if (route.source != NavTrackSource.seacraftEnc) continue;
      final key = await navTrackStoredSourceKey(_routeRepository, route);
      if (key == null) continue;
      (counts[key] ??= {}).add(route.pointCount);
    }
    return counts;
  }

  /// Reads [bytes] ([readFile]) and gathers what the review page shows.
  /// Throws [NavTrackParseException] (with its [NavTrackParseReason]) on
  /// anything the diver needs to act on; callers surface that through
  /// `navTrackParseErrorText`, never a raw message. Writes nothing.
  Future<NavTrackImportPreview> prepare(
    Uint8List bytes, {
    String? fileName,
  }) async {
    // Resolved once: the time zone, the proposal and the duplicate check
    // must agree on whose dives and routes they read.
    final diverId = await _currentDiverId();
    final dives = await _diveRepository.getAllDives(diverId: diverId);

    final read = await readFile(bytes, fileName: fileName, dives: dives);
    final parsed = read.parsed;
    final stats = NavTrackStats.of(parsed.points);
    final segmentation = NavTrackSegmenter.classify(parsed.points);

    final routeStartSeconds = parsed.points.first.timestamp;
    final routeEndSeconds = parsed.points.last.timestamp;
    final candidates = NavTrackMatcher.candidatesFor(
      routeStartSeconds: routeStartSeconds,
      routeEndSeconds: routeEndSeconds,
      dives: dives,
    );
    final nearby = candidates.isEmpty
        ? NavTrackMatcher.nearestByStart(
            routeStartSeconds: routeStartSeconds,
            dives: dives,
          )
        : const <Dive>[];

    final sourceRef = read.sourceRef;
    final duplicate = await _findDuplicate(
      navTrackFileKey(sourceFile: read.sourceFile, sourceRef: sourceRef),
      parsed.points,
      diverId: diverId,
    );

    return NavTrackImportPreview(
      parsed: parsed,
      stats: stats,
      segmentation: segmentation,
      candidateDives: candidates,
      nearbyDives: nearby,
      duplicateOfRouteId: duplicate?.id,
      duplicateIsSameRecording: duplicate?.sameRecording ?? false,
      sourceRef: sourceRef,
      sourceFile: read.sourceFile,
      diverId: diverId,
    );
  }

  /// Writes [parsed] as a new route, optionally pre-linked to [dive] (the
  /// diver's own choice on the review page) and anchored to [site].
  ///
  /// A null [dive] leaves the route unlinked. No match sweep runs here: the
  /// review page already proposes the unique time-window match, so arriving
  /// without a dive means the diver chose "Leave unlinked" (or there was no
  /// single match to propose), and a sweep would only override that choice.
  ///
  /// [diverId] is the preview's own [NavTrackImportPreview.diverId], never
  /// the active diver re-read at save time: [dive] came from that diver's
  /// scope. It owns an unlinked route.
  ///
  /// [sourceFile] is the file [parsed] came from, stored with the route
  /// (issue #4231). An anchor the file carries ([ParsedNavTrack.anchor]) is
  /// stored as the route's own and wins over [siteId]'s pin; its settings
  /// become the route's source metadata.
  Future<String> commit({
    required ParsedNavTrack parsed,
    required String sourceRef,
    required String? diverId,
    Dive? dive,
    String? siteId,
    String? name,
    String? deviceName,
    String? equipmentId,
    Uint8List? sourceFile,
  }) => _routeRepository.insertImportedRoute(
    points: parsed.points,
    source: NavTrackSource.seacraftEnc,
    sourceRef: sourceRef,
    deviceName: deviceName,
    name: name,
    diveId: dive?.id,
    diverId: diverId,
    siteId: siteId,
    equipmentId: equipmentId,
    anchorLatitude: parsed.anchor?.latitude,
    anchorLongitude: parsed.anchor?.longitude,
    sourceMetadata: parsed.sourceMetadata,
    sourceFile: sourceFile,
  );

  /// Replaces [routeId]'s data with [parsed], the file [sourceFile] read
  /// again, and keeps every setting on the route (issue #4231): the dive
  /// link, site, name, device, anchor and correction. A non-null
  /// [sourceRef] also records the file's name. A route with no anchor at all
  /// takes the file's own ([ParsedNavTrack.anchor], D7); the file's settings
  /// replace the source metadata. Returns false when the route no longer
  /// exists.
  Future<bool> updateFromFile({
    required String routeId,
    required ParsedNavTrack parsed,
    required Uint8List sourceFile,
    String? sourceRef,
  }) => _routeRepository.updateImportedData(
    routeId,
    points: parsed.points,
    sourceFile: sourceFile,
    sourceRef: sourceRef,
    anchorIfMissing: parsed.anchor,
    sourceMetadata: parsed.sourceMetadata,
  );

  /// True when [parsed] is [route]'s own recording read again: the two
  /// recording windows overlap in time, or, for a Seacraft ENC route, are
  /// the same recording one time zone apart ([_isOneZoneApart]). A file of
  /// the same name recorded at another time may be a different dive.
  ///
  /// [route] needs its points for the second test; without them only an
  /// overlap counts.
  static bool isSameRecording(NavTrack route, ParsedNavTrack parsed) {
    final startMs = parsed.points.first.timestamp * 1000;
    final endMs = parsed.points.last.timestamp * 1000;
    return _overlaps(route, startMs, endMs) ||
        (route.source == NavTrackSource.seacraftEnc &&
            _isOneZoneApart(route.points, parsed.points));
  }

  static bool _overlaps(NavTrack route, int startMs, int endMs) =>
      route.startTime <= endMs && route.endTime >= startMs;

  /// True when [a] and [b] are the same ENC recording on two clocks (design
  /// spec 2026-12-09-seacraft-enc-ble-import-design.md, D29). The official
  /// CSV carries the phone's time zone at the recording, while the console's
  /// files are put on the dives' wall clock, so the two may not overlap at
  /// all.
  ///
  /// The starts must lie a whole number of quarter hours apart, at most
  /// 14 hours, give or take a minute; that alone accepts about one shift in
  /// seven, and a match proposes replacing the stored route's data. So the
  /// samples must agree as well ([_sameSamples]): a time zone moves a
  /// recording, it never changes what was recorded. Lengths are not
  /// compared, because the official CSV can stop minutes before the
  /// console's file does.
  static bool _isOneZoneApart(List<NavTrackPoint> a, List<NavTrackPoint> b) {
    if (a.isEmpty || b.isEmpty) return false;
    const quarterHourMs = 15 * 60 * 1000;
    const toleranceMs = 60 * 1000;
    final shiftSeconds = a.first.timestamp - b.first.timestamp;
    final shift = shiftSeconds.abs() * 1000;
    if (shift > _maxZoneShiftMs) return false;
    final rest = shift % quarterHourMs;
    if (rest > toleranceMs && quarterHourMs - rest > toleranceMs) return false;
    // The zone itself, a whole quarter hour: the starts may differ by a
    // record or two besides it (one copy starting a second later), and the
    // samples are compared second by second.
    final zoneSeconds = (shiftSeconds / 900).round() * 900;
    return _sameSamples(a, b, zoneSeconds);
  }

  /// The largest start shift [_isOneZoneApart] accepts: 14 hours and a
  /// minute.
  static const int _maxZoneShiftMs = (14 * 60 + 1) * 60 * 1000;

  /// [_isOneZoneApart] for a stored route, whose points [getAll] leaves
  /// out: read only for a route whose start could be one zone off.
  Future<bool> _isOneZoneApartStored(
    String routeId,
    List<NavTrackPoint> points,
  ) async {
    final route = await _routeRepository.getById(routeId);
    return route != null && _isOneZoneApart(route.points, points);
  }

  /// How many of the first samples [_sameSamples] compares.
  static const int _comparedSamples = 120;

  /// True when [b]'s first samples, moved by [shiftSeconds], find samples of
  /// [a] at the same moment with the same depth and distance (within the
  /// CSV's rounding), for at least nine in ten of them. Only the stretch
  /// both recordings cover is compared, since one may stop before the
  /// other.
  static bool _sameSamples(
    List<NavTrackPoint> a,
    List<NavTrackPoint> b,
    int shiftSeconds,
  ) {
    const tolerance = 0.15;
    final byTime = {for (final p in a) p.timestamp: p};
    var compared = 0;
    var matched = 0;
    final aFirst = a.first.timestamp;
    final aLast = a.last.timestamp;
    for (final p in b) {
      if (compared == _comparedSamples) break;
      final t = p.timestamp + shiftSeconds;
      if (t < aFirst || t > aLast) continue;
      compared++;
      final q = byTime[t];
      if (q == null) continue;
      if ((q.depth - p.depth).abs() > tolerance) continue;
      final qd = q.distance;
      final pd = p.distance;
      if (qd != null && pd != null && (qd - pd).abs() > tolerance) continue;
      matched++;
    }
    // A sliver of shared time proves nothing: ten samples, or all of the
    // shorter recording.
    final shorter = a.length < b.length ? a.length : b.length;
    final needed = shorter < 10 ? shorter : 10;
    return compared >= needed && compared > 0 && matched * 10 >= compared * 9;
  }

  /// How far apart two recordings from a file of the same name may start
  /// and still count as the same recording.
  ///
  /// A console numbers its files and starts over once it runs out (a
  /// Seacraft ENC from `001` to `050`), so a name alone matches different
  /// dives months apart. A week covers a re-import days later, a console
  /// clock set a few hours off and a dive spanning midnight.
  static const Duration duplicateWindow = Duration(days: 7);

  /// An existing route from the same source file (its key,
  /// [navTrackStoredSourceKey], is [key]) recorded within [duplicateWindow]
  /// of this one, or null, preferring one whose recording overlaps this one
  /// ([sameRecording]). A cheap linear scan over every stored route: import
  /// happens rarely enough (one file at a time, by hand) that this need not
  /// be indexed.
  Future<({String id, bool sameRecording})?> _findDuplicate(
    String key,
    List<NavTrackPoint> points, {
    String? diverId,
  }) async {
    final windowMs = duplicateWindow.inMilliseconds;
    final startMs = points.first.timestamp * 1000;
    final endMs = points.last.timestamp * 1000;
    // Only routes [diverId] can see: updating overwrites the duplicate's
    // data, so another diver's recording of the same file must never be
    // offered.
    final existing = await _routeRepository.getAll(diverId: diverId);
    String? nearId;
    for (final route in existing) {
      // Only an ENC route can be updated from an ENC file: a route of
      // another source with the same file name keeps its own data.
      if (route.source != NavTrackSource.seacraftEnc) continue;
      if (await navTrackStoredSourceKey(_routeRepository, route) != key) {
        continue;
      }
      if (_overlaps(route, startMs, endMs)) {
        return (id: route.id, sameRecording: true);
      }
      if (key.startsWith('enc:') &&
          (route.startTime - startMs).abs() <= _maxZoneShiftMs &&
          await _isOneZoneApartStored(route.id, points)) {
        return (id: route.id, sameRecording: true);
      }
      // The rule is about when the recordings start, not how close their
      // spans come: a stored recording running for days must not count
      // because its end reaches near this one's start.
      final near = (route.startTime - startMs).abs() <= windowMs;
      if (near) nearId ??= route.id;
    }
    return nearId == null ? null : (id: nearId, sameRecording: false);
  }
}
