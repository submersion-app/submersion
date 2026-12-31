import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';
import 'package:submersion/core/services/export/uddf/uddf_tank_ref_router.dart';

/// Shearwater Cloud's `<tankdata>` carry no id, so a sample's
/// `<tankpressure ref="T2">` has to be tied to its cylinder some other way
/// (issue #4347).
void main() {
  List<Map<String, dynamic>> tanks(List<double> starts) => [
    for (final s in starts) <String, dynamic>{'startPressure': s},
  ];

  test('ties each ref to the cylinder whose begin pressure equals its first '
      'reading', () {
    final list = tanks([132.93, 147.27]);
    final router = UddfTankRefRouter(list);

    expect(router.indexFor('T3', 147.27), 1);
    expect(router.indexFor('T2', 132.93), 0);
    router.writeSlots();

    expect(list[0][kUddfSourceSlotKey], 2);
    expect(list[1][kUddfSourceSlotKey], 3);
  });

  test('a repeated ref returns the index it was first given', () {
    final router = UddfTankRefRouter(tanks([132.93, 147.27]));

    final first = router.indexFor('T2', 147.27);

    expect(router.indexFor('T2', 100.0), first);
  });

  test('an ambiguous pressure gives no slot and falls back to first-seen '
      'order', () {
    final list = tanks([200.0, 200.0]);
    final router = UddfTankRefRouter(list);

    expect(router.indexFor('T2', 200.0), 0);
    expect(router.indexFor('T1', 200.0), 1);
    router.writeSlots();

    expect(list[0].containsKey(kUddfSourceSlotKey), isFalse);
    expect(list[1].containsKey(kUddfSourceSlotKey), isFalse);
  });

  test('a ref that names no T slot routes but records no slot', () {
    final list = tanks([132.93, 147.27]);
    final router = UddfTankRefRouter(list);

    expect(router.indexFor('tank_a', 147.27), 1);
    router.writeSlots();

    expect(list[1].containsKey(kUddfSourceSlotKey), isFalse);
  });

  test('slot refs are read case-insensitively and trimmed', () {
    final list = tanks([132.93]);
    final router = UddfTankRefRouter(list);

    router.indexFor(' t4 ', 132.93);
    router.writeSlots();

    expect(list[0][kUddfSourceSlotKey], 4);
  });

  test('more refs than cylinders returns null for the extra ref', () {
    final router = UddfTankRefRouter(tanks([132.93]));

    expect(router.indexFor('T1', 132.93), 0);
    expect(router.indexFor('T2', 147.27), isNull);
  });

  test('a cylinder with a UDDF id is never a fallback target', () {
    final list = [
      <String, dynamic>{'startPressure': 147.27, 'uddfTankId': 'tank_a'},
      <String, dynamic>{'startPressure': 132.93},
    ];
    final router = UddfTankRefRouter(list);

    expect(router.indexFor('T1', 147.27), 1);
    router.writeSlots();

    expect(list[0].containsKey(kUddfSourceSlotKey), isFalse);
    expect(list[1].containsKey(kUddfSourceSlotKey), isFalse);
  });

  test('a ref spelled differently later is still the same ref', () {
    final router = UddfTankRefRouter(tanks([132.93, 147.27]));

    final first = router.indexFor('T2', 132.93);

    expect(router.indexFor(' t2 ', 120.0), first);
    expect(router.indexFor('T3', 147.27), 1);
  });

  test('a slot outside T1 to T99 routes but records no slot', () {
    final list = tanks([110.0, 120.0, 130.0]);
    final router = UddfTankRefRouter(list);

    expect(router.indexFor('T0', 110.0), 0);
    expect(router.indexFor('T100', 120.0), 1);
    // Too many digits for an int: must not throw.
    expect(router.indexFor('T99999999999999999999', 130.0), 2);
    router.writeSlots();

    for (final tank in list) {
      expect(tank.containsKey(kUddfSourceSlotKey), isFalse);
    }
  });

  test('a zero first reading is no evidence and records no slot', () {
    // T1 unused (0 bar); T2's transmitter reads 0 before it links.
    final list = tanks([0.0, 200.0]);
    final router = UddfTankRefRouter(list);

    router.indexFor('T2', 0.0);
    router.writeSlots();

    expect(list[0].containsKey(kUddfSourceSlotKey), isFalse);
    expect(list[1].containsKey(kUddfSourceSlotKey), isFalse);
  });

  group('routing every ref up front (#5500)', () {
    test('ties each ref by pressure before any falls back to order', () {
      final list = tanks([207.25648, 200.9133]);
      final router = UddfTankRefRouter(list)
        // T3 is seen first and was routed to cylinder 0 by order.
        ..routeAll({'T3': 200.9133, 'T2': 207.25648});

      expect(router.indexFor('T3', 564.54292), 1);
      expect(router.indexFor('T2', 207.25648), 0);
      router.writeSlots();
      expect(list.map((t) => t[kUddfSourceSlotKey]), [2, 3]);
    });

    test('a ref with no plausible reading takes what pressure leaves', () {
      final list = tanks([207.25648, 200.9133]);
      final router = UddfTankRefRouter(list)
        ..routeAll({'T3': null, 'T2': 207.25648});

      expect(router.indexFor('T3', 564.54292), 1);
      expect(router.indexFor('T2', 207.25648), 0);
      router.writeSlots();
      expect(list[1].containsKey(kUddfSourceSlotKey), isFalse);
    });

    test('refs beyond the cylinders stay unrouted', () {
      final router = UddfTankRefRouter(tanks([207.25648]))
        ..routeAll({'T2': 207.25648, 'T3': 200.0});

      expect(router.indexFor('T3', 200.0), isNull);
    });
  });

  group('uddfFirstPlausibleReadings', () {
    Iterable<XmlElement> waypoints(String samples) => XmlDocument.parse(
      '<samples>$samples</samples>',
    ).rootElement.findElements('waypoint');

    test('skips the no-reading value and zero, keeping first-seen order', () {
      final readings = uddfFirstPlausibleReadings(
        waypoints('''
<waypoint><tankpressure ref="T3">56454292</tankpressure></waypoint>
<waypoint><tankpressure ref="T2">0</tankpressure>
  <tankpressure ref="T3">20091330</tankpressure></waypoint>
<waypoint><tankpressure ref="T2">20725648</tankpressure>
  <tankpressure ref="T3">19000000</tankpressure></waypoint>
'''),
        skip: (_) => false,
      );

      expect(readings.keys, ['T3', 'T2']);
      expect(readings['T3'], closeTo(200.9133, 1e-9));
      expect(readings['T2'], closeTo(207.25648, 1e-9));
    });

    test('a ref with no plausible reading maps to null', () {
      final readings = uddfFirstPlausibleReadings(
        waypoints(
          '<waypoint><tankpressure ref="T4">56454292</tankpressure></waypoint>',
        ),
        skip: (_) => false,
      );

      expect(readings, {'T4': null});
    });

    test('leaves out refs tied by a tank id', () {
      final readings = uddfFirstPlausibleReadings(
        waypoints(
          '<waypoint><tankpressure ref="tank1">20000000</tankpressure>'
          '<tankpressure ref="T2">21000000</tankpressure></waypoint>',
        ),
        skip: (ref) => ref == 'tank1',
      );

      expect(readings.keys, ['T2']);
    });
  });
}
