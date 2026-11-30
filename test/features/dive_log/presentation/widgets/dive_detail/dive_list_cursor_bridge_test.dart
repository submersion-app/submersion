import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/list_profile_cursor_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_tracking_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_list_cursor_bridge.dart';

import '../../../../../helpers/test_app.dart';

/// A sample every 10 s from 0 to 600 s.
final _chartProfile = [
  for (var t = 0; t <= 600; t += 10)
    DiveProfilePoint(timestamp: t, depth: t / 30),
];

void main() {
  Future<ProviderContainer> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      testApp(
        child: DiveListCursorBridge(
          diveId: 'd1',
          chartProfile: _chartProfile,
          child: const SizedBox.expand(),
        ),
      ),
    );
    return ProviderScope.containerOf(
      tester.element(find.byType(DiveListCursorBridge)),
    );
  }

  Future<void> setList(
    WidgetTester tester,
    ProviderContainer container,
    ListProfileCursor? cursor,
  ) async {
    container.read(listProfileCursorProvider.notifier).state = cursor;
    await tester.pump();
  }

  Future<void> setIndex(
    WidgetTester tester,
    ProviderContainer container,
    int? index,
  ) async {
    container.read(profileTrackingIndexProvider('d1').notifier).state = index;
    await tester.pump();
  }

  group('DiveListCursorBridge (#5223)', () {
    testWidgets('a list scrub moves the detail cursor', (tester) async {
      final container = await pump(tester);

      await setList(tester, container, (diveId: 'd1', seconds: 125));

      expect(container.read(profileTrackingIndexProvider('d1')), 12);
    });

    testWidgets('the landing is not echoed back', (tester) async {
      final container = await pump(tester);

      await setList(tester, container, (diveId: 'd1', seconds: 125));

      expect(container.read(listProfileCursorProvider), (
        diveId: 'd1',
        seconds: 125,
      ));
    });

    testWidgets('a detail scrub shows on the list', (tester) async {
      final container = await pump(tester);

      await setIndex(tester, container, 30);

      expect(container.read(listProfileCursorProvider), (
        diveId: 'd1',
        seconds: 300,
      ));
    });

    testWidgets('clearing the list clears the detail cursor', (tester) async {
      final container = await pump(tester);
      await setList(tester, container, (diveId: 'd1', seconds: 125));

      await setList(tester, container, null);

      expect(container.read(profileTrackingIndexProvider('d1')), isNull);
    });

    testWidgets('clearing the detail cursor clears the list', (tester) async {
      final container = await pump(tester);
      await setIndex(tester, container, 30);

      await setIndex(tester, container, null);

      expect(container.read(listProfileCursorProvider), isNull);
    });

    testWidgets('another dive\'s list scrub leaves this dive alone', (
      tester,
    ) async {
      final container = await pump(tester);
      await setIndex(tester, container, 30);

      await setList(tester, container, (diveId: 'd2', seconds: 50));

      // This dive no longer holds the list cursor, so its own cursor goes,
      // and that clear must not wipe the other dive's scrub.
      expect(container.read(profileTrackingIndexProvider('d1')), isNull);
      expect(container.read(listProfileCursorProvider), (
        diveId: 'd2',
        seconds: 50,
      ));
    });

    testWidgets('a list scrub already on this dive applies when the page '
        'opens', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(listProfileCursorProvider.notifier).state = (
        diveId: 'd1',
        seconds: 125,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: DiveListCursorBridge(
            diveId: 'd1',
            chartProfile: _chartProfile,
            child: const SizedBox.expand(),
          ),
        ),
      );
      await tester.pump();

      expect(container.read(profileTrackingIndexProvider('d1')), 12);
    });

    Future<ProviderContainer> pumpWith(
      WidgetTester tester,
      ProviderContainer container,
      List<DiveProfilePoint> chartProfile,
    ) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: DiveListCursorBridge(
            diveId: 'd1',
            chartProfile: chartProfile,
            child: const SizedBox.expand(),
          ),
        ),
      );
      await tester.pump();
      return container;
    }

    testWidgets('a new chart series re-maps the list scrub onto it', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpWith(tester, container, _chartProfile);
      container.read(listProfileCursorProvider.notifier).state = (
        diveId: 'd1',
        seconds: 125,
      );
      await tester.pump();
      expect(container.read(profileTrackingIndexProvider('d1')), 12);

      // Another computer's series: a sample every 20 s.
      await pumpWith(tester, container, [
        for (var t = 0; t <= 600; t += 20)
          DiveProfilePoint(timestamp: t, depth: t / 30),
      ]);

      expect(container.read(profileTrackingIndexProvider('d1')), 6);
    });

    testWidgets('a series that finishes loading picks up the list scrub', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpWith(tester, container, const []);
      container.read(listProfileCursorProvider.notifier).state = (
        diveId: 'd1',
        seconds: 125,
      );
      await tester.pump();
      expect(container.read(profileTrackingIndexProvider('d1')), isNull);

      await pumpWith(tester, container, _chartProfile);

      expect(container.read(profileTrackingIndexProvider('d1')), 12);
    });
  });
}
