import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/domain/depth_lattice.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

LatLngBounds box(double s, double w, double n, double e) =>
    LatLngBounds(LatLng(s, w), LatLng(n, e));

/// Whether [p] lies inside one of [clips] (edges count).
bool covered(LatLng p, Iterable<LatLngBounds> clips) => clips.any(
  (c) =>
      p.latitude >= c.south - 1e-9 &&
      p.latitude <= c.north + 1e-9 &&
      p.longitude >= c.west - 1e-9 &&
      p.longitude <= c.east + 1e-9,
);

double overlapArea(LatLngBounds a, LatLngBounds b) {
  final w = math.min(a.east, b.east) - math.max(a.west, b.west);
  final h = math.min(a.north, b.north) - math.max(a.south, b.south);
  return (w > 1e-9 && h > 1e-9) ? w * h : 0;
}

void main() {
  // A phone-sized view of Key Largo at zoom 12.
  final keyLargo = box(24.95, -80.45, 25.15, -80.30);
  const keyLargoCenter = LatLng(25.05, -80.375);

  test('nothing below zoom 12', () {
    expect(
      depthSquaresForView(
        visible: keyLargo,
        center: keyLargoCenter,
        zoom: 11.9,
      ),
      isEmpty,
    );
  });

  test('caps a wide view at 16 squares, nearest the centre first', () {
    final wide = box(24.8, -80.8, 25.3, -79.9);
    const center = LatLng(25.05, -80.35);
    final squares = depthSquaresForView(
      visible: wide,
      center: center,
      zoom: 12,
    );
    expect(squares, hasLength(kDepthMaxSquares));
    const distance = Distance();
    final d = [for (final s in squares) distance(center, s.clip.center)];
    for (var i = 1; i < d.length; i++) {
      expect(d[i], greaterThanOrEqualTo(d[i - 1] - 1e-6));
    }
  });

  test('tiles cover the view and never overlap', () {
    final squares = depthSquaresForView(
      visible: keyLargo,
      center: keyLargoCenter,
      zoom: 13,
      maxSquares: 1000,
    );
    final clips = [for (final s in squares) s.clip];
    for (var lat = 24.95; lat <= 25.15; lat += 0.01) {
      for (var lon = -80.45; lon <= -80.30; lon += 0.01) {
        expect(covered(LatLng(lat, lon), clips), isTrue, reason: '$lat,$lon');
      }
    }
    for (var i = 0; i < clips.length; i++) {
      for (var j = i + 1; j < clips.length; j++) {
        expect(overlapArea(clips[i], clips[j]), 0);
      }
    }
  });

  test('each tile sits inside the 8 km square of its own cell', () {
    for (final s in depthSquaresForView(
      visible: keyLargo,
      center: keyLargoCenter,
      zoom: 13,
      maxSquares: 1000,
    )) {
      // The repository centres a square on its quantized cell's centre.
      final centerLat = s.cell.lat + BathymetryRepository.quantumDeg / 2;
      final centerLon = s.cell.lon + BathymetryRepository.quantumDeg / 2;
      const halfLat = 4000 / 111320;
      final halfLon = 4000 / (111320 * math.cos(centerLat * math.pi / 180));
      expect(s.clip.south, greaterThanOrEqualTo(centerLat - halfLat));
      expect(s.clip.north, lessThanOrEqualTo(centerLat + halfLat));
      expect(s.clip.west, greaterThanOrEqualTo(centerLon - halfLon));
      expect(s.clip.east, lessThanOrEqualTo(centerLon + halfLon));
    }
  });

  test('cells are the ones the repository keys by', () {
    for (final s in depthSquaresForView(
      visible: keyLargo,
      center: keyLargoCenter,
      zoom: 13,
    )) {
      final again = BathymetryRepository.quantize(
        GeoPoint(s.clip.center.latitude, s.clip.center.longitude),
      );
      expect(again, s.cell);
    }
  });

  test('overlapping views choose the same squares where they overlap', () {
    final a = depthSquaresForView(
      visible: box(25.00, -80.40, 25.10, -80.30),
      center: const LatLng(25.05, -80.35),
      zoom: 13,
      maxSquares: 1000,
    );
    final b = depthSquaresForView(
      visible: box(25.05, -80.35, 25.15, -80.25),
      center: const LatLng(25.10, -80.30),
      zoom: 13,
      maxSquares: 1000,
    );
    final shared = covered(const LatLng(25.075, -80.325), [
      for (final s in a) s.clip,
    ]);
    expect(shared, isTrue);
    final inA = a.firstWhere(
      (s) => covered(const LatLng(25.075, -80.325), [s.clip]),
    );
    final inB = b.firstWhere(
      (s) => covered(const LatLng(25.075, -80.325), [s.clip]),
    );
    expect(inA, inB);
  });

  test('high latitude widens the longitude step and still covers', () {
    final svalbard = box(78.0, 15.0, 78.1, 15.6);
    final squares = depthSquaresForView(
      visible: svalbard,
      center: const LatLng(78.05, 15.3),
      zoom: 12,
      maxSquares: 1000,
    );
    final widths = {for (final s in squares) s.clip.east - s.clip.west};
    expect(widths.every((w) => w > 0.06), isTrue);
    for (var lat = 78.0; lat <= 78.1; lat += 0.02) {
      for (var lon = 15.0; lon <= 15.6; lon += 0.05) {
        expect(
          covered(LatLng(lat, lon), [for (final s in squares) s.clip]),
          isTrue,
        );
      }
    }
  });

  test('a view across the antimeridian finds squares on both sides', () {
    // Fiji: a view from 179.9 E across to 179.9 W.
    final squares = depthSquaresForView(
      // As the camera reports it: east and west clamp at 180, the centre
      // and width carry the real extent.
      visible: LatLngBounds.worldSafe(
        north: -16.5,
        south: -16.6,
        longitudeCenter: 180,
        longitudeWidth: 0.2,
      ),
      center: const LatLng(-16.55, 180),
      zoom: 12,
      maxSquares: 1000,
    );
    expect(squares.any((s) => s.clip.east > 179.9), isTrue);
    expect(squares.any((s) => s.clip.west < -179.9), isTrue);
    for (final s in squares) {
      expect(s.clip.west, greaterThanOrEqualTo(-180));
      expect(s.clip.east, lessThanOrEqualTo(180));
      expect(s.cell.lon, greaterThanOrEqualTo(-180));
      expect(s.cell.lon, lessThan(180));
    }
  });

  group('region downloads', () {
    test('a small region keeps every square under it', () {
      final region = box(25.0, -80.4, 25.2, -80.2);
      final squares = depthSquaresForRegion(region);
      expect(squares.length, lessThan(kRegionDepthMaxSquares));
      expect(regionDepthIsPartial(region), isFalse);
      for (var lat = 25.0; lat <= 25.2; lat += 0.02) {
        for (var lon = -80.4; lon <= -80.2; lon += 0.02) {
          expect(
            covered(LatLng(lat, lon), [for (final s in squares) s.clip]),
            isTrue,
          );
        }
      }
    });

    test('an ocean-sized region is answered without walking it', () {
      // Most of the Pacific: millions of lattice squares.
      final region = box(-40.0, 150.0, 40.0, 179.0);
      final watch = Stopwatch()..start();
      final squares = depthSquaresForRegion(region);
      final count = regionDepthSquareCount(region);
      final partial = regionDepthIsPartial(region);
      watch.stop();
      expect(squares, hasLength(kRegionDepthMaxSquares));
      expect(count, kRegionDepthMaxSquares);
      expect(partial, isTrue);
      expect(covered(region.center, [for (final s in squares) s.clip]), isTrue);
      // The whole Pacific walked square by square took over 350 ms on a
      // desktop, seconds on a phone; the window around the centre takes a
      // few.
      expect(watch.elapsedMilliseconds, lessThan(50));
    });

    test('a region past 400 squares keeps the central 400', () {
      // About 300 by 300 km off Florida.
      final region = box(24.0, -82.0, 26.7, -79.0);
      final squares = depthSquaresForRegion(region);
      expect(squares, hasLength(kRegionDepthMaxSquares));
      expect(regionDepthIsPartial(region), isTrue);
      expect(covered(region.center, [for (final s in squares) s.clip]), isTrue);
    });

    test('a long narrow region saves every square the dialog counts', () {
      // About 400 km of coastline, 20 km wide: under 400 squares in all,
      // but far longer than the window around the centre.
      final region = box(23.0, -80.5, 26.6, -80.3);
      final count = regionDepthSquareCount(region);
      expect(count, lessThan(kRegionDepthMaxSquares));
      expect(regionDepthIsPartial(region), isFalse);
      final squares = depthSquaresForRegion(region);
      expect(squares, hasLength(count));
      for (var lat = 23.0; lat <= 26.6; lat += 0.05) {
        expect(
          covered(LatLng(lat, -80.4), [for (final s in squares) s.clip]),
          isTrue,
          reason: 'lat $lat',
        );
      }
    });

    test('a long narrow region past the cap saves the full 400', () {
      // About 2,000 km of narrow strip: more than 400 squares.
      final region = box(5.0, -80.5, 23.0, -80.3);
      expect(regionDepthIsPartial(region), isTrue);
      expect(depthSquaresForRegion(region), hasLength(kRegionDepthMaxSquares));
    });
  });
}
