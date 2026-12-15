import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_console_connector.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_session.dart';
import 'package:submersion/features/seacraft_enc/presentation/enc_download_controller.dart';

import '../../nav_track/data/services/parsers/seacraft_enc_fixtures.dart';
import '../domain/fake_enc_console.dart';

Uint8List _bytes(int length, [int seed = 0]) =>
    Uint8List.fromList(List.generate(length, (i) => (i * 5 + seed) & 0xFF));

const _console = EncConsoleSighting(deviceId: 'dev', name: 'SEACRAFT-TEST');

void main() {
  final dat1 = _bytes(36 * 4);
  final loc1 = _bytes(16 * 3, 1);
  final t1 = _bytes(30, 2);
  final dat2 = _bytes(36 * 6, 3);

  Map<String, Uint8List> files() => {
    '001.DAT': dat1,
    '001.LOC': loc1,
    '001.T': t1,
    '002.DAT': dat2,
    '003.DAT': Uint8List(0),
    '003.LOC': loc1,
  };

  EncDownloadController controllerFor(
    FakeConnector connector, {
    Map<String, Set<int>> stored = const {},
  }) => EncDownloadController(
    connector: connector,
    storedPointCounts: () async => stored,
    sessionFor: (transport) => EncSession(
      transport,
      lineTimeout: const Duration(milliseconds: 200),
      settleDelay: Duration.zero,
    ),
  );

  test('reports Bluetooth that is off', () async {
    final controller = controllerFor(
      FakeConnector(FakeConnection({}), state: EncBluetoothState.off),
    );
    await controller.start();
    expect(controller.phase, EncDownloadPhase.bluetoothUnavailable);
    expect(controller.bluetooth, EncBluetoothState.off);
    controller.dispose();
  });

  test('lists the consoles it finds', () async {
    final connector = FakeConnector(FakeConnection(files()));
    final controller = controllerFor(connector);
    await controller.start();
    connector.sightings.add(_console);
    await Future<void>.delayed(Duration.zero);

    expect(controller.phase, EncDownloadPhase.scanning);
    expect(controller.consoles.single.name, 'SEACRAFT-TEST');
    controller.dispose();
  });

  test('a rescan starts only once the last scan has stopped', () async {
    final connector = FakeConnector(FakeConnection(files()));
    final controller = controllerFor(connector);
    await controller.start();
    final gate = Completer<void>();
    connector.stopGate = gate;

    // Two taps on Scan again while the radio is still stopping.
    final first = controller.rescan();
    final second = controller.rescan();
    await Future<void>.delayed(Duration.zero);
    expect(connector.activeScans, 1, reason: 'the first scan still stops');

    gate.complete();
    await first;
    await second;
    expect(connector.mostActiveScans, 1);
    expect(connector.activeScans, 1);
    expect(controller.phase, EncDownloadPhase.scanning);

    connector.sightings.add(_console);
    await Future<void>.delayed(Duration.zero);
    expect(controller.consoles.single.name, 'SEACRAFT-TEST');
    controller.dispose();
  });

  test('a scan stop that never answers holds up the next scan only so '
      'long', () async {
    final connector = FakeConnector(FakeConnection(files()));
    final controller = EncDownloadController(
      connector: connector,
      storedPointCounts: () async => const {},
      scanStopLimit: const Duration(milliseconds: 20),
    );
    await controller.start();
    connector.stopGate = Completer<void>();

    await controller.rescan().timeout(const Duration(seconds: 1));
    connector.sightings.add(_console);
    await Future<void>.delayed(Duration.zero);

    expect(controller.phase, EncDownloadPhase.scanning);
    expect(controller.consoles.single.name, 'SEACRAFT-TEST');
    connector.stopGate!.complete();
    controller.dispose();
  });

  test('lists the routes and preselects the new recordings', () async {
    final connector = FakeConnector(FakeConnection(files()));
    final controller = controllerFor(
      connector,
      stored: {
        'enc:002': {6},
      },
    );
    await controller.start();
    await controller.connect(_console);

    expect(controller.phase, EncDownloadPhase.connected);
    expect(controller.routes.map((r) => r.number), ['003', '002', '001']);
    expect(controller.selected, {'001'});
    expect(controller.isImported(controller.routes[1]), isTrue);
    controller.dispose();
  });

  test('cannot select a GPS-only route', () async {
    final controller = controllerFor(FakeConnector(FakeConnection(files())));
    await controller.start();
    await controller.connect(_console);

    controller.toggle('003');
    expect(controller.selected, {'001', '002'});
    controller.toggle('002');
    expect(controller.selected, {'001'});
    controller.dispose();
  });

  test('downloads the selection into byte-exact bundles', () async {
    final controller = controllerFor(FakeConnector(FakeConnection(files())));
    await controller.start();
    await controller.connect(_console);

    await controller.downloadSelected();

    final first = controller.downloadOf('001')!;
    expect(first.status, EncRouteStatus.ready);
    final bundle = readSeacraftEncBundle(first.bundle!);
    expect(bundle.dat, dat1);
    expect(bundle.loc, loc1);
    expect(bundle.settings, t1);
    expect(bundle.utcOffsetMinutes, isNull);
    expect(controller.downloadOf('002')!.status, EncRouteStatus.ready);
    expect(controller.selected, isEmpty);
    expect(controller.hasUnfinishedWork, isTrue);

    controller.markSaved('001');
    controller.markSaved('002');
    expect(controller.hasUnfinishedWork, isFalse);
    controller.dispose();
  });

  test('marks a failed route and goes on with the next', () async {
    final controller = controllerFor(
      FakeConnector(FakeConnection(files(), corruptBlock: 1)),
    );
    await controller.start();
    await controller.connect(_console);

    await controller.downloadSelected();

    expect(controller.downloadOf('001')!.status, EncRouteStatus.failed);
    expect(controller.downloadOf('002')!.status, EncRouteStatus.failed);
    controller.dispose();
  });

  test('a failed write on a dropped link reports the drop', () async {
    final connection = FakeConnection(files())..dropOnNextRead = true;
    final controller = controllerFor(FakeConnector(connection));
    await controller.start();
    await controller.connect(_console);

    await controller.downloadSelected();

    expect(controller.phase, EncDownloadPhase.disconnected);
    // The first route listed (002) is the one the drop hit; 001 goes back
    // to the selection.
    expect(controller.downloadOf('002')!.status, EncRouteStatus.failed);
    expect(controller.downloadOf('001'), isNull);
    controller.dispose();
  });

  test('another console does not inherit the downloads', () async {
    final connector = FakeConnector(FakeConnection(files()));
    final controller = controllerFor(connector);
    await controller.start();
    await controller.connect(_console);
    await controller.downloadSelected();
    expect(controller.downloadOf('001')!.status, EncRouteStatus.ready);

    await controller.rescan();
    connector.connection = FakeConnection(files());
    await controller.connect(
      const EncConsoleSighting(deviceId: 'other', name: 'SEACRAFT-OTHER'),
    );

    expect(controller.downloadOf('001'), isNull);
    expect(controller.selected, {'001', '002'});
    controller.dispose();
  });

  test('knows when another console would drop unreviewed routes', () async {
    final connector = FakeConnector(FakeConnection(files()));
    final controller = controllerFor(connector);
    const other = EncConsoleSighting(deviceId: 'other', name: 'SEACRAFT-B');
    await controller.start();
    expect(controller.wouldDropUnreviewed(other), isFalse);
    await controller.connect(_console);
    expect(controller.wouldDropUnreviewed(other), isFalse);

    await controller.downloadSelected();

    expect(controller.wouldDropUnreviewed(other), isTrue);
    expect(controller.wouldDropUnreviewed(_console), isFalse);
    await controller.markSaved('001');
    await controller.markSaved('002');
    expect(controller.wouldDropUnreviewed(other), isFalse);
    controller.dispose();
  });

  test(
    'the same console again does not offer a route it still holds',
    () async {
      final connector = FakeConnector(FakeConnection(files()));
      final controller = controllerFor(connector);
      await controller.start();
      await controller.connect(_console);
      await controller.downloadSelected();
      expect(controller.downloadOf('001')!.status, EncRouteStatus.ready);

      await controller.rescan();
      connector.connection = FakeConnection(files());
      await controller.connect(_console);

      // Downloaded, not yet reviewed: kept, and neither selected nor counted
      // on the Download button.
      expect(controller.downloadOf('001')!.status, EncRouteStatus.ready);
      expect(controller.downloadOf('002')!.status, EncRouteStatus.ready);
      expect(controller.selected, isEmpty);
      controller.dispose();
    },
  );

  test('a saved route shows as imported', () async {
    var stored = <String, Set<int>>{};
    final controller = EncDownloadController(
      connector: FakeConnector(FakeConnection(files())),
      storedPointCounts: () async => stored,
      sessionFor: (transport) => EncSession(
        transport,
        lineTimeout: const Duration(milliseconds: 200),
        settleDelay: Duration.zero,
      ),
    );
    await controller.start();
    await controller.connect(_console);
    await controller.downloadSelected();
    final route = controller.routes.firstWhere((r) => r.number == '001');
    expect(controller.isImported(route), isFalse);

    stored = {
      'enc:001': {4},
    };
    await controller.markSaved('001');

    expect(controller.downloadOf('001')!.status, EncRouteStatus.saved);
    expect(controller.isImported(route), isTrue);
    controller.dispose();
  });

  test('a second tap while connecting opens no second link', () async {
    final connector = FakeConnector(FakeConnection(files()));
    final controller = controllerFor(connector);
    await controller.start();

    await Future.wait([
      controller.connect(_console),
      controller.connect(_console),
    ]);

    expect(controller.phase, EncDownloadPhase.connected);
    // One session: one break and one listing, not two of each.
    expect(connector.connection.commands, ['@BRK#', '@LST DATA #']);
    controller.dispose();
  });

  test('reports a failed connection', () async {
    final connector = FakeConnector(FakeConnection(files()))
      ..failConnect = true;
    final controller = controllerFor(connector);
    await controller.start();
    await controller.connect(_console);

    expect(controller.phase, EncDownloadPhase.connectFailed);
    expect(controller.error, isNotNull);
    controller.dispose();
  });

  test('close stops the console and disconnects', () async {
    final connection = FakeConnection(files());
    final controller = controllerFor(FakeConnector(connection));
    await controller.start();
    await controller.connect(_console);

    await controller.close();

    expect(connection.commands.last, '@BRK#');
    expect(connection.closed, isTrue);
    controller.dispose();
  });

  test('stop ends the download and keeps the console', () async {
    final connection = FakeConnection(files());
    final controller = controllerFor(FakeConnector(connection));
    await controller.start();
    await controller.connect(_console);
    var stopped = false;
    controller.addListener(() {
      if (!stopped &&
          controller.downloadOf('002')?.status == EncRouteStatus.downloading &&
          controller.downloadOf('002')!.received > 0) {
        stopped = true;
        controller.stop();
      }
    });

    await controller.downloadSelected();

    expect(stopped, isTrue);
    expect(controller.isDownloading, isFalse);
    expect(controller.downloadOf('002'), isNull);
    expect(controller.downloadOf('001'), isNull);
    expect(controller.selected, {'001', '002'});
    expect(controller.phase, EncDownloadPhase.connected);
    expect(connection.closed, isFalse);

    // The session is not left cancelled: the next download runs.
    await controller.downloadSelected();
    expect(controller.downloadOf('001')!.status, EncRouteStatus.ready);
    expect(controller.downloadOf('002')!.status, EncRouteStatus.ready);
    controller.dispose();
  });

  test('selects all and none of the selectable routes', () async {
    final controller = controllerFor(
      FakeConnector(FakeConnection(files())),
      stored: {
        'enc:002': {6},
      },
    );
    await controller.start();
    await controller.connect(_console);
    expect(controller.selected, {'001'});
    expect(controller.allSelected, isFalse);

    controller.selectAll();
    expect(controller.selected, {'001', '002'});
    expect(controller.allSelected, isTrue);

    controller.selectNone();
    expect(controller.selected, isEmpty);
    controller.dispose();
  });

  test('downloads in the order the routes are listed', () async {
    final connection = FakeConnection(files());
    final controller = controllerFor(FakeConnector(connection));
    await controller.start();
    await controller.connect(_console);

    await controller.downloadSelected();

    final reads = connection.commands.where((c) => c.startsWith('@RD '));
    expect(reads, ['@RD 002#', '@RD 001#']);
    controller.dispose();
  });

  test('a downloaded route carries the time it was recorded', () async {
    final dat = encDat([
      for (var i = 0; i < 4; i++) EncRecordSpec(utcSeconds: 1700000000 + i),
    ]);
    final controller = controllerFor(
      FakeConnector(FakeConnection({'001.DAT': dat})),
    );
    await controller.start();
    await controller.connect(_console);

    await controller.downloadSelected();

    expect(
      controller.downloadOf('001')!.recordedAt,
      DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000, isUtc: true),
    );
    controller.dispose();
  });

  test('a failed route says why', () async {
    Future<EncFailure?> failureWith(FakeConnection connection) async {
      final controller = controllerFor(FakeConnector(connection));
      await controller.start();
      await controller.connect(_console);
      await controller.downloadSelected();
      final failure = controller.downloadOf('002')?.failure;
      controller.dispose();
      return failure;
    }

    expect(
      await failureWith(FakeConnection(files(), corruptBlock: 1)),
      EncFailure.damaged,
    );
    expect(
      await failureWith(FakeConnection(files(), silentAfterBlocks: 1)),
      EncFailure.noAnswer,
    );
    expect(
      await failureWith(FakeConnection(files())..dropOnNextRead = true),
      EncFailure.connectionLost,
    );
  });
}
