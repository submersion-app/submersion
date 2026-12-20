import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/matching/auto_site_assignment.dart';

const _log = LoggerService('DownloadSiteAssigner');

/// One dive a download linked to an own site on its own.
class AutoAssignedDive {
  const AutoAssignedDive({
    required this.diveId,
    required this.siteId,
    required this.siteName,
    required this.distanceMeters,
    required this.source,
  });

  final String diveId;
  final String siteId;
  final String siteName;

  /// How far the site lies from the position the link was made from.
  final double distanceMeters;
  final AutoSitePointSource source;
}

/// What [DownloadSiteAssigner.assign] did.
class AutoSiteAssignment {
  const AutoSiteAssignment({
    this.linked = const [],
    this.phonePoints = const {},
  });

  static const empty = AutoSiteAssignment();

  /// The dives linked to a site, oldest first.
  final List<AutoAssignedDive> linked;

  /// Dives the phone's position stood for but no own site lay close to, by
  /// dive id. Kept for this session only, so the summary's site review can
  /// suggest catalogue sites around them; never written to the dive.
  final Map<String, GeoPoint> phonePoints;

  bool get isEmpty => linked.isEmpty && phonePoints.isEmpty;
}

/// The dives one profile's share of a download wrote.
typedef DownloadedDivesOfProfile = ({String? diverId, List<String> diveIds});

/// Links each new dive of a dive computer download that has no site to the
/// nearest own site within [radiusMeters] (issue #5967).
///
/// The position is the dive computer's exit or entry fix, else [phoneFix]
/// when it stands for the dive (see [autoSitePosition]). Catalogue sites are
/// never linked; a dive already holding a site is left alone.
class DownloadSiteAssigner {
  DownloadSiteAssigner({
    required Future<Dive?> Function(String diveId) loadDive,
    required Future<List<DiveSite>> Function(String? diverId) loadSites,
    required Future<void> Function(String diveId, String? siteId) setSite,
    required this.radiusMeters,
    this.phoneFix,
  }) : _loadDive = loadDive,
       _loadSites = loadSites,
       _setSite = setSite;

  /// The assigner over the app's repositories.
  factory DownloadSiteAssigner.fromRepositories({
    required DiveRepository diveRepository,
    required SiteRepository siteRepository,
    required double radiusMeters,
    PhoneFix? phoneFix,
  }) => DownloadSiteAssigner(
    loadDive: diveRepository.getDiveById,
    loadSites: (diverId) => siteRepository.getAllSites(diverId: diverId),
    setSite: diveRepository.setSite,
    radiusMeters: radiusMeters,
    phoneFix: phoneFix,
  );

  final Future<Dive?> Function(String diveId) _loadDive;
  final Future<List<DiveSite>> Function(String? diverId) _loadSites;
  final Future<void> Function(String diveId, String? siteId) _setSite;

  /// How far an own site may lie from the dive's position.
  final double radiusMeters;

  /// The phone's best position during the download, or null.
  final PhoneFix? phoneFix;

  /// Links the dives in [profiles], each against its own profile's sites.
  /// Best-effort per dive: a failure leaves that dive for the review page
  /// and goes on with the rest. Never throws.
  Future<AutoSiteAssignment> assign(
    List<DownloadedDivesOfProfile> profiles,
  ) async {
    final linked = <AutoAssignedDive>[];
    final phonePoints = <String, GeoPoint>{};
    for (final profile in profiles) {
      if (profile.diveIds.isEmpty) continue;
      final List<DiveSite> sites;
      try {
        sites = [
          for (final site in await _loadSites(profile.diverId))
            if (site.location != null) site,
        ];
      } catch (e, stackTrace) {
        _log.warning(
          'Could not read the sites to link a download to',
          error: e,
          stackTrace: stackTrace,
        );
        continue;
      }
      for (final diveId in profile.diveIds) {
        try {
          final dive = await _loadDive(diveId);
          if (dive == null || dive.site != null) continue;
          final position = autoSitePosition(
            entry: dive.entryLocation,
            exit: dive.exitLocation,
            diveEndWallClock: _endOf(dive),
            phoneFix: phoneFix,
            maxAccuracyMeters: radiusMeters,
          );
          if (position == null) continue;
          final nearest = nearestSiteWithin(
            position.point,
            sites,
            radiusMeters: radiusMeters,
          );
          if (nearest == null) {
            if (position.source == AutoSitePointSource.phone) {
              phonePoints[diveId] = position.point;
            }
            continue;
          }
          await _setSite(diveId, nearest.site.id);
          linked.add(
            AutoAssignedDive(
              diveId: diveId,
              siteId: nearest.site.id,
              siteName: nearest.site.name,
              distanceMeters: nearest.distanceMeters,
              source: position.source,
            ),
          );
        } catch (e, stackTrace) {
          _log.warning(
            'Could not link dive $diveId to a site',
            error: e,
            stackTrace: stackTrace,
          );
        }
      }
    }
    return AutoSiteAssignment(linked: linked, phonePoints: phonePoints);
  }

  /// Unlinks the dives in [linked] that still point at the site the
  /// assignment chose; a dive the diver relinked or deleted since is left
  /// alone. Returns how many it unlinked. Throws when a write fails.
  Future<int> undo(List<AutoAssignedDive> linked) async {
    var unlinked = 0;
    for (final entry in linked) {
      final dive = await _loadDive(entry.diveId);
      if (dive == null || dive.site?.id != entry.siteId) continue;
      await _setSite(entry.diveId, null);
      unlinked++;
    }
    return unlinked;
  }

  /// When [dive] ended, in its stored wall-clock-UTC form.
  static DateTime _endOf(Dive dive) {
    final exit = dive.exitTime;
    if (exit != null) return exit;
    final runtime = dive.effectiveRuntime ?? Duration.zero;
    return dive.effectiveEntryTime.add(runtime);
  }
}
