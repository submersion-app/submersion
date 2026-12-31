import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/services/sync/changeset_log/resumable_base_publish.dart';
import 'package:submersion/core/services/sync/changeset_log/sync_temp_dir.dart';

import 'private_system_temp.dart';
import 'sync_test_devices.dart';
import 'temp_dir.dart';

/// Every directory these tests write to or delete is under [machine], never
/// the temp directory this machine's processes really share.
void main() {
  /// Stands in for the temp directory all processes on a machine share.
  late Directory machine;

  setUp(() async {
    machine = await Directory.systemTemp.createTemp('machine_temp_');
    addTearDown(() => deleteTempDir(machine));
  });

  /// Runs [body] as a test process of its own on that machine.
  Future<T> inProcess<T>(PrivateSystemTemp temp, Future<T> Function() body) =>
      IOOverrides.runZoned(body, getSystemTempDirectory: () => temp.directory);

  test('a sync leaves alone the export another test process parked', () async {
    // Both processes call their device "a", on the same fake provider.
    final record = await inProcess(PrivateSystemTemp(() => machine), () async {
      final export = File(
        p.join((await resolveBasePublishDir()).path, 'ssv1_base_a.json'),
      );
      await export.writeAsString('{}');
      final record = ResumableBasePublish(
        providerId: 'fake',
        deviceId: 'a',
        seq: 1,
        dataPath: export.path,
        byteLength: await export.length(),
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
      await ResumableBasePublishStore().save(record);
      return record;
    });

    await inProcess(PrivateSystemTemp(() => machine), () async {
      final devices = SyncTestDevices()..open();
      await devices.use('a');
      await devices.insert('divers', {'id': 'diver'});
      await devices.sync();
    });

    expect(await File(record.dataPath).exists(), isTrue);
    expect(await File(record.sidecarPath).exists(), isTrue);
  });

  test('one process keeps one directory, inside the shared one', () {
    final temp = PrivateSystemTemp(() => machine);

    expect(p.dirname(temp.directory.path), machine.path);
    expect(temp.directory.path, temp.directory.path);
  });

  test('delete removes only the directory of its own process', () async {
    final temp = PrivateSystemTemp(() => machine);
    final own = temp.directory;
    final other = PrivateSystemTemp(() => machine).directory;

    await temp.delete();

    expect(await own.exists(), isFalse);
    expect(await other.exists(), isTrue);
    // Work a test left running may still ask for one.
    expect(await temp.directory.exists(), isTrue);
  });

  test('the harness gives this process a directory of its own', () async {
    final own = Directory.systemTemp.path;

    expect(p.basename(own), startsWith(PrivateSystemTemp.prefix));
    expect((await resolveSyncTempDir()).path, own);
    expect(p.dirname((await resolveBasePublishDir()).path), own);
  });
}
