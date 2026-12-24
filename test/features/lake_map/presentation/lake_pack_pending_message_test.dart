import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_pack_pending_message.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_tile_activity.dart';

import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

/// Counts the diver's retries.
class _CountingCoverage extends FixedLakeCoverage {
  _CountingCoverage() : super(null);

  static var retries = 0;

  @override
  Future<void> refresh({bool retryNow = false}) async {
    if (retryNow) retries++;
  }
}

void main() {
  const english = Locale('en');
  const noData = Text('No bathymetry');

  Future<void> show(
    WidgetTester tester,
    LakePackCheck pending, {
    bool offerRetry = true,
  }) async {
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: [
          lakeLocatorProvider.overrideWith(_CountingCoverage.new),
          lakePackPendingProvider.overrideWithValue(pending),
        ],
        child: LakePackPendingMessage(offerRetry: offerRetry, child: noData),
      ),
    );
    await tester.pump();
  }

  group('LakePackPendingMessage', () {
    testWidgets('while the pack loads, a progress bar and a note', (
      tester,
    ) async {
      await show(tester, LakePackCheck.running);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('Loading lake data…'), findsOneWidget);
      expect(find.text('No bathymetry'), findsNothing);
    });

    testWidgets('a failed load offers to try again', (tester) async {
      _CountingCoverage.retries = 0;
      await show(tester, LakePackCheck.failed);
      expect(
        find.text(
          'The lake data could not be loaded. Check the connection and try '
          'again.',
        ),
        findsOneWidget,
      );
      expect(find.byType(LinearProgressIndicator), findsNothing);
      // Without the pack nothing says the place is in a lake: its own
      // message stays, the retry goes below it.
      expect(find.text('No bathymetry'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(_CountingCoverage.retries, 1);
    });

    testWidgets('a screen with its own error leaves a failed load to it', (
      tester,
    ) async {
      await show(tester, LakePackCheck.failed, offerRetry: false);
      expect(find.text('No bathymetry'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('with nothing loading, the place has no data', (tester) async {
      await show(tester, LakePackCheck.idle);
      expect(find.text('No bathymetry'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('fits a narrow pane and a wide one', (tester) async {
      for (final width in [240.0, 1600.0]) {
        await tester.binding.setSurfaceSize(Size(width, 400));
        await show(tester, LakePackCheck.running);
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byType(LinearProgressIndicator)).width,
          lessThanOrEqualTo(240),
        );
      }
      await tester.binding.setSurfaceSize(null);
    });
  });

  group('LakeTileActivity', () {
    Future<ValueNotifier<bool>> activity(
      WidgetTester tester, {
      VoidCallback? onTapBehind,
    }) async {
      final loading = ValueNotifier(false);
      addTearDown(loading.dispose);
      await tester.pumpWidget(
        testApp(
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('behind'),
                  onTap: onTapBehind,
                ),
              ),
              Center(child: LakeTileActivity(loading: loading)),
            ],
          ),
        ),
      );
      return loading;
    }

    Finder spinner() => find.descendant(
      of: find.byType(LakeTileActivity),
      matching: find.byType(CircularProgressIndicator),
    );

    testWidgets('shows while tiles load and lingers a moment after', (
      tester,
    ) async {
      final loading = await activity(tester);
      expect(spinner(), findsNothing);
      loading.value = true;
      await tester.pump();
      expect(spinner(), findsOneWidget);
      loading.value = false;
      await tester.pump(const Duration(milliseconds: 200));
      expect(spinner(), findsOneWidget, reason: 'no flicker between tiles');
      // Loading again within the moment keeps it, without a gap.
      loading.value = true;
      await tester.pump(const Duration(milliseconds: 300));
      expect(spinner(), findsOneWidget);
      loading.value = false;
      await tester.pump(const Duration(milliseconds: 500));
      expect(spinner(), findsNothing);
    });

    testWidgets('keeps its place when hidden', (tester) async {
      final loading = await activity(tester);
      final hidden = tester.getSize(find.byType(LakeTileActivity));
      loading.value = true;
      await tester.pump();
      expect(tester.getSize(find.byType(LakeTileActivity)), hidden);
      expect(hidden.width, LakeTileActivity.size);
      loading.value = false;
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('lets a touch through to the map', (tester) async {
      var taps = 0;
      final loading = await activity(tester, onTapBehind: () => taps++);
      loading.value = true;
      await tester.pump();
      await tester.tapAt(tester.getCenter(find.byType(LakeTileActivity)));
      expect(taps, 1);
      loading.value = false;
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('follows a new listenable', (tester) async {
      final first = ValueNotifier(false);
      final second = ValueNotifier(true);
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      Widget host(ValueNotifier<bool> loading) => testApp(
        child: Center(child: LakeTileActivity(loading: loading)),
      );
      await tester.pumpWidget(host(first));
      expect(spinner(), findsNothing);
      await tester.pumpWidget(host(second));
      expect(spinner(), findsOneWidget);
      // The old one no longer counts.
      first.value = true;
      second.value = false;
      await tester.pump(const Duration(seconds: 1));
      expect(spinner(), findsNothing);
    });
  });
}
