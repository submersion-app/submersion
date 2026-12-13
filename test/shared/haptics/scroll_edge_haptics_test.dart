import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/haptics/scroll_edge_haptics.dart';

import '../../support/haptics_recorder.dart';

void main() {
  Widget app({
    int items = 60,
    Axis axis = Axis.vertical,
    bool enabled = true,
    ScrollController? controller,
  }) {
    return MaterialApp(
      home: HapticsScope(
        enabled: enabled,
        child: ScrollEdgeHaptics(
          child: Scaffold(
            body: ListView.builder(
              controller: controller,
              scrollDirection: axis,
              itemCount: items,
              itemBuilder: (context, i) =>
                  SizedBox(height: 50, width: 50, child: Text('$i')),
            ),
          ),
        ),
      ),
    );
  }

  Iterable<String> selections(List<String> recorded) =>
      recorded.where((h) => h == Haptic.selection);

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    group('on ${platform.name}', () {
      testWidgets('a drag into the bottom edge bumps once', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final recorded = recordHaptics();
        await tester.pumpWidget(app());

        final gesture = await tester.startGesture(const Offset(200, 400));
        for (var i = 0; i < 80; i++) {
          await gesture.moveBy(const Offset(0, -60));
          await tester.pump();
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(selections(recorded), hasLength(1));
        debugDefaultTargetPlatformOverride = null;
      });

      testWidgets('a fling into the bottom edge bumps once', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final recorded = recordHaptics();
        await tester.pumpWidget(app());

        await tester.fling(find.byType(ListView), const Offset(0, -600), 20000);
        await tester.pumpAndSettle();

        expect(selections(recorded), hasLength(1));
        debugDefaultTargetPlatformOverride = null;
      });

      testWidgets('leaving the edge and coming back bumps again', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final recorded = recordHaptics();
        await tester.pumpWidget(app());

        await tester.drag(find.byType(ListView), const Offset(0, -5000));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView), const Offset(0, 300));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView), const Offset(0, -600));
        await tester.pumpAndSettle();

        expect(selections(recorded), hasLength(2));
        debugDefaultTargetPlatformOverride = null;
      });

      testWidgets('scrolling back up into the top edge bumps', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final recorded = recordHaptics();
        await tester.pumpWidget(app());

        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(selections(recorded), isEmpty);

        await tester.drag(find.byType(ListView), const Offset(0, 800));
        await tester.pumpAndSettle();

        expect(selections(recorded), hasLength(1));
        debugDefaultTargetPlatformOverride = null;
      });

      testWidgets('pulling a list that rests at its top stays silent', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final recorded = recordHaptics();
        await tester.pumpWidget(app());

        await tester.drag(find.byType(ListView), const Offset(0, 300));
        await tester.pumpAndSettle();

        expect(selections(recorded), isEmpty);
        debugDefaultTargetPlatformOverride = null;
      });
    });
  }

  testWidgets('a programmatic scroll to the edge stays silent', (tester) async {
    final recorded = recordHaptics();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(app(controller: controller));

    // Completes only as frames pump, so not awaited here.
    unawaited(
      controller.animateTo(
        controller.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.linear,
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.offset, controller.position.maxScrollExtent);
    controller.jumpTo(0);
    await tester.pumpAndSettle();

    expect(selections(recorded), isEmpty);
  });

  testWidgets('a list with nothing to scroll stays silent', (tester) async {
    final recorded = recordHaptics();
    await tester.pumpWidget(app(items: 3));

    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(selections(recorded), isEmpty);
  });

  testWidgets('a horizontal list stays silent', (tester) async {
    final recorded = recordHaptics();
    await tester.pumpWidget(app(axis: Axis.horizontal));

    await tester.drag(find.byType(ListView), const Offset(-8000, 0));
    await tester.pumpAndSettle();

    expect(selections(recorded), isEmpty);
  });

  testWidgets('the setting turned off stays silent', (tester) async {
    final recorded = recordHaptics();
    await tester.pumpWidget(app(enabled: false));

    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pumpAndSettle();

    expect(selections(recorded), isEmpty);
  });
}
