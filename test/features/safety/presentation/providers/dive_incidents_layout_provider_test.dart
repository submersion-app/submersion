import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/safety/presentation/providers/dive_incidents_layout_provider.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';

/// Raw settings in memory. A write waits on [gate] when one is set, so a
/// test can hold a save in flight.
class _MemorySettings extends AppSettingsRepository {
  final Map<String, String> values = {};
  Completer<void>? gate;

  @override
  Future<String?> getRawSetting(String key) async => values[key];

  @override
  Future<void> setRawSetting(String key, String value) async {
    await gate?.future;
    values[key] = value;
  }
}

void main() {
  const key = DiveIncidentsLayoutNotifier.settingKey;

  Future<(DiveIncidentsLayoutNotifier, _MemorySettings)> primed([
    String? stored,
  ]) async {
    final settings = _MemorySettings();
    if (stored != null) settings.values[key] = stored;
    final notifier = DiveIncidentsLayoutNotifier(settings);
    addTearDown(notifier.dispose);
    await pumpEventQueue();
    return (notifier, settings);
  }

  test('a layout another device stored shows on the next re-read', () async {
    final (notifier, settings) = await primed();
    expect(notifier.state, DiveIncidentsLayout.cards);

    settings.values[key] = DiveIncidentsLayout.bySeverity.name;
    await notifier.reload();

    expect(notifier.state, DiveIncidentsLayout.bySeverity);
  });

  test('a re-read during a save does not put the old layout back', () async {
    final (notifier, settings) = await primed(DiveIncidentsLayout.cards.name);
    settings.gate = Completer<void>();

    final save = notifier.setLayout(DiveIncidentsLayout.compact);
    await notifier.reload();
    expect(notifier.state, DiveIncidentsLayout.compact);

    settings.gate!.complete();
    await save;
    await notifier.reload();
    expect(notifier.state, DiveIncidentsLayout.compact);
    expect(settings.values[key], DiveIncidentsLayout.compact.name);
  });

  test('the layout chosen last is the one stored', () async {
    final (notifier, settings) = await primed();
    settings.gate = Completer<void>();

    final first = notifier.setLayout(DiveIncidentsLayout.compact);
    final second = notifier.setLayout(DiveIncidentsLayout.bySeverity);
    settings.gate!.complete();
    await Future.wait([first, second]);

    expect(settings.values[key], DiveIncidentsLayout.bySeverity.name);
    expect(notifier.state, DiveIncidentsLayout.bySeverity);
  });
}
