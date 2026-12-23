import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/detected_gas_switches_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

const _left = DiveTank(
  id: 'left',
  volume: 12,
  role: TankRole.sidemountLeft,
  order: 0,
);
const _right = DiveTank(
  id: 'right',
  volume: 12,
  role: TankRole.sidemountRight,
  order: 1,
);

Dive _dive({DiveMode mode = DiveMode.oc}) => Dive(
  id: 'dive-1',
  dateTime: DateTime.utc(2026, 11, 1),
  diveMode: mode,
  tanks: const [_left, _right],
  profile: [
    for (var t = 0; t <= 2400; t += 60)
      DiveProfilePoint(timestamp: t, depth: 18),
  ],
);

/// The right cylinder breathed from the start to 10:00, the left after.
Map<String, List<TankPressurePoint>> _pressures() {
  List<TankPressurePoint> series(String id, bool Function(int t) on) {
    var bar = 200.0;
    return [
      for (var t = 0; t <= 2400; t += 2)
        TankPressurePoint(
          tankId: id,
          timestamp: t,
          pressure: t > 0 && on(t) ? bar -= 3.4 / 30 : bar,
        ),
    ];
  }

  return {
    'left': series('left', (t) => t > 600),
    'right': series('right', (t) => t <= 600),
  };
}

List<DiveProfilePoint> _points(int from, double depth) => [
  for (var t = from; t <= 2400; t += 60)
    DiveProfilePoint(timestamp: t, depth: depth),
];

DiveDataSource _source(String id, {required bool primary}) => DiveDataSource(
  id: id,
  diveId: 'dive-1',
  isPrimary: primary,
  importedAt: DateTime.utc(2026, 11, 1),
  createdAt: DateTime.utc(2026, 11, 1),
);

/// A Perdix (primary, from 0:00 at 18 m) merged with a Garmin switched on
/// [lead] seconds earlier that reads 21 m: [Dive.profile] interleaves both.
({Dive dive, List<DiveDataSource> sources, Map<String, SourceProfile> profiles})
_merged({required int lead}) {
  final perdix = _points(0, 18);
  final garmin = _points(-lead, 21);
  return (
    dive: _dive().copyWith(
      profile: [...perdix, ...garmin]
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp)),
    ),
    sources: [
      _source('perdix', primary: true),
      _source('garmin', primary: false),
    ],
    profiles: {
      'perdix': SourceProfile(
        sourceId: 'perdix',
        computerId: null,
        isEdited: false,
        points: perdix,
      ),
      'garmin': SourceProfile(
        sourceId: 'garmin',
        computerId: null,
        isEdited: false,
        points: garmin,
      ),
    },
  );
}

ProviderContainer _container(
  Dive? dive, {
  List<DiveDataSource> sources = const [],
  Map<String, SourceProfile> profiles = const {},
}) => ProviderContainer(
  overrides: [
    diveProvider('dive-1').overrideWith((ref) async => dive),
    diveDataSourcesProvider('dive-1').overrideWith((ref) async => sources),
    sourceProfilesProvider('dive-1').overrideWith((ref) async => profiles),
    tankPressuresProvider('dive-1').overrideWith((ref) async => _pressures()),
    ppO2MaxDecoProvider.overrideWithValue(1.6),
  ],
);

Future<T> _read<T>(ProviderContainer c, FutureProvider<T> provider) async {
  final sub = c.listen(provider.future, (_, _) {});
  addTearDown(sub.close);
  return sub.read();
}

void main() {
  test('lets go of a dive once nothing reads it', () async {
    final container = _container(_dive());
    addTearDown(container.dispose);
    final provider = detectedGasSwitchesProvider('dive-1');

    container.listen(provider, (_, _) {}).close();
    await container.pump();

    expect(container.exists(provider), isFalse);
  });

  test('gives the start and the switches the pressures show', () async {
    final container = _container(_dive());
    addTearDown(container.dispose);

    final detected = await _read(
      container,
      detectedGasSwitchesProvider('dive-1'),
    );

    expect(detected!.startingTankId, 'right');
    expect([for (final s in detected.addable) s.tankId], ['right', 'left']);
    expect(detected.addable.first.t, 0);
    expect(detected.addable.last.t, closeTo(600, 30));
  });

  test('no switch to a hose row (#5753)', () async {
    // The left cylinder made a surface supply hose keeps its series, but a
    // hose has no pressure to infer a switch from.
    final dive = _dive().copyWith(
      tanks: [
        _left.copyWith(role: TankRole.surfaceSupply),
        _right,
      ],
    );
    final container = _container(dive);
    addTearDown(container.dispose);

    final detected = await _read(
      container,
      detectedGasSwitchesProvider('dive-1'),
    );

    expect([
      for (final s in detected?.addable ?? const []) s.tankId,
    ], isNot(contains('left')));
  });

  group('a dive merged with a computer switched on first', () {
    // Issue #5500: the detector reads the primary computer's samples, as the
    // Data Quality scan does, not the merged profile that interleaves both
    // computers and begins before 0:00.
    for (final lead in [30, 90]) {
      test('starts at 0:00 with a lead of $lead s', () async {
        final merged = _merged(lead: lead);
        final container = _container(
          merged.dive,
          sources: merged.sources,
          profiles: merged.profiles,
        );
        addTearDown(container.dispose);

        final detected = await _read(
          container,
          detectedGasSwitchesProvider('dive-1'),
        );

        expect(
          [for (final s in detected!.addable) s.tankId],
          ['right', 'left'],
        );
        expect(detected.addable.first.t, 0);
        expect([for (final s in detected.addable) s.depth], everyElement(18));
      });
    }
  });

  test('a rebreather dive gives nothing', () async {
    final container = _container(_dive(mode: DiveMode.ccr));
    addTearDown(container.dispose);

    expect(
      await _read(container, detectedGasSwitchesProvider('dive-1')),
      isNull,
    );
  });

  test('a dive that is gone gives nothing', () async {
    final container = _container(null);
    addTearDown(container.dispose);

    expect(
      await _read(container, detectedGasSwitchesProvider('dive-1')),
      isNull,
    );
  });
}
