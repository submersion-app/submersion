import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/presentation/widgets/festive/logo_snow.dart';
import 'package:submersion/core/presentation/widgets/ocean_clock.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_snowy_logo.dart';

void main() {
  test('nothing may move: no snow and no shaking', () {
    final moment = SnowMoment.at(null);
    expect(moment.depth, 0);
    expect(moment.angle, 0);
    expect(moment.fall, isNull);
  });

  test('snow settles until the logo shakes it off, over and over', () {
    var last = SnowMoment.at(0);
    expect(last.depth, 0);
    var time = 0.0;
    while (SnowMoment.at(time).fall == null) {
      final moment = SnowMoment.at(time);
      expect(moment.depth, greaterThanOrEqualTo(last.depth));
      last = moment;
      time += 0.01;
      expect(time, lessThan(10));
    }
    expect(last.depth, 1);
    // It is the shaking that throws it off.
    expect(last.angle, isNot(0));
    expect(SnowMoment.at(time).depth, 0);
    while (SnowMoment.at(time).depth == 0) {
      time += 0.01;
      expect(time, lessThan(10));
    }
    expect(SnowMoment.at(time).angle, 0);
  });

  testWidgets('the logo loses its snow when the motion stops', (tester) async {
    final time = ValueNotifier<double?>(2.5);
    addTearDown(time.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: OceanClock(
          time: time,
          child: const Center(
            child: HeroSnowyLogo(child: SizedBox.square(dimension: 56)),
          ),
        ),
      ),
    );
    double depth() =>
        (tester
                    .widget<CustomPaint>(
                      find.descendant(
                        of: find.byType(HeroSnowyLogo),
                        matching: find.byType(CustomPaint),
                      ),
                    )
                    .foregroundPainter!
                as LogoSnowPainter)
            .moment
            .depth;
    expect(depth(), greaterThan(0.5));
    // Through the shaking and the fall.
    for (var now = 2.5; now < 3.6; now += 0.02) {
      time.value = now;
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    time.value = 2.5;
    await tester.pump();
    expect(depth(), greaterThan(0.5));
    time.value = null;
    await tester.pump();
    expect(depth(), 0);
  });
}
