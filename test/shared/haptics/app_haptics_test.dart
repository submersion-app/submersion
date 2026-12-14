import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/shared/haptics/app_haptics.dart';

import '../../support/haptics_recorder.dart';

void main() {
  /// Pumps [scopeEnabled] (no scope when null) and returns the haptics the
  /// child's context resolves to.
  Future<AppHaptics> hapticsUnder(
    WidgetTester tester, {
    bool? scopeEnabled,
  }) async {
    late AppHaptics haptics;
    final probe = Builder(
      builder: (context) {
        haptics = AppHaptics.of(context);
        return const SizedBox();
      },
    );
    await tester.pumpWidget(
      scopeEnabled == null
          ? probe
          : HapticsScope(enabled: scopeEnabled, child: probe),
    );
    return haptics;
  }

  group('AppHaptics', () {
    testWidgets('each intent asks for its feedback', (tester) async {
      final recorded = recordHaptics();
      final haptics = await hapticsUnder(tester, scopeEnabled: true);

      haptics.selection();
      haptics.pulse();
      haptics.detent();
      haptics.confirm();
      haptics.warning();
      await tester.pump();

      expect(recorded, [
        Haptic.selection,
        Haptic.light,
        Haptic.vibrate,
        Haptic.medium,
        Haptic.heavy,
      ]);
    });

    testWidgets('a detent is a heavy impact on iOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final recorded = recordHaptics();
      final haptics = await hapticsUnder(tester, scopeEnabled: true);

      haptics.detent();
      await tester.pump();

      expect(recorded, [Haptic.heavy]);
      // The binding checks the override before tear-downs run.
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('success taps twice, the second after a beat', (tester) async {
      final recorded = recordHaptics();
      final haptics = await hapticsUnder(tester, scopeEnabled: true);

      haptics.success();
      await tester.pump();
      expect(recorded, [Haptic.light]);

      await tester.pump(AppHaptics.successGap);
      expect(recorded, [Haptic.light, Haptic.light]);
    });

    testWidgets('a pull to refresh confirms, then refreshes', (tester) async {
      final recorded = recordHaptics();
      var refreshed = 0;
      await tester.pumpWidget(
        withHaptics(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: RefreshIndicator(
                  onRefresh: AppHaptics.of(context).refreshing(() async {
                    refreshed++;
                  }),
                  child: ListView(children: const [SizedBox(height: 2000)]),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(refreshed, 1);
      expect(recorded, [Haptic.medium]);
    });

    testWidgets('a reorder confirms the lift and ticks the drop', (
      tester,
    ) async {
      final recorded = recordHaptics();
      await tester.pumpWidget(
        withHaptics(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: ReorderableListView(
                  onReorderStart: AppHaptics.of(context).reorderLifted,
                  onReorderEnd: AppHaptics.of(context).reorderDropped,
                  onReorderItem: (_, _) {},
                  children: [
                    for (final i in [0, 1, 2])
                      SizedBox(key: ValueKey(i), height: 60, child: Text('$i')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      final finger = await tester.startGesture(
        tester.getCenter(find.text('0')),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      expect(recorded, [Haptic.medium]);

      await finger.moveBy(const Offset(0, 130));
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();

      expect(recorded, [Haptic.medium, Haptic.selection]);
    });

    group('slider', () {
      Future<List<double>> slide(
        WidgetTester tester, {
        int? divisions,
        double dx = 1000,
      }) async {
        final values = <double>[];
        var value = 0.5;
        await tester.pumpWidget(
          withHaptics(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 400,
                    child: StatefulBuilder(
                      builder: (context, setState) => Slider(
                        value: value,
                        divisions: divisions,
                        onChanged: AppHaptics.of(context).slider(
                          (v) => setState(() {
                            values.add(v);
                            value = v;
                          }),
                          stepped: divisions != null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(Slider)),
        );
        for (var i = 0; i < 20; i++) {
          await finger.moveBy(Offset(dx / 20, 0));
          await tester.pump();
        }
        await finger.up();
        await tester.pumpAndSettle();
        return values;
      }

      testWidgets('a stepped slider ticks on every step', (tester) async {
        final recorded = recordHaptics();
        final values = await slide(tester, divisions: 10);

        expect(values, isNotEmpty);
        expect(recorded, List.filled(values.length, Haptic.selection));
      });

      testWidgets('a free slider ticks only on reaching an end', (
        tester,
      ) async {
        final recorded = recordHaptics();
        final values = await slide(tester);

        expect(values.length, greaterThan(2));
        expect(values.last, 1.0);
        expect(recorded, [Haptic.selection]);
      });

      testWidgets('a disabled slider stays disabled', (tester) async {
        late ValueChanged<double>? onChanged;
        await tester.pumpWidget(
          Builder(
            builder: (context) {
              onChanged = AppHaptics.of(context).slider(null);
              return const SizedBox();
            },
          ),
        );
        expect(onChanged, isNull);
      });
    });

    group('rangeSlider', () {
      const middle = RangeValues(0.3, 0.7);

      testWidgets('a free range ticks when a thumb arrives at its end', (
        tester,
      ) async {
        final recorded = recordHaptics();
        final haptics = await hapticsUnder(tester, scopeEnabled: true);
        final seen = <RangeValues>[];

        haptics.rangeSlider(seen.add, values: middle)!(
          const RangeValues(0.2, 0.7),
        );
        haptics.rangeSlider(seen.add, values: middle)!(
          const RangeValues(0, 0.7),
        );
        haptics.rangeSlider(seen.add, values: middle)!(
          const RangeValues(0.3, 1),
        );
        await tester.pump();

        expect(seen, hasLength(3));
        expect(recorded, [Haptic.selection, Haptic.selection]);
      });

      testWidgets('a thumb resting at its end stays quiet', (tester) async {
        final recorded = recordHaptics();
        final haptics = await hapticsUnder(tester, scopeEnabled: true);

        haptics.rangeSlider((_) {}, values: const RangeValues(0, 0.5))!(
          const RangeValues(0, 0.6),
        );
        await tester.pump();

        expect(recorded, isEmpty);
      });

      testWidgets('a stepped range ticks on every change', (tester) async {
        final recorded = recordHaptics();
        final haptics = await hapticsUnder(tester, scopeEnabled: true);
        final onChanged = haptics.rangeSlider(
          (_) {},
          values: middle,
          max: 10,
          stepped: true,
        )!;

        onChanged(const RangeValues(0.3, 0.8));
        onChanged(middle);
        await tester.pump();

        expect(recorded, [Haptic.selection]);
      });

      testWidgets('a disabled range slider stays disabled', (tester) async {
        final haptics = await hapticsUnder(tester, scopeEnabled: true);

        expect(haptics.rangeSlider(null, values: middle), isNull);
      });
    });

    testWidgets('a disabled scope stays silent', (tester) async {
      final recorded = recordHaptics();
      final haptics = await hapticsUnder(tester, scopeEnabled: false);

      haptics.selection();
      haptics.confirm();
      haptics.success();
      haptics.warning();
      await tester.pump(AppHaptics.successGap);

      expect(recorded, isEmpty);
      expect(haptics.enabled, isFalse);
    });

    testWidgets('without a scope haptics are off', (tester) async {
      final recorded = recordHaptics();
      final haptics = await hapticsUnder(tester);

      haptics.confirm();
      // Off means no pending timer either: a widget test that ends right
      // after an operation succeeds must not fail on the second tap.
      haptics.success();
      await tester.pump();

      expect(haptics.enabled, isFalse);
      expect(recorded, isEmpty);
    });

    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    ]) {
      testWidgets('stays silent on ${platform.name}', (tester) async {
        final recorded = recordHaptics();
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final haptics = await hapticsUnder(tester, scopeEnabled: true);

        haptics.confirm();
        await tester.pump();

        expect(haptics.enabled, isFalse);
        expect(recorded, isEmpty);
        debugDefaultTargetPlatformOverride = null;
      });
    }

    testWidgets('fires on iOS', (tester) async {
      final recorded = recordHaptics();
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final haptics = await hapticsUnder(tester, scopeEnabled: true);

      haptics.selection();
      await tester.pump();

      expect(recorded, [Haptic.selection]);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('a scope change notifies dependents', (tester) async {
      var builds = 0;
      // One child instance, so only the scope can make it rebuild.
      final child = Builder(
        builder: (context) {
          AppHaptics.of(context);
          builds++;
          return const SizedBox();
        },
      );
      Widget tree(bool enabled) => HapticsScope(enabled: enabled, child: child);

      await tester.pumpWidget(tree(true));
      await tester.pumpWidget(tree(true));
      expect(builds, 1);

      await tester.pumpWidget(tree(false));
      expect(builds, 2);
    });
  });
}
