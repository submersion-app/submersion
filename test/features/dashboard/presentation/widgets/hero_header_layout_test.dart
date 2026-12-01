import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_header.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_search_button.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

// The banner's layout at phone and desktop widths, split from
// hero_header_test.dart to keep each file under the 800-line cap.
void main() {
  group('greeting and layout (issue #5003)', () {
    Future<void> pumpBanner(
      WidgetTester tester, {
      required double width,
      String name = 'Alex Morgan',
      double textScale = 1,
      int dives = 15000,
    }) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            divesProvider.overrideWith((ref) async => <Dive>[]),
            diveStatisticsProvider.overrideWith(
              (ref) async => DiveStatistics(
                totalDives: dives,
                totalTimeSeconds: dives * 3000,
                maxDepth: 120,
                avgMaxDepth: 30,
                totalSites: dives ~/ 16,
              ),
            ),
            currentDiverProvider.overrideWith(
              (ref) async => Diver(
                id: '1',
                name: name,
                createdAt: DateTime(2026, 1, 1),
                updatedAt: DateTime(2026, 1, 1),
              ),
            ),
          ].cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(child: HeroHeader()),
            ),
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    // Issue #5258: search sits right of the stats, by the logo, at every
    // desktop width; the pill no longer jumps to the other side of them.
    testWidgets('desktop puts the search pill right of the stats', (
      tester,
    ) async {
      await pumpBanner(tester, width: 1300);
      final search = tester.getRect(find.byType(HeroSearchButton));
      final stats = tester.getRect(find.text('DIVES'));
      final logo = tester.getRect(find.byTooltip('About Submersion'));
      expect(search.left, greaterThan(stats.right));
      expect(search.right, lessThanOrEqualTo(logo.left));
      // Wide enough at 1300 for the pill, not just the icon.
      expect(find.text('Search dives, sites, buddies, gear'), findsOneWidget);
    });

    // Issue #5258: the pill stretched to 440 across the room the stats
    // leave; it stops at 300, which still holds its label and Cmd+F hint.
    testWidgets('on a wide desktop the pill stops at 300 points', (
      tester,
    ) async {
      await pumpBanner(tester, width: 1600, dives: 412);
      expect(tester.getSize(find.byType(HeroSearchButton)).width, 300);
    });

    testWidgets('a narrow desktop puts the search icon right of the stats', (
      tester,
    ) async {
      await pumpBanner(tester, width: 900, dives: 412);
      expect(find.text('Search dives, sites, buddies, gear'), findsNothing);
      final search = tester.getRect(find.byType(HeroSearchButton));
      final stats = tester.getRect(find.text('DIVES'));
      final logo = tester.getRect(find.byTooltip('About Submersion'));
      expect(search.left, greaterThan(stats.right));
      expect(search.right, lessThanOrEqualTo(logo.left));
    });

    // Desktop windows open 1280 wide, and the extended sidebar takes 191 of
    // that, so Home starts 1089 wide: the pill must show there.
    testWidgets('the pill shows at the desktop startup width, sidebar open', (
      tester,
    ) async {
      // A typical log: the test font draws every glyph a full em wide, so
      // 15,000-dive totals would take far more room than they do on screen.
      await pumpBanner(tester, width: 1089, dives: 412);
      expect(find.text('Search dives, sites, buddies, gear'), findsOneWidget);
      final search = tester.getRect(find.byType(HeroSearchButton));
      expect(search.width, greaterThanOrEqualTo(HeroSearchButton.pillMinWidth));
      expect(
        search.left,
        greaterThan(tester.getRect(find.text('DIVES')).right),
      );
      expect(tester.takeException(), isNull);
    });

    // The pill takes what the greeting and the stats leave, so moving it
    // by the logo must not take the greeting's room: at the startup width
    // the greeting keeps its 320 point slot (the test font draws every
    // glyph a full em wide, so any greeting fills it).
    testWidgets('beside the pill the greeting keeps its 320 point slot', (
      tester,
    ) async {
      await pumpBanner(tester, width: 1089, dives: 412);
      final greeting = find
          .ancestor(
            of: find.textContaining('Alex!'),
            matching: find.byType(Column),
          )
          .first;
      expect(tester.getSize(greeting).width, 320);
    });

    // Issue #5243: the pinned banner trimmed to a 56 point logo and 10 points
    // of padding above and below.
    testWidgets('a desktop banner is 76 tall, set by its 56 point logo', (
      tester,
    ) async {
      await pumpBanner(tester, width: 1300, dives: 412);
      final logo = find.descendant(
        of: find.byTooltip('About Submersion'),
        matching: find.byType(Image),
      );
      expect(tester.getSize(logo), const Size(56, 56));
      expect(tester.getSize(find.byType(HeroHeader)).height, 76);
    });

    testWidgets('a phone banner keeps 10 above and below its text', (
      tester,
    ) async {
      await pumpBanner(tester, width: 500, dives: 412);
      final banner = tester.getRect(find.byType(HeroHeader));
      final text = tester.getRect(
        find
            .ancestor(
              of: find.textContaining('Alex!'),
              matching: find.byType(Column),
            )
            .first,
      );
      expect(text.top - banner.top, 10);
      expect(banner.bottom - text.bottom, 10);
    });

    testWidgets('a phone banner has no search', (tester) async {
      await pumpBanner(tester, width: 500);
      expect(find.byType(HeroSearchButton), findsNothing);
    });

    for (final width in [800.0, 1000.0, 1160.0]) {
      testWidgets('a long name at text scale 1.6 fits at $width with search', (
        tester,
      ) async {
        await pumpBanner(
          tester,
          width: width,
          textScale: 1.6,
          name: 'Bartholomew-Maximilian Featherstonehaugh-Cholmondeley',
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(HeroSearchButton), findsOneWidget);
      });
    }

    for (final (hour, greeting) in [
      (9, 'Good morning'),
      (15, 'Good afternoon'),
      (20, 'Good evening'),
    ]) {
      testWidgets('the greeting follows the clock at $hour:00', (tester) async {
        await withClock(Clock.fixed(DateTime(2026, 11, 25, hour)), () async {
          await pumpBanner(tester, width: 500);
        });
        expect(find.text('$greeting, Alex!'), findsOneWidget);
      });
    }

    testWidgets('a long first name and 15,000 dives fit a 320 phone', (
      tester,
    ) async {
      await pumpBanner(
        tester,
        width: 320,
        name: 'Bartholomew-Maximilian Featherstonehaugh-Cholmondeley',
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Bartholomew'), findsOneWidget);
      expect(find.textContaining('15000 dives logged'), findsOneWidget);
    });
  });
}
