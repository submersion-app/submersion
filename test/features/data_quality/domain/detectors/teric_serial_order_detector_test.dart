import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/data_quality/domain/detectors/quality_detector_registry.dart';
import 'package:submersion/features/data_quality/domain/detectors/teric_serial_order_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';

import '../../helpers/quality_test_helpers.dart';

domain.DiveTank _tank({
  required String id,
  String? serial,
  String? computerId,
  int order = 0,
}) => domain.DiveTank(
  id: id,
  gasMix: const domain.GasMix(o2: 21, he: 0),
  order: order,
  transmitterSerial: serial,
  computerId: computerId,
);

DiveDataSource _source({
  required String id,
  String? computerId,
  bool isPrimary = false,
}) => DiveDataSource(
  id: id,
  diveId: 'd1',
  computerId: computerId,
  isPrimary: isPrimary,
  importedAt: DateTime.utc(2026, 12, 1),
  createdAt: DateTime.utc(2026, 12, 1),
);

void main() {
  const det = TericSerialOrderDetector();

  test('is registered', () {
    expect(kQualityDetectors.map((d) => d.id), contains('teric_serial_order'));
  });

  test('flags the Teric tanks whose stored serial is reversed, with the '
      'serial each should carry', () {
    // A Teric (teric) and a Perdix 2 (perdix) consolidated on one dive, both
    // paired to the transmitter labelled 180777 (issue #5782).
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(id: 'p1', serial: '180777', computerId: 'perdix'),
          _tank(id: 't1', serial: '770718', computerId: 'teric', order: 1),
          _tank(id: 't2', serial: '830122', computerId: 'teric', order: 2),
        ],
      ),
      tericSerialCorrections: {
        'teric': {'770718': '180777', '830122': '220183'},
      },
    );

    final out = det.detect(ctx);

    expect(out, hasLength(1));
    final f = out.single;
    expect(f.severity, QualitySeverity.warning);
    expect(f.category, QualityCategory.tank);
    expect(f.computerId, 'teric');
    expect(f.params['tanks'], {'t1': '180777', 't2': '220183'});
    expect(f.params['serials'], {'770718': '180777', '830122': '220183'});
  });

  test('a serial the Teric stored right, or another computer stored, is '
      'left alone', () {
    // The Perdix's own 770718 is a different transmitter: only the Teric's
    // log says its 770718 is reversed.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [
          _tank(id: 'p1', serial: '770718', computerId: 'perdix'),
          _tank(id: 't1', serial: '180777', computerId: 'teric', order: 1),
        ],
      ),
      tericSerialCorrections: {
        'teric': {'770718': '180777'},
      },
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('a tank naming no computer is the primary source computer\'s', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [_tank(id: 't1', serial: ' 770718 ')],
      ),
      sources: [_source(id: 's1', computerId: 'teric', isPrimary: true)],
      tericSerialCorrections: {
        'teric': {'770718': '180777'},
      },
    );
    expect(det.detect(ctx).single.params['tanks'], {'t1': '180777'});
  });

  test('a source naming no computer covers a tank that names one', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [_tank(id: 't1', serial: '770718', computerId: 'teric')],
      ),
      tericSerialCorrections: {
        '': {'770718': '180777'},
      },
    );
    expect(det.detect(ctx).single.params['tanks'], {'t1': '180777'});
  });

  test('a tank already on the label serial still flags a registry that '
      'knows only the reversed one', () {
    // Re-parsed or downloaded after the fix: the tank says 180777, but the
    // diver set up the transmitter as 770718.
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [_tank(id: 't1', serial: '180777', computerId: 'teric')],
      ),
      knownTransmitterSerials: {'770718'},
      tericSerialCorrections: {
        'teric': {'770718': '180777'},
      },
    );

    final f = det.detect(ctx).single;
    expect(f.params['tanks'], isEmpty);
    expect(f.params['serials'], {'770718': '180777'});
  });

  test('a registry that knows the label serial needs nothing', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [_tank(id: 't1', serial: '180777', computerId: 'teric')],
      ),
      knownTransmitterSerials: {'770718', '180777'},
      tericSerialCorrections: {
        'teric': {'770718': '180777'},
      },
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('is silent without corrections', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [_tank(id: 't1', serial: '770718', computerId: 'teric')],
      ),
    );
    expect(det.detect(ctx), isEmpty);
  });

  test('the finding id is stable across rescans', () {
    final ctx = makeContext(
      dive: makeTestDive(
        tanks: [_tank(id: 't1', serial: '770718', computerId: 'teric')],
      ),
      tericSerialCorrections: {
        'teric': {'770718': '180777'},
      },
    );
    expect(det.detect(ctx).single.id, det.detect(ctx).single.id);
  });
}
