import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/safety/domain/entities/surface_status.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/safety/presentation/providers/no_fly_providers.dart';
import 'package:submersion/features/safety/presentation/providers/surface_status_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';

class _StubDiveRepository extends Fake implements DiveRepository {
  _StubDiveRepository(this.inputs);

  final List<NoFlyDiveInput> inputs;

  @override
  Stream<void> watchNoFlyInputChanges() => const Stream.empty();

  @override
  Future<List<NoFlyDiveInput>> getNoFlyDiveInputs({
    required DateTime since,
    String? diverId,
    DateTime? now,
  }) async => inputs;
}

class _FailedSettings extends MockSettingsNotifier {
  @override
  Future<void> get settingsLoaded async => throw StateError('no settings');
}

/// A dive in American Samoa (UTC-11), given by its true end. No phone reads
/// its digits as a later instant, whatever zone the suite runs in.
NoFlyDiveInput _dive(DateTime endUtc, {bool deco = false, DateTime? since}) =>
    NoFlyDiveInput(
      endTime: endUtc.subtract(const Duration(hours: 11)),
      hadDecoObligation: deco,
      latitude: -14.28,
      longitude: -170.70,
      inWaterSince: since?.subtract(const Duration(hours: 11)),
    );

void main() {
  final now = DateTime.utc(2026, 12, 24, 8);
  DateTime ago(int hours) => now.subtract(Duration(hours: hours));

  ProviderContainer containerWith(
    List<NoFlyDiveInput> dives, {
    String? diverId = 'diver-1',
    int divers = 1,
    MockSettingsNotifier Function()? settings,
  }) {
    final diver = MockCurrentDiverIdNotifier();
    if (diverId != null) diver.setCurrentDiver(diverId);
    final container = ProviderContainer(
      overrides: [
        diveRepositoryProvider.overrideWithValue(_StubDiveRepository(dives)),
        currentDiverIdProvider.overrideWith((ref) => diver),
        diverCountProvider.overrideWith((ref) async => divers),
        settingsProvider.overrideWith(
          (ref) => (settings ?? MockSettingsNotifier.new)(),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<SurfaceStatus?> read(ProviderContainer container) => withClock(
    Clock.fixed(now),
    () => container.read(surfaceStatusProvider.future),
  );

  test(
    'gives the last dive end and the same deadline as the no-fly page',
    () async {
      final container = containerWith([
        _dive(ago(9)),
        _dive(ago(3), deco: true),
      ]);

      final status = await read(container);
      final page = await withClock(
        Clock.fixed(now),
        () => container.read(noFlyStatusProvider.future),
      );

      expect(status!.lastDiveEnd, ago(3));
      expect(status.noFly!.until, page!.until);
      expect(status.noFly!.until, ago(3).add(const Duration(hours: 24)));
      expect(status.inWaterSince, isNull);
    },
  );

  test('knows the last dive by its end on the site clock', () async {
    // Kiritimati (UTC+14) reads no later than any phone.
    final digits = DateTime.utc(2026, 12, 23, 12);
    final onPhone = fromWallClockUtc(digits).toUtc();
    final container = containerWith([
      NoFlyDiveInput(
        endTime: digits,
        hadDecoObligation: true,
        latitude: 1.87,
        longitude: -157.43,
      ),
    ]);

    final status = await withClock(
      Clock.fixed(onPhone.add(const Duration(minutes: 5))),
      () => container.read(surfaceStatusProvider.future),
    );

    expect(status!.lastDiveEnd, onPhone);
    expect(status.lastDiveSiteEnd, DateTime.utc(2026, 12, 22, 22));
  });

  test('keeps the last dive end once the window is over', () async {
    final status = await read(containerWith([_dive(ago(20))]));

    expect(status!.noFly, isNull);
    expect(status.lastDiveEnd, ago(20));
    expect(status.phaseAt(now), SurfacePhase.clear);
  });

  test('a dive in progress is not the last dive', () async {
    final status = await read(
      containerWith([_dive(ago(5)), _dive(now, deco: true, since: ago(1))]),
    );

    expect(status!.inWaterSince, ago(1));
    expect(status.lastDiveEnd, ago(5));
    // Its deadline would move with the clock until the diver surfaces.
    expect(status.noFly, isNull);
  });

  test('counts a dive whose clock runs ahead, as the page does', () async {
    // A computer some minutes fast, or still on home time east of the site.
    final ahead = now.add(const Duration(hours: 6));
    final container = containerWith([_dive(ahead)]);

    final status = await read(container);
    final page = await withClock(
      Clock.fixed(now),
      () => container.read(noFlyStatusProvider.future),
    );

    expect(status!.lastDiveEnd, ahead);
    expect(status.noFly!.until, ahead.add(const Duration(hours: 12)));
    expect(status.noFly, page);
    expect(status.phaseAt(now), SurfacePhase.noFly);
  });

  test('ignores a dive no clock could date, and one past 48 h', () async {
    final status = await read(
      containerWith([
        _dive(now.add(const Duration(hours: 27))),
        _dive(ago(49)),
      ]),
    );

    expect(status, SurfaceStatus.empty);
  });

  test('is unknown while no diver is active yet', () async {
    expect(await read(containerWith([_dive(ago(1))], diverId: null)), isNull);
  });

  test('is empty when there is no diver at all', () async {
    expect(
      await read(containerWith([_dive(ago(1))], diverId: null, divers: 0)),
      SurfaceStatus.empty,
    );
  });

  test('is unknown when the settings failed to load', () async {
    // The preset then holds its default, which may be shorter than the
    // diver's own.
    expect(
      await read(containerWith([_dive(ago(1))], settings: _FailedSettings.new)),
      isNull,
    );
  });
}
