import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/festive/festive_calendar.dart';
import 'package:submersion/core/presentation/widgets/festive/logo_rocket.dart';
import 'package:submersion/core/presentation/widgets/festive/logo_shark.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_header.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_logo_rocket.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_logo_shark.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_search_button.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_snowy_logo.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/festive/festive_note.dart';

import '../../../../helpers/global_test_defaults.dart';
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

    // Issue #5475: search is the magnifying glass at every width, between
    // the stats and the logo; the pill that named it is gone.
    for (final width in [900.0, 1089.0, 1300.0, 1600.0]) {
      testWidgets('a $width desktop puts the search icon by the logo', (
        tester,
      ) async {
        // A typical log: the test font draws every glyph a full em wide, so
        // 15,000-dive totals would take far more room than they do on screen.
        await pumpBanner(tester, width: width, dives: 412);
        expect(find.text('Search dives, sites, buddies, gear'), findsNothing);
        final search = tester.getRect(find.byType(HeroSearchButton));
        final stats = tester.getRect(find.text('DIVES'));
        final logo = tester.getRect(find.byTooltip('About Submersion'));
        expect(search.size, const Size.square(48));
        expect(search.left, greaterThan(stats.right));
        expect(search.right, lessThanOrEqualTo(logo.left));
        expect(tester.takeException(), isNull);
      });
    }

    // Issue #5475: with the pill gone the greeting keeps its own 320 point
    // slot at the desktop startup width (the test font draws every glyph a
    // full em wide, so any greeting fills it).
    for (final width in [1089.0, 1300.0]) {
      testWidgets('a $width desktop greeting keeps its 320 point slot', (
        tester,
      ) async {
        await pumpBanner(tester, width: width, dives: 412);
        final greeting = find
            .ancestor(
              of: find.textContaining('Alex!'),
              matching: find.byType(Column),
            )
            .first;
        expect(tester.getSize(greeting).width, 320);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('what happens to the logo leaves it a button', (tester) async {
      addTearDown(applyGlobalTestDefaults);
      FestiveCalendar.enabled = true;
      for (final (day, logo) in [
        (DateTime(2027, 6, 8), HeroEdibleLogo),
        (DateTime(2027, 7, 19), HeroEdibleLogo),
        (DateTime(2027, 12, 25), HeroSnowyLogo),
        (DateTime(2027, 1, 7), HeroSnowyLogo),
        (DateTime(2028), HeroBlastLogo),
        (DateTime(2027, 8, 20), null),
      ]) {
        await withClock(Clock.fixed(day), () => pumpBanner(tester, width: 390));
        for (final type in [HeroEdibleLogo, HeroSnowyLogo, HeroBlastLogo]) {
          expect(
            find.byType(type),
            type == logo ? findsOneWidget : findsNothing,
          );
        }
        Finder painted<T>() =>
            find.byWidgetPredicate((w) => w is CustomPaint && w.painter is T);
        // One shark behind the content and one in front of it.
        expect(
          painted<LogoSharkPainter>(),
          logo == HeroEdibleLogo ? findsNWidgets(2) : findsNothing,
        );
        expect(
          painted<LogoRocketPainter>(),
          logo == HeroBlastLogo ? findsOneWidget : findsNothing,
        );
        await tester.tap(find.byTooltip('About Submersion'));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(find.byType(Dialog), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    // Below a 960 point row the greeting shares the row with the stats, a
    // third to two thirds, so the stats are not squeezed to a sliver.
    testWidgets('a festival adds its line, and an ordinary day does not', (
      tester,
    ) async {
      addTearDown(applyGlobalTestDefaults);
      FestiveCalendar.enabled = true;
      for (final width in [320.0, 1200.0]) {
        await withClock(
          Clock.fixed(DateTime(2027, 12, 25)),
          () => pumpBanner(tester, width: width, textScale: 1.3),
        );
        expect(find.text('Today: Christmas'), findsOneWidget);
        // A button of its own, not the whole banner.
        expect(
          tester.getSemantics(find.byType(FestiveNote)),
          matchesSemantics(
            label: 'Today: Christmas',
            isButton: true,
            isFocusable: true,
            hasTapAction: true,
            hasFocusAction: true,
          ),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await withClock(
          Clock.fixed(DateTime(2027, 8, 20)),
          () => pumpBanner(tester, width: width),
        );
        expect(find.byType(FestiveNote), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a narrow desktop greeting shares the row with the stats', (
      tester,
    ) async {
      await pumpBanner(tester, width: 900, dives: 412);
      final greeting = tester.getSize(
        find
            .ancestor(
              of: find.textContaining('Alex!'),
              matching: find.byType(Column),
            )
            .first,
      );
      final stats = tester.getSize(
        find
            .ancestor(of: find.text('DIVES'), matching: find.byType(FittedBox))
            .first,
      );
      expect(greeting.width, lessThan(320));
      expect(stats.width, closeTo(greeting.width * 2, 1));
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

    // Issue #5475: a phone banner has no room for search; the greeting
    // would wrap and the pinned banner grow.
    for (final (width, dives) in [(400.0, 412), (500.0, 15000), (500.0, 0)]) {
      testWidgets('a $width phone banner with $dives dives has no search', (
        tester,
      ) async {
        await pumpBanner(tester, width: width, dives: dives);
        expect(find.byType(HeroSearchButton), findsNothing);
      });
    }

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
