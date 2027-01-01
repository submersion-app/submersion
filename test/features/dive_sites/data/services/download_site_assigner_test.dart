import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/services/download_site_assigner.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/matching/auto_site_assignment.dart';

/// An in-memory log: dives by id and each profile's sites.
class _Log {
  final dives = <String, Dive>{};
  final sitesByDiver = <String?, List<DiveSite>>{};
  final writes = <(String, String?)>[];
  Object? failSitesWith;
  final failDiveIds = <String>{};
  final failWriteIds = <String>{};

  Future<Dive?> loadDive(String id) async {
    if (failDiveIds.contains(id)) throw StateError('read failed');
    return dives[id];
  }

  Future<List<DiveSite>> loadSites(String? diverId) async {
    final failure = failSitesWith;
    if (failure != null) throw failure;
    return sitesByDiver[diverId] ?? const [];
  }

  /// Runs as a write starts: another writer (a sync, an edit) that got in
  /// after the dive was read.
  void Function()? beforeWrite;

  Future<bool> setSite(
    String diveId,
    String? siteId, {
    required String? expectedSiteId,
  }) async {
    beforeWrite?.call();
    if (failWriteIds.contains(diveId)) throw StateError('write failed');
    final dive = dives[diveId];
    if (dive == null || dive.site?.id != expectedSiteId) return false;
    writes.add((diveId, siteId));
    final site = siteId == null
        ? null
        : sitesByDiver.values
              .expand((s) => s)
              .firstWhere((s) => s.id == siteId);
    dives[diveId] = site == null
        ? dive.copyWith(clearSite: true)
        : dive.copyWith(site: site);
    return true;
  }

  DownloadSiteAssigner assigner({double radius = 100, PhoneFix? phoneFix}) =>
      DownloadSiteAssigner(
        loadDive: loadDive,
        loadSites: loadSites,
        setSite: setSite,
        radiusMeters: radius,
        phoneFix: phoneFix,
      );
}

void main() {
  const metre = 1 / 111195.0;
  const origin = GeoPoint(46.5, 7.5);
  GeoPoint north(double metres) =>
      GeoPoint(origin.latitude + metres * metre, origin.longitude);

  // The download ran at 15:00; dives end at 14:00 unless told otherwise.
  final downloadAt = DateTime.utc(2026, 7, 1, 15);
  final recentStart = DateTime.utc(2026, 7, 1, 13);

  late _Log log;

  setUp(() {
    log = _Log()
      ..sitesByDiver['diver-a'] = [
        DiveSite(id: 'reef', name: 'Reef', location: north(40)),
        DiveSite(id: 'jetty', name: 'Jetty', location: north(90)),
        const DiveSite(id: 'nowhere', name: 'No position'),
      ];
  });

  Dive dive(
    String id, {
    GeoPoint? entry,
    GeoPoint? exit,
    DateTime? start,
    DiveSite? site,
  }) => Dive(
    id: id,
    dateTime: start ?? recentStart,
    entryTime: start ?? recentStart,
    runtime: const Duration(hours: 1),
    entryLocation: entry,
    exitLocation: exit,
    site: site,
  );

  PhoneFix phoneAt(GeoPoint point, {double accuracy = 15}) => PhoneFix(
    point: point,
    accuracyMeters: accuracy,
    takenAtWallClock: downloadAt,
  );

  List<DownloadedDivesOfProfile> profileA(List<String> ids) => [
    (diverId: 'diver-a', diveIds: ids),
  ];

  test('links the nearest own site from the dive computer position', () async {
    log.dives['d1'] = dive('d1', exit: origin);

    final result = await log.assigner().assign(
      profileA(['d1']),
      newestDiveId: 'd1',
    );

    expect(result.linked, hasLength(1));
    final linked = result.linked.single;
    expect(linked.siteId, 'reef');
    expect(linked.siteName, 'Reef');
    expect(linked.distanceMeters, closeTo(40, 0.5));
    expect(linked.source, AutoSitePointSource.diveComputer);
    expect(log.dives['d1']!.site?.id, 'reef');
  });

  test('uses the phone position for a dive without computer GPS', () async {
    log.dives['d1'] = dive('d1');

    final result = await log
        .assigner(phoneFix: phoneAt(north(80)))
        .assign(profileA(['d1']), newestDiveId: 'd1');

    expect(result.linked.single.siteId, 'jetty');
    expect(result.linked.single.source, AutoSitePointSource.phone);
  });

  test('gives the phone position to the newest dive only', () async {
    // Two dives today, at two sites: the phone stands at the second.
    log.dives['first'] = dive('first', start: DateTime.utc(2026, 7, 1, 9));
    log.dives['second'] = dive('second', start: DateTime.utc(2026, 7, 1, 13));

    final result = await log
        .assigner(phoneFix: phoneAt(north(80)))
        .assign(profileA(['second', 'first']), newestDiveId: 'second');

    expect(result.linked.map((l) => l.diveId), ['second']);
    expect(result.linked.single.point, north(80));
    expect(log.dives['first']!.site, isNull);
    expect(result.phonePoints, isEmpty);
  });

  test('keeps the phone from an older dive when the newest was not '
      'written as new', () async {
    // The download's newest dive was merged into one already in the log,
    // so only the earlier dive, made at another site, is new.
    log.dives['first'] = dive('first');

    final result = await log
        .assigner(phoneFix: phoneAt(north(80)))
        .assign(profileA(['first']));

    expect(result.isEmpty, isTrue);
    expect(log.writes, isEmpty);
  });

  test('keeps a phone position for a site without coordinates', () async {
    log.dives['d1'] = dive(
      'd1',
      site: const DiveSite(id: 'placeholder', name: 'Somewhere'),
    );

    final result = await log
        .assigner(phoneFix: phoneAt(north(10)))
        .assign(profileA(['d1']), newestDiveId: 'd1');

    expect(result.linked, isEmpty);
    expect(result.phonePoints, {'d1': north(10)});
    expect(log.writes, isEmpty);
  });

  test(
    'ignores the phone position for an older dive in the same download',
    () async {
      log.dives['old'] = dive('old', start: DateTime.utc(2026, 6, 28, 10));

      final result = await log
          .assigner(phoneFix: phoneAt(origin))
          .assign(profileA(['old']), newestDiveId: 'old');

      expect(result.isEmpty, isTrue);
      expect(log.writes, isEmpty);
    },
  );

  test('ignores a phone position less accurate than the radius', () async {
    log.dives['d1'] = dive('d1');

    final result = await log
        .assigner(phoneFix: phoneAt(origin, accuracy: 250))
        .assign(profileA(['d1']), newestDiveId: 'd1');

    expect(result.isEmpty, isTrue);
  });

  test('keeps a phone position with no own site near for the review', () async {
    log.dives['d1'] = dive('d1');
    final far = north(5000);

    final result = await log
        .assigner(phoneFix: phoneAt(far))
        .assign(profileA(['d1']), newestDiveId: 'd1');

    expect(result.linked, isEmpty);
    expect(result.phonePoints, {'d1': far});
    expect(log.writes, isEmpty);
  });

  test('does not keep a dive computer position for the review', () async {
    log.dives['d1'] = dive('d1', exit: north(5000));

    final result = await log.assigner().assign(
      profileA(['d1']),
      newestDiveId: 'd1',
    );

    expect(result.isEmpty, isTrue);
  });

  test('never overwrites a site the dive already has', () async {
    log.dives['d1'] = dive(
      'd1',
      exit: origin,
      site: const DiveSite(id: 'planned', name: 'Planned'),
    );

    final result = await log.assigner().assign(
      profileA(['d1']),
      newestDiveId: 'd1',
    );

    expect(result.isEmpty, isTrue);
    expect(log.writes, isEmpty);
  });

  test('matches each profile against its own sites', () async {
    log.sitesByDiver['diver-b'] = [
      DiveSite(id: 'b-site', name: 'B site', location: north(10)),
    ];
    log.dives['a1'] = dive('a1', exit: origin);
    log.dives['b1'] = dive('b1', exit: origin);

    final result = await log.assigner().assign([
      (diverId: 'diver-a', diveIds: ['a1']),
      (diverId: 'diver-b', diveIds: ['b1']),
    ]);

    expect(
      {for (final l in result.linked) l.diveId: l.siteId},
      {'a1': 'reef', 'b1': 'b-site'},
    );
  });

  test('goes on with the other dives when one fails', () async {
    log.dives['ok'] = dive('ok', exit: origin);
    log.failDiveIds.add('broken');

    final result = await log.assigner().assign(profileA(['broken', 'ok']));

    expect(result.linked.map((l) => l.diveId), ['ok']);
  });

  test('returns nothing when the sites cannot be read', () async {
    log.dives['d1'] = dive('d1', exit: origin);
    log.failSitesWith = StateError('no sites');

    final result = await log.assigner().assign(
      profileA(['d1']),
      newestDiveId: 'd1',
    );

    expect(result.isEmpty, isTrue);
  });

  test('handles an empty download', () async {
    final result = await log.assigner().assign(profileA(const []));
    expect(result.isEmpty, isTrue);
  });

  group('undo', () {
    test('unlinks the dives it linked', () async {
      log.dives['d1'] = dive('d1', exit: origin);
      final assigner = log.assigner();
      final result = await assigner.assign(
        profileA(['d1']),
        newestDiveId: 'd1',
      );

      final unlinked = await assigner.undo(result.linked);

      expect(unlinked.map((e) => e.diveId), ['d1']);
      expect(log.dives['d1']!.site, isNull);
    });

    test('names the dives still on the site it chose', () async {
      for (final id in ['kept', 'moved', 'gone']) {
        log.dives[id] = dive(id, exit: origin);
      }
      final assigner = log.assigner();
      final result = await assigner.assign(profileA(['kept', 'moved', 'gone']));
      await log.setSite('moved', 'jetty', expectedSiteId: 'reef');
      log.dives.remove('gone');

      final still = await assigner.stillLinked(result.linked);

      expect(still.map((e) => e.diveId), ['kept']);
    });

    test('leaves a dive the diver relinked or deleted since', () async {
      log.dives['moved'] = dive('moved', exit: origin);
      log.dives['gone'] = dive('gone', exit: origin);
      final assigner = log.assigner();
      final result = await assigner.assign(profileA(['moved', 'gone']));
      await log.setSite('moved', 'jetty', expectedSiteId: 'reef');
      log.dives.remove('gone');
      log.writes.clear();

      final unlinked = await assigner.undo(result.linked);

      expect(unlinked, isEmpty);
      expect(log.writes, isEmpty);
      expect(log.dives['moved']!.site?.id, 'jetty');
    });
  });

  group('another writer that gets in first', () {
    const wreck = DiveSite(id: 'wreck', name: 'Wreck');

    test('keeps the site it gave the dive', () async {
      log.dives['d1'] = dive('d1', exit: origin);
      log.beforeWrite = () =>
          log.dives['d1'] = log.dives['d1']!.copyWith(site: wreck);

      final result = await log.assigner().assign(profileA(['d1']));

      expect(result.linked, isEmpty);
      expect(log.dives['d1']!.site?.id, 'wreck');
      expect(log.writes, isEmpty);
    });

    test('leaves the phone position for the review', () async {
      // The site it chose may have no coordinates; the review passes over
      // one that has.
      log.dives['d1'] = dive('d1');
      log.beforeWrite = () =>
          log.dives['d1'] = log.dives['d1']!.copyWith(site: wreck);

      final result = await log
          .assigner(phoneFix: phoneAt(north(80)))
          .assign(profileA(['d1']), newestDiveId: 'd1');

      expect(result.linked, isEmpty);
      expect(result.phonePoints, {'d1': north(80)});
    });

    test('keeps its site through an undo', () async {
      log.dives['d1'] = dive('d1', exit: origin);
      log.dives['d2'] = dive('d2', exit: origin);
      final assigner = log.assigner();
      final result = await assigner.assign(profileA(['d1', 'd2']));
      log.beforeWrite = () =>
          log.dives['d1'] = log.dives['d1']!.copyWith(site: wreck);

      final unlinked = await assigner.undo(result.linked);

      expect(unlinked.map((l) => l.diveId), ['d2']);
      expect(log.dives['d1']!.site?.id, 'wreck');
      expect(log.dives['d2']!.site, isNull);
    });
  });

  test('a failed site write leaves that dive and links the rest', () async {
    log.dives['a'] = dive('a', exit: origin);
    log.dives['b'] = dive('b', exit: origin);
    log.failWriteIds.add('a');

    final result = await log.assigner().assign([
      (diverId: 'diver-a', diveIds: ['a', 'b']),
    ]);

    expect([for (final l in result.linked) l.diveId], ['b']);
    expect(log.dives['a']!.site, isNull);
  });
}
