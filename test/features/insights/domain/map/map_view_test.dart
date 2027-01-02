import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/domain/map/map_view.dart';

void main() {
  final range = MapTimeRange(
    DateTime.utc(2019, 3, 1),
    DateTime.utc(2021, 12, 31),
  );
  final setup = MapViewSetup(
    layers: const {'sites', 'grid'},
    options: const {
      'grid': {'show': 'time'},
      'chambers': {'rings': false},
      'buddies': {'buddy': null},
    },
    time: range,
  );
  const camera = MapViewCamera(
    latitude: 12.1,
    longitude: -68.25,
    zoom: 9.5,
    rotation: -30,
  );

  group('a config', () {
    test('gives back the setup and the place it was written from', () {
      final read = decodeMapViewConfig(encodeMapViewConfig(setup, camera))!;
      expect(read.setup, setup);
      expect(read.camera, camera);
    });

    test('with no range and no place has neither', () {
      const plain = MapViewSetup(layers: {'sites'}, options: {});
      final read = decodeMapViewConfig(encodeMapViewConfig(plain, null))!;
      expect(read.setup, plain);
      expect(read.setup.time, isNull);
      expect(read.camera, isNull);
    });

    test('is JSON a diver\'s other devices can read: calendar days, and a '
        'version', () {
      final json = jsonDecode(encodeMapViewConfig(setup, camera)) as Map;
      expect(json['v'], 1);
      expect(json['time'], {'from': '2019-03-01', 'to': '2021-12-31'});
      expect(json['layers'], ['grid', 'sites']);
    });

    test('from a newer build is read for what this one knows', () {
      final read = decodeMapViewConfig(
        '{"v":9,"theme":{"x":1},"layers":["sites","hologram"],'
        '"options":{"sites":{"sizeBy":"time","glow":3}}}',
      )!;
      expect(read.setup.layers, {'sites', 'hologram'});
      expect(read.setup.options['sites'], {'sizeBy': 'time', 'glow': 3});
    });

    test('that is not an object is no view', () {
      for (final bad in ['', 'nonsense', '[]', '"x"', 'null', '3']) {
        expect(decodeMapViewConfig(bad), isNull, reason: bad);
      }
    });

    test('with parts of the wrong shape keeps the rest', () {
      final read = decodeMapViewConfig(
        '{"layers":["sites",3],"options":{"grid":"all","sites":{"a":1}},'
        '"time":{"from":"soon","to":"2021-12-31"},'
        '"camera":{"lat":120,"lon":0,"zoom":3}}',
      )!;
      expect(read.setup.layers, {'sites'});
      expect(read.setup.options, {
        'sites': {'a': 1},
      });
      expect(read.setup.time, isNull);
      expect(read.camera, isNull);
      expect(decodeMapViewConfig('{}')!.setup.layers, isEmpty);
    });

    test('with its dates the wrong way round has no range', () {
      final read = decodeMapViewConfig(
        '{"layers":[],"time":{"from":"2021-01-01","to":"2019-01-01"}}',
      )!;
      expect(read.setup.time, isNull);
    });
  });

  test('setups are equal whatever order they were put together in', () {
    final other = MapViewSetup(
      layers: const {'grid', 'sites'},
      options: const {
        'buddies': {'buddy': null},
        'chambers': {'rings': false},
        'grid': {'show': 'time'},
      },
      time: range,
    );
    expect(other, setup);
    expect(
      MapViewSetup(layers: setup.layers, options: setup.options),
      isNot(setup),
    );
  });

  test('a name must be there, fit, and be the only one', () {
    MapViewNameProblem? problem(String name) =>
        mapViewNameProblem(name, ['Reef', 'Red Sea wrecks']);
    expect(problem(''), MapViewNameProblem.needed);
    expect(problem('   '), MapViewNameProblem.needed);
    expect(problem('x' * kMapViewNameMax), isNull);
    expect(problem('x' * (kMapViewNameMax + 1)), MapViewNameProblem.tooLong);
    expect(problem('reef'), MapViewNameProblem.inUse);
    expect(problem(' Reef '), MapViewNameProblem.inUse);
    expect(problem('Reefs'), isNull);
  });
}
