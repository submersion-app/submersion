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
    required this.point,
  });

  final String diveId;
  final String siteId;
  final String siteName;

  /// How far the site lies from the position the link was made from.
  final double distanceMeters;
  final AutoSitePointSource source;

  /// The position the link was made from. For a phone position it is the
  /// only one the dive has, so an undo hands it to the site review.
  final GeoPoint point;
}

/// What [DownloadSiteAssigner.assign] did.
class AutoSiteAssignment {
  const AutoSiteAssignment({
    this.linked = const [],
    this.phonePoints = const {},
  });

  static const empty = AutoSiteAssignment();

  /// The dives linked to a site, in download order.
  final List<AutoAssignedDive> linked;

  /// Dives the phone's position stood for but no own site was linked to,
  /// by dive id. Kept for this session only, so the summary's site review
  /// can suggest sites around them; never written to the dive.
  final Map<String, GeoPoint> phonePoints;

  bool get isEmpty => linked.isEmpty && phonePoints.isEmpty;
}

/// Points a dive at [siteId], only while it still points at
/// [expectedSiteId]. Returns whether it wrote.
typedef SiteLinkWriter =
    Future<bool> Function(
      String diveId,
      String? siteId, {
      required String? expectedSiteId,
    });

/// The dives one profile's share of a download wrote.
typedef DownloadedDivesOfProfile = ({String? diverId, List<String> diveIds});

/// Links each new dive of a dive computer download that has no site to the
/// nearest own site within [radiusMeters] (issue #5967).
///
/// The position is the dive computer's exit or entry fix, else [phoneFix].
/// The phone stands where the diver is now, so its position is offered only
/// to the download's newest dive, and only when it ended recently (see
/// [autoSitePosition]): an earlier dive of the same day may have been at
/// another site. Catalogue sites are never linked; a dive already holding a
/// site is left alone.
class DownloadSiteAssigner {
  DownloadSiteAssigner({
    required Future<Dive?> Function(String diveId) loadDive,
    required Future<List<DiveSite>> Function(String? diverId) loadSites,
    required SiteLinkWriter setSite,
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
    setSite: diveRepository.setSiteIfUnchanged,
    radiusMeters: radiusMeters,
    phoneFix: phoneFix,
  );

  final Future<Dive?> Function(String diveId) _loadDive;
  final Future<List<DiveSite>> Function(String? diverId) _loadSites;
  final SiteLinkWriter _setSite;

  /// How far an own site may lie from the dive's position.
  final double radiusMeters;

  /// The phone's best position during the download, or null.
  final PhoneFix? phoneFix;

  /// Links the dives in [profiles], each against its own profile's sites.
  ///
  /// [newestDiveId] is the only dive the phone's position may stand for:
  /// the newest dive of everything downloaded, or null when that one was
  /// not written as new (merged into a logged dive, left out, or failed).
  /// The newest of the dives given here is no stand-in for it: an earlier
  /// dive may have been at another site.
  ///
  /// Best-effort per dive: a failure leaves that dive for the review page
  /// and goes on with the rest. Never throws.
  Future<AutoSiteAssignment> assign(
    List<DownloadedDivesOfProfile> profiles, {
    String? newestDiveId,
  }) async {
    final dives = <({String? diverId, Dive dive})>[];
    for (final profile in profiles) {
      for (final diveId in profile.diveIds) {
        try {
          final dive = await _loadDive(diveId);
          if (dive != null) dives.add((diverId: profile.diverId, dive: dive));
        } catch (e, stackTrace) {
          _log.warning(
            'Could not read dive $diveId to link a site',
            error: e,
            stackTrace: stackTrace,
          );
        }
      }
    }
    if (dives.isEmpty) return AutoSiteAssignment.empty;

    final linked = <AutoAssignedDive>[];
    final phonePoints = <String, GeoPoint>{};
    final sitesByDiver = <String?, List<DiveSite>?>{};
    for (final entry in dives) {
      final dive = entry.dive;
      try {
        final position = autoSitePosition(
          entry: dive.entryLocation,
          exit: dive.exitLocation,
          diveEndWallClock: _endOf(dive),
          phoneFix: dive.id == newestDiveId ? phoneFix : null,
          maxAccuracyMeters: radiusMeters,
        );
        if (position == null) continue;
        final isPhone = position.source == AutoSitePointSource.phone;

        // Never overwrite a site. One without coordinates still wants a
        // position, which the review can give it from the phone's.
        final current = dive.site;
        if (current != null) {
          if (current.location == null && isPhone) {
            phonePoints[dive.id] = position.point;
          }
          continue;
        }

        final sites = await _sitesOf(entry.diverId, sitesByDiver);
        final nearest = sites == null
            ? null
            : nearestSiteWithin(
                position.point,
                sites,
                radiusMeters: radiusMeters,
              );
        if (nearest == null) {
          if (isPhone) phonePoints[dive.id] = position.point;
          continue;
        }
        final written = await _setSite(
          dive.id,
          nearest.site.id,
          expectedSiteId: null,
        );
        if (!written) {
          // A sync or an edit gave it a site since it was read, which stays.
          // The review passes over the dive when that site is located.
          if (isPhone) phonePoints[dive.id] = position.point;
          continue;
        }
        linked.add(
          AutoAssignedDive(
            diveId: dive.id,
            siteId: nearest.site.id,
            siteName: nearest.site.name,
            distanceMeters: nearest.distanceMeters,
            source: position.source,
            point: position.point,
          ),
        );
      } catch (e, stackTrace) {
        _log.warning(
          'Could not link dive ${dive.id} to a site',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }
    return AutoSiteAssignment(linked: linked, phonePoints: phonePoints);
  }

  /// The located sites of [diverId], read once per profile; null when they
  /// cannot be read, which leaves that profile's dives for the review.
  Future<List<DiveSite>?> _sitesOf(
    String? diverId,
    Map<String?, List<DiveSite>?> cache,
  ) async {
    if (cache.containsKey(diverId)) return cache[diverId];
    List<DiveSite>? sites;
    try {
      sites = [
        for (final site in await _loadSites(diverId))
          if (site.location != null) site,
      ];
    } catch (e, stackTrace) {
      _log.warning(
        'Could not read the sites to link a download to',
        error: e,
        stackTrace: stackTrace,
      );
    }
    return cache[diverId] = sites;
  }

  /// The entries of [linked] whose dive still points at the site the
  /// assignment chose: not one the diver relinked or deleted since.
  Future<List<AutoAssignedDive>> stillLinked(
    List<AutoAssignedDive> linked,
  ) async => [
    for (final entry in linked)
      if ((await _loadDive(entry.diveId))?.site?.id == entry.siteId) entry,
  ];

  /// Unlinks the dives in [linked] that still point at the site the
  /// assignment chose, as each is written; any other is left alone. Returns
  /// the entries it unlinked. Throws when a write fails.
  Future<List<AutoAssignedDive>> undo(List<AutoAssignedDive> linked) async => [
    for (final entry in linked)
      if (await _setSite(entry.diveId, null, expectedSiteId: entry.siteId))
        entry,
  ];

  /// When [dive] ended, in its stored wall-clock-UTC form.
  static DateTime _endOf(Dive dive) {
    final exit = dive.exitTime;
    if (exit != null) return exit;
    final runtime = dive.effectiveRuntime ?? Duration.zero;
    return dive.effectiveEntryTime.add(runtime);
  }
}
