import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/presentation/widgets/festive/logo_rocket.dart';
import 'package:submersion/core/presentation/widgets/ocean_clock.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_logo_rocket.dart';

void main() {
  String stage(double time) {
    final moment = RocketMoment.at(time);
    if (moment.flight != null) return 'flight';
    if (moment.stuck != null) return 'stuck';
    if (moment.blast != null) return 'blast';
    return moment.back < 1 ? 'back' : 'whole';
  }

  test('nothing may move: no rocket, and the logo is whole', () {
    final moment = RocketMoment.at(null);
    expect(moment.flight ?? moment.stuck ?? moment.blast, isNull);
    expect(moment.scale, 1);
    expect(moment.angle, 0);
  });

  test('the rocket flies, sticks and bursts the logo, which comes back', () {
    final stages = <String>[];
    for (var time = 0.0; time < 6; time += 0.005) {
      final now = stage(time);
      if (stages.isEmpty || stages.last != now) stages.add(now);
      final moment = RocketMoment.at(time);
      if (now == 'blast') expect(moment.scale, 0);
      if (now == 'whole') expect(moment.scale, closeTo(1, 0.001));
    }
    const round = ['whole', 'flight', 'stuck', 'blast', 'back'];
    expect(stages, [...round, ...round, 'whole']);
  });

  for (final direction in TextDirection.values) {
    testWidgets('the pieces leave the banner ($direction)', (tester) async {
      final time = ValueNotifier<double?>(0);
      addTearDown(time.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: OceanClock(
              time: time,
              child: const Align(
                alignment: AlignmentDirectional.topEnd,
                child: ClipRect(
                  child: HeroLogoRocket(
                    enabled: true,
                    logoInset: 28,
                    child: HeroBlastLogo(
                      image: AssetImage('assets/icon/icon.png'),
                      size: 56,
                      child: SizedBox.square(dimension: 56),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final pieces = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is LogoBlastPainter,
      );
      expect(pieces, findsOneWidget);
      // Built in the banner, but not drawn inside its clip.
      final clip = tester.renderObject(
        find
            .ancestor(
              of: find.byType(HeroLogoRocket),
              matching: find.byType(ClipRect),
            )
            .first,
      );
      for (
        RenderObject? above = tester.renderObject(pieces);
        above != null;
        above = above.parent
      ) {
        expect(above, isNot(same(clip)));
      }
      // They start from where the logo is.
      expect(tester.getSize(pieces), const Size.square(56));
      for (var now = 0.4; now < 1.1; now += 0.02) {
        time.value = now;
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'at $now');
      }
      time.value = null;
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }
}
