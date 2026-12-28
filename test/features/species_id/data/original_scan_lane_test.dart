import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/services/original_scan_lane.dart';
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';
import 'package:submersion/features/species_id/domain/entities/original_scan_state.dart';

import '../../../helpers/temp_dir.dart';
import '../../../helpers/wait_until.dart';
import 'media_identification_service_fixtures.dart';

/// What the lane told the scan service, in order.
class _Target implements OriginalScanTarget {
  final events = <String>[];
  final scans = <String, Completer<bool>>{};

  /// Whether every scan throws.
  var fails = false;

  /// Originals a scan the lane did not ask for reads.
  final scannedElsewhere = <String>{};

  @override
  bool scansOriginal(String mediaId) => scannedElsewhere.contains(mediaId);

  @override
  void awaitOriginal(String mediaId) => events.add('await $mediaId');

  @override
  void originalAbandoned(String mediaId) => events.add('abandon $mediaId');

  @override
  Future<bool> scan(
    MediaItem item, {
    GeoPoint? location,
    required bool again,
    required bool onScreen,
  }) {
    events.add(
      'scan ${item.id}${again ? ' again' : ''}'
      '${onScreen ? ' on screen' : ''}',
    );
    if (fails) throw StateError('no scan');
    return (scans[item.id] = Completer<bool>()).future;
  }
}

/// Originals download one at a time, outside the scan queue, and are then
/// handed to it (issue #6158).
void main() {
  late Directory dir;
  late _Target target;
  late ScanVideoDownloads downloads;
  late OriginalScanLane lane;
  late Map<String, StreamController<List<int>>> servers;
  late Set<String> hereAlready;

  /// Those whose file here cannot be looked at.
  late Set<String> unreadable;
  late Set<String> rows;
  late int generation;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('original_scan_lane_');
    target = _Target();
    servers = {};
    hereAlready = {};
    unreadable = {};
    rows = {'v1', 'v2', 'v3'};
    generation = 0;
    downloads = ScanVideoDownloads(root: () async => dir.path);
    lane = OriginalScanLane(
      target: target,
      downloads: downloads,
      isHere: (item) async => unreadable.contains(item.id)
          ? throw const FileSystemException('unreadable')
          : hereAlready.contains(item.id),
      open: (item) async => (
        bytes: (servers[item.id] = StreamController<List<int>>()).stream,
        length: 4,
        type: 'video/mp4',
      ),
      extensionOf: (_) => '.mp4',
      stillHere: (id) async => rows.contains(id),
      databaseGeneration: () => generation,
    );
  });
  tearDown(() async {
    lane.dispose();
    await downloads.dispose();
    await deleteTempDir(dir);
  });

  MediaItem video(String id) => photo(id, type: MediaType.video);

  /// Asks for [id] and waits until its server is asked.
  Future<void> downloading(String id, {bool again = false}) async {
    unawaited(lane.ask(video(id), again: again));
    await waitUntil(() async => servers.containsKey(id));
  }

  /// The rest of [id]'s file arrives, and its scan is asked for.
  Future<void> arrives(String id) async {
    servers[id]!.add([1, 2, 3, 4]);
    await servers[id]!.close();
    await waitUntil(() async => target.scans.containsKey(id));
  }

  List<String> files() => [
    for (final f in dir.listSync(recursive: true))
      if (f is File) p.basename(f.path),
  ];

  test('an original is downloaded, then scanned', () async {
    await downloading('v1', again: true);
    expect(lane.state['v1'], isA<OriginalScanDownloading>());
    servers['v1']!.add([1, 2]);
    await waitUntil(
      () async => switch (lane.state['v1']) {
        OriginalScanDownloading(:final progress?) => progress == 0.5,
        _ => false,
      },
    );
    servers['v1']!.add([3, 4]);
    await servers['v1']!.close();
    await waitUntil(() async => target.scans.containsKey('v1'));
    expect(target.events, ['await v1', 'scan v1 again']);
    expect(lane.state, isEmpty);
  });

  test('is scanned as on screen when the diver is looking at it by '
      'then', () async {
    await downloading('v1');
    unawaited(lane.ask(video('v2'), again: false));
    lane.shown('v1');
    await arrives('v1');
    expect(target.events, contains('scan v1 on screen'));
    lane.shown('v2');
    lane.hidden('v2');
    await waitUntil(() async => servers.containsKey('v2'));
    await arrives('v2');
    expect(target.events, contains('scan v2'));
  });

  test('stays on screen until every viewer that shows it is gone', () async {
    lane
      ..shown('v1')
      ..shown('v1')
      ..hidden('v1');
    await downloading('v1');
    await arrives('v1');
    expect(target.events, contains('scan v1 on screen'));
  });

  test('scans that throw are over: the next originals still have their '
      'turn', () async {
    target.fails = true;
    hereAlready.addAll(rows);
    for (final id in ['v1', 'v2', 'v3']) {
      await lane
          .ask(video(id), again: false)
          .timeout(const Duration(seconds: 5));
    }
    expect(target.events, contains('scan v3'));
    expect(lane.state, isEmpty);
  });

  test('one downloads at a time, in the order asked for', () async {
    await downloading('v1');
    unawaited(lane.ask(video('v2'), again: false));
    await pumpEventQueue();
    expect(lane.state['v2'], isA<OriginalScanQueued>());
    expect(servers.keys, ['v1']);
    await arrives('v1');
    await waitUntil(() async => servers.containsKey('v2'));
    expect(lane.state['v2'], isA<OriginalScanDownloading>());
  });

  test('two wait for their scans at most, and neither file goes to make '
      'room', () async {
    await downloading('v1');
    await arrives('v1');
    await downloading('v2');
    await arrives('v2');
    unawaited(lane.ask(video('v3'), again: false));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(lane.state['v3'], isA<OriginalScanQueued>());
    expect(servers.keys, ['v1', 'v2']);
    expect(files(), hasLength(2));

    target.scans['v1']!.complete(true);
    await waitUntil(() async => servers.containsKey('v3'));
    // Scanned, and a newer one is here.
    await waitUntil(() async => files().where((f) => f.contains('v1')).isEmpty);
    expect(downloads.originalPathOf('v2'), isNotNull);
  });

  test('the smaller copy a scan is still downloading is given up, so that '
      'scan holds up no other', () async {
    final smaller = StreamController<List<int>>();
    addTearDown(smaller.close);
    var asked = false;
    final read = downloads.readerFor('v1', () async {
      asked = true;
      return (bytes: smaller.stream, length: 4, type: 'video/mp4');
    })((path) async => path);
    await waitUntil(() async => asked);

    await downloading('v1');
    expect(await read.timeout(const Duration(seconds: 5)), isNull);
    expect(downloads.failedLast('v1'), isFalse);

    await arrives('v1');
    expect(downloads.originalPathOf('v1'), isNotNull);
  });

  test('one whose scan was taken up again without the lane stays while it '
      'is read', () async {
    await downloading('v1');
    await arrives('v1');
    // Cut short: over for the lane, then taken up from the viewer.
    target.scans['v1']!.complete(true);
    await pumpEventQueue();
    target.scannedElsewhere.add('v1');

    await downloading('v2');
    await arrives('v2');
    expect(files(), hasLength(2));

    target.scannedElsewhere.clear();
    target.scans['v2']!.complete(true);
    await waitUntil(() async => files().where((f) => f.contains('v1')).isEmpty);
    expect(downloads.originalPathOf('v2'), isNotNull);
  });

  test('one already on this device is not downloaded', () async {
    hereAlready.add('v1');
    unawaited(lane.ask(video('v1'), again: false));
    await waitUntil(() async => target.scans.containsKey('v1'));
    expect(servers, isEmpty);
  });

  test('asking again while it is on its way changes nothing, and both are '
      'answered once it is scanned', () async {
    var answered = 0;
    unawaited(lane.ask(video('v1'), again: false).then((_) => answered++));
    unawaited(lane.ask(video('v1'), again: false).then((_) => answered++));
    await waitUntil(() async => servers.containsKey('v1'));
    await arrives('v1');
    expect(target.events, ['await v1', 'scan v1']);
    expect(answered, 0);
    target.scans['v1']!.complete(true);
    await waitUntil(() async => answered == 2);
  });

  group('a download that fails', () {
    Future<void> fails() async {
      await downloading('v1');
      servers['v1']!.addError(
        const FileSystemException('No space left on device'),
      );
      await waitUntil(() async => lane.state['v1'] is OriginalScanFailed);
    }

    test('is said, leaves no file, and scans nothing', () async {
      await fails();
      await waitUntil(() async => files().isEmpty);
      expect(target.events, ['await v1', 'abandon v1']);
    });

    test('does not hold up the next', () async {
      unawaited(lane.ask(video('v1'), again: false));
      unawaited(lane.ask(video('v2'), again: false));
      await waitUntil(() async => servers.containsKey('v1'));
      servers['v1']!.addError(const SocketException('gone'));
      await waitUntil(() async => servers.containsKey('v2'));
      expect(lane.state['v1'], isA<OriginalScanFailed>());
    });

    test('is said too when what is here cannot be looked at', () async {
      unreadable.add('v1');
      await lane.ask(video('v1'), again: false);
      expect(lane.state['v1'], isA<OriginalScanFailed>());
      expect(target.events, ['await v1', 'abandon v1']);
      await downloading('v2');
    });

    test('is forgotten once asked for again, or dismissed', () async {
      await fails();
      servers.clear();
      await downloading('v1');
      expect(lane.state['v1'], isA<OriginalScanDownloading>());
      servers['v1']!.addError(const SocketException('gone'));
      await waitUntil(() async => lane.state['v1'] is OriginalScanFailed);
      lane.stop('v1');
      expect(lane.state, isEmpty);
    });
  });

  group('one this device cannot read', () {
    Future<void> unreadable() async {
      await downloading('v1');
      await arrives('v1');
      target.scans['v1']!.complete(false);
      await pumpEventQueue();
    }

    test('is said, as no failed download', () async {
      await unreadable();
      expect(
        lane.state['v1'],
        isA<OriginalScanFailed>().having(
          (s) => s.unreadable,
          'unreadable',
          true,
        ),
      );
      lane.stop('v1');
      expect(lane.state, isEmpty);
    });

    test('is not said of a video asked for again meanwhile', () async {
      await downloading('v1');
      await arrives('v1');
      unawaited(lane.ask(video('v1'), again: true));
      target.scans['v1']!.complete(false);
      await pumpEventQueue();
      expect(lane.state['v1'], isNot(isA<OriginalScanFailed>()));
    });

    test('nor in another logbook', () async {
      await downloading('v1');
      await arrives('v1');
      generation++;
      target.scans['v1']!.complete(false);
      await pumpEventQueue();
      expect(lane.state, isEmpty);
    });
  });

  group('stopping', () {
    test('while it downloads removes the partial file', () async {
      await downloading('v1');
      servers['v1']!.add([1, 2]);
      await waitUntil(() async => files().isNotEmpty);
      lane.stop('v1');
      expect(lane.state, isEmpty);
      await waitUntil(() async => files().isEmpty);
      expect(target.events, ['await v1', 'abandon v1']);
    });

    test('before it began takes it out of the line', () async {
      await downloading('v1');
      unawaited(lane.ask(video('v2'), again: false));
      lane.stop('v2');
      await arrives('v1');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(servers.keys, ['v1']);
      expect(target.events, ['await v1', 'await v2', 'abandon v2', 'scan v1']);
    });

    test('and asking again at once downloads it again', () async {
      await downloading('v1');
      lane.stop('v1');
      servers.clear();
      await downloading('v1');
      await arrives('v1');
      expect(target.scans, contains('v1'));
      expect(target.events.where((e) => e.startsWith('scan')), hasLength(1));
    });
  });

  group('what changed meanwhile', () {
    test('another logbook: its videos are not scanned, and the file '
        'goes', () async {
      await downloading('v1');
      generation++;
      servers['v1']!.add([1, 2, 3, 4]);
      await servers['v1']!.close();
      await waitUntil(() async => lane.state.isEmpty && files().isEmpty);
      expect(target.scans, isEmpty);
    });

    test('a video deleted while it downloads ends the download', () async {
      await downloading('v1');
      servers['v1']!.add([1, 2]);
      rows.remove('v1');
      await lane.recheck();
      expect(lane.state, isEmpty);
      await waitUntil(() async => files().isEmpty);
      expect(target.scans, isEmpty);
    });

    test('one waiting its turn in another logbook goes too', () async {
      await downloading('v1');
      unawaited(lane.ask(video('v2'), again: false));
      generation++;
      await lane.recheck();
      expect(lane.state, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(servers.keys, ['v1']);
    });
  });
}
