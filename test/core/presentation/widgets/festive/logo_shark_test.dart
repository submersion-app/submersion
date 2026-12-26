import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/presentation/widgets/festive/logo_shark.dart';

void main() {
  const logo = Size.square(56);

  Path clip(double? time, [TextDirection direction = TextDirection.ltr]) =>
      SharkBiteClipper(
        time: ValueNotifier<double?>(time),
        direction: direction,
        distance: 1000,
      ).getClip(logo);

  /// The first time, from [from] on, at which [test] holds.
  double when(bool Function(SharkMoment) test, {double from = 0}) {
    for (var time = from; time < from + 3; time += 0.001) {
      if (test(SharkMoment.at(time, distance: 1000))) return time;
    }
    fail('never');
  }

  test('nothing may move: no shark, and the logo is whole', () {
    final moment = SharkMoment.at(null, distance: 1000);
    expect(moment.jaw, isNull);
    expect(moment.regrown, 1);
    expect(clip(null).getBounds(), Offset.zero & logo);
  });

  test('the shark waits, eats the logo, and the logo comes back', () {
    expect(SharkMoment.at(0, distance: 1000).jaw, isNull);
    expect(clip(0).getBounds(), Offset.zero & logo);

    final comes = when((m) => m.jaw != null);
    expect(clip(comes).getBounds(), Offset.zero & logo);

    final bites = when((m) => (m.jaw ?? -999) >= 0);
    expect(SharkMoment.at(bites, distance: 1000).gape, greaterThan(0.9));
    expect(clip(bites).contains(const Offset(10, 28)), isFalse);
    expect(clip(bites).contains(const Offset(50, 28)), isTrue);
    // Mirrored, it comes from the right.
    expect(
      clip(bites, TextDirection.rtl).contains(const Offset(10, 28)),
      isTrue,
    );
    expect(
      clip(bites, TextDirection.rtl).contains(const Offset(50, 28)),
      isFalse,
    );

    final eaten = when((m) => (m.jaw ?? -999) >= 30);
    expect(SharkMoment.at(eaten, distance: 1000).gape, 0);
    expect(clip(eaten).getBounds().isEmpty, isTrue);

    final gone = when((m) => m.jaw == null, from: eaten);
    expect(clip(gone).getBounds().isEmpty, isTrue);
    final back = when((m) => m.jaw == null && m.regrown == 1, from: gone);
    expect(clip(back).getBounds(), Offset.zero & logo);
    // And some time later it comes again.
    expect(when((m) => m.jaw != null, from: back), closeTo(comes + 3, 0.01));
  });

  test('it comes from far behind, growing, in front for the last third', () {
    for (final distance in [290.0, 350.0, 1600.0]) {
      var last = SharkMoment.at(0.3, distance: distance);
      expect(last.jaw, closeTo(-distance, 0.01));
      expect(last.nearness, 0);
      expect(last.inFront, isFalse);
      for (var time = 0.31; time < 0.79; time += 0.01) {
        final moment = SharkMoment.at(time, distance: distance);
        expect(moment.jaw, greaterThan(last.jaw!));
        expect(moment.nearness, greaterThanOrEqualTo(last.nearness));
        expect(moment.inFront, moment.jaw! >= -distance / 3);
        // It never stops growing before the bite.
        if (moment.jaw! < -distance * 0.06) {
          expect(moment.nearness, greaterThan(last.nearness));
        }
        expect(moment.clearness, moment.inFront ? 1 : lessThan(1));
        last = moment;
      }
      expect(last.nearness, 1);
      // The bite takes as long in every banner.
      expect(SharkMoment.at(0.7, distance: distance).jaw, closeTo(-110, 0.01));
    }
  });
}
