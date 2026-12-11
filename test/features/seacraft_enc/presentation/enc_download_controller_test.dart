import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_console_connector.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_session.dart';
import 'package:submersion/features/seacraft_enc/presentation/enc_download_controller.dart';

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
    expect(controller.downloadOf('001')!.status, EncRouteStatus.failed);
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
}
