import 'package:auto_updater/auto_updater.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/auto_update/data/services/sparkle_status_listener.dart';
import 'package:submersion/features/auto_update/data/services/sparkle_update_service.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';

/// Stands in for the auto_updater plugin, which tests cannot reach.
class _FakeEventSource implements UpdaterEventSource {
  final listeners = <UpdaterListener>[];

  @override
  void addListener(UpdaterListener listener) => listeners.add(listener);

  @override
  void removeListener(UpdaterListener listener) => listeners.remove(listener);
}

void main() {
  late _FakeEventSource events;
  late SparkleUpdateService service;

  setUp(() {
    events = _FakeEventSource();
    service = SparkleUpdateService(
      feedUrl: 'https://example.invalid/appcast.xml',
      events: events,
    );
  });

  test('registers with the plugin only once someone listens', () async {
    expect(events.listeners, isEmpty);

    final sub = service.statusChanges.listen((_) {});
    expect(events.listeners, hasLength(1));

    await sub.cancel();
    expect(events.listeners, isEmpty);
  });

  test('passes the plugin events on as statuses', () async {
    final statuses = <UpdateStatus>[];
    final sub = service.statusChanges.listen(statuses.add);

    events.listeners.single.onUpdaterUpdateAvailable(
      const AppcastItem(displayVersionString: '1.8.9'),
    );
    events.listeners.single.onUpdaterUpdateNotAvailable(null);
    await pumpEventQueue();

    expect(statuses, [
      const UpdateAvailable(version: '1.8.9'),
      const UpToDate(),
    ]);
    await sub.cancel();
  });

  test('dispose leaves the plugin with no listener', () {
    service.statusChanges.listen((_) {});

    service.dispose();

    expect(events.listeners, isEmpty);
  });
}
