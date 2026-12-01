import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_header.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_search_button.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/logbook_dive_counts.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/submersion_about_dialog.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

void main() {
  group('HeroHeader', () {
    testWidgets('shows diver full name and career stats', (tester) async {
      // Pin to phone width: the career-stats subtitle only renders below
      // the desktop breakpoint (desktop shows quiet stats instead).
      tester.view.physicalSize = const Size(500, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final dives = [
        createTestDiveWithBottomTime(
          id: 'd1',
          bottomTime: const Duration(minutes: 60),
          maxDepth: 30.0,
        ),
        createTestDiveWithBottomTime(
          id: 'd2',
          bottomTime: const Duration(minutes: 45),
          maxDepth: 25.0,
        ),
      ];
      final overrides = await getBaseOverrides();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            divesProvider.overrideWith((ref) async => dives),
            diveStatisticsProvider.overrideWith(
              (ref) async => DiveStatistics(
                totalDives: 2,
                totalTimeSeconds: 6300,
                maxDepth: 30.0,
                avgMaxDepth: 27.5,
                totalSites: 1,
              ),
            ),
            currentDiverProvider.overrideWith(
              (ref) async => Diver(
                id: '1',
                name: 'Eric Griffin',
                createdAt: DateTime(2026, 1, 1),
                updatedAt: DateTime(2026, 1, 1),
              ),
            ),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      // Pump several frames to let async providers resolve.
      // Cannot use pumpAndSettle because the repeating animation never settles.
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Greeting includes first name
      expect(find.textContaining('Eric'), findsOneWidget);
      // Stats subtitle includes dive count
      expect(find.textContaining('2 dives logged'), findsOneWidget);
    });

    group('headline with nothing in the statistics', () {
      Future<void> pumpHero(
        WidgetTester tester,
        FutureOr<LogbookDiveCounts> Function() counts,
      ) async {
        // The headline only renders below the desktop breakpoint.
        tester.view.physicalSize = const Size(500, 900);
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
                  totalDives: 0,
                  totalTimeSeconds: 0,
                  maxDepth: 0,
                  avgMaxDepth: 0,
                  totalSites: 0,
                ),
              ),
              currentDiverProvider.overrideWith((ref) async => null),
              logbookDiveCountsProvider.overrideWith((ref) async => counts()),
            ].cast(),
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
            ),
          ),
        );
        for (int i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      testWidgets('an empty logbook is invited to log a first dive', (
        tester,
      ) async {
        await pumpHero(
          tester,
          () => const LogbookDiveCounts(logged: 0, counted: 0),
        );

        expect(find.text('Ready to log your first dive?'), findsOneWidget);
      });

      testWidgets('holds the prompt back until the counts arrive', (
        tester,
      ) async {
        final counts = Completer<LogbookDiveCounts>();
        await pumpHero(tester, () => counts.future);

        expect(find.text('Ready to log your first dive?'), findsNothing);

        counts.complete(const LogbookDiveCounts(logged: 3, counted: 0));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.text('All your dives are excluded from statistics'),
          findsOneWidget,
        );
      });

      testWidgets('a failed count never reads as an empty logbook', (
        tester,
      ) async {
        await pumpHero(tester, () => throw StateError('database'));

        expect(find.text('Ready to log your first dive?'), findsNothing);
        expect(find.text('Ready to explore the depths?'), findsOneWidget);
      });

      testWidgets('a fully excluded logbook is told why it reads zero', (
        tester,
      ) async {
        await pumpHero(
          tester,
          () => const LogbookDiveCounts(logged: 3, counted: 0),
        );

        expect(find.text('Ready to log your first dive?'), findsNothing);
        expect(
          find.text('All your dives are excluded from statistics'),
          findsOneWidget,
        );
      });
    });

    testWidgets('shows fallback name when no diver set', (tester) async {
      final overrides = await getBaseOverrides();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            divesProvider.overrideWith((ref) async => <Dive>[]),
            diveStatisticsProvider.overrideWith(
              (ref) async => DiveStatistics(
                totalDives: 0,
                totalTimeSeconds: 0,
                maxDepth: 0,
                avgMaxDepth: 0,
                totalSites: 0,
              ),
            ),
            currentDiverProvider.overrideWith((ref) async => null),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.textContaining('Diver'), findsOneWidget);
    });

    testWidgets('the logo opens About Submersion', (tester) async {
      tester.view.physicalSize = const Size(500, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final overrides = await getBaseOverrides();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            divesProvider.overrideWith((ref) async => <Dive>[]),
            currentDiverProvider.overrideWith((ref) async => null),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final logo = find.byTooltip('About Submersion');
      expect(tester.getSize(logo).height, greaterThanOrEqualTo(44));
      await tester.tap(logo);
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(SubmersionAboutDialog), findsOneWidget);
    });

    testWidgets('desktop width shows quiet center stats', (tester) async {
      tester.view.physicalSize = const Size(1300, 800);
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
                totalDives: 247,
                totalTimeSeconds: 669600,
                maxDepth: 52.0,
                avgMaxDepth: 27.5,
                totalSites: 83,
              ),
            ),
            homeCountriesVisitedProvider.overrideWith((ref) async => 14),
            currentDiverProvider.overrideWith((ref) async => null),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('247'), findsOneWidget);
      expect(find.text('DIVES'), findsOneWidget);
      expect(find.text('COUNTRIES'), findsOneWidget);
      expect(find.text('14'), findsOneWidget);
    });

    testWidgets('desktop width shows no date under the greeting', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1300, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final overrides = await getBaseOverrides();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            divesProvider.overrideWith((ref) async => <Dive>[]),
            currentDiverProvider.overrideWith((ref) async => null),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final container = ProviderScope.containerOf(
        tester.element(find.byType(HeroHeader)),
      );
      final today = UnitFormatter(
        container.read(settingsProvider),
      ).formatDate(DateTime.now());
      expect(find.text(today), findsNothing);
    });

    testWidgets('phone width hides quiet center stats', (tester) async {
      tester.view.physicalSize = const Size(500, 900);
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
                totalDives: 247,
                totalTimeSeconds: 669600,
                maxDepth: 52.0,
                avgMaxDepth: 27.5,
                totalSites: 83,
              ),
            ),
            homeCountriesVisitedProvider.overrideWith((ref) async => 14),
            currentDiverProvider.overrideWith((ref) async => null),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('COUNTRIES'), findsNothing);
      expect(find.textContaining('247 dives logged'), findsOneWidget);
    });

    testWidgets('headline totals include prior dives and time (#808)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(500, 900);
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
                totalDives: 247,
                totalTimeSeconds: 669600, // 186h
                maxDepth: 52.0,
                avgMaxDepth: 27.5,
                totalSites: 83,
              ),
            ),
            currentDiverProvider.overrideWith(
              (ref) async => Diver(
                id: '1',
                name: 'Eric Griffin',
                priorDiveCount: 125,
                priorDiveTimeSeconds: 360000, // 100h
                createdAt: DateTime(2026, 1, 1),
                updatedAt: DateTime(2026, 1, 1),
              ),
            ),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Neutral copy, not "dives logged": 125 of these were never logged
      // in-app.
      expect(find.textContaining('372 dives'), findsOneWidget);
      expect(find.textContaining('logged'), findsNothing);
      expect(find.textContaining('286 hours'), findsOneWidget);
    });

    testWidgets('quiet desktop stats include prior dives (#808)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1300, 800);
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
                totalDives: 247,
                totalTimeSeconds: 669600,
                maxDepth: 52.0,
                avgMaxDepth: 27.5,
                totalSites: 83,
              ),
            ),
            homeCountriesVisitedProvider.overrideWith((ref) async => 14),
            currentDiverProvider.overrideWith(
              (ref) async => Diver(
                id: '1',
                name: 'Eric Griffin',
                priorDiveCount: 125,
                priorDiveTimeSeconds: 360000,
                createdAt: DateTime(2026, 1, 1),
                updatedAt: DateTime(2026, 1, 1),
              ),
            ),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('372'), findsOneWidget);
      expect(find.text('286'), findsOneWidget);
      // Sites stay logged-only: the prior offset carries no site information.
      expect(find.text('83'), findsOneWidget);
    });

    testWidgets('shows prior-only career stats with nothing logged (#808)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(500, 900);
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
                totalDives: 0,
                totalTimeSeconds: 0,
                maxDepth: 0,
                avgMaxDepth: 0,
                totalSites: 0,
              ),
            ),
            currentDiverProvider.overrideWith(
              (ref) async => Diver(
                id: '1',
                name: 'Eric Griffin',
                priorDiveCount: 480,
                createdAt: DateTime(2026, 1, 1),
                updatedAt: DateTime(2026, 1, 1),
              ),
            ),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.textContaining('480 dives'), findsOneWidget);
      expect(find.textContaining('logged'), findsNothing);
    });

    testWidgets('displays time-of-day greeting', (tester) async {
      final overrides = await getBaseOverrides();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            divesProvider.overrideWith((ref) async => <Dive>[]),
            diveStatisticsProvider.overrideWith(
              (ref) async => DiveStatistics(
                totalDives: 0,
                totalTimeSeconds: 0,
                maxDepth: 0,
                avgMaxDepth: 0,
                totalSites: 0,
              ),
            ),
            currentDiverProvider.overrideWith((ref) async => null),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // One of the time-of-day greetings should be present
      final hasGreeting =
          find.textContaining('Good morning').evaluate().isNotEmpty ||
          find.textContaining('Good afternoon').evaluate().isNotEmpty ||
          find.textContaining('Good evening').evaluate().isNotEmpty;
      expect(hasGreeting, isTrue);
    });

    testWidgets('falls back to a plain greeting while the diver loads', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(500, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final overrides = await getBaseOverrides();
      final diverCompleter = Completer<Diver?>();
      addTearDown(() => diverCompleter.complete(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            divesProvider.overrideWith((ref) async => <Dive>[]),
            diveStatisticsProvider.overrideWith(
              (ref) => Completer<DiveStatistics>().future,
            ),
            currentDiverProvider.overrideWith((ref) => diverCompleter.future),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Greeting renders without a name, and the stats line shows its
      // loading copy.
      expect(find.textContaining('Diver'), findsNothing);
      expect(find.text('Loading your dive stats...'), findsOneWidget);
    });

    testWidgets('shows error copy when the providers fail', (tester) async {
      tester.view.physicalSize = const Size(500, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final overrides = await getBaseOverrides();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            divesProvider.overrideWith((ref) async => <Dive>[]),
            diveStatisticsProvider.overrideWith(
              (ref) async => throw StateError('stats boom'),
            ),
            currentDiverProvider.overrideWith(
              (ref) async => throw StateError('diver boom'),
            ),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Ready to explore the depths?'), findsOneWidget);
    });
  });

  // Issue #5003: banner mode sits right above the Key numbers tile, which
  // counts whole hours down; the banner must show the same number.
  group('hours agree with the Key numbers tile', () {
    Future<void> pumpWith(WidgetTester tester, double width) async {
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
                totalDives: 248,
                // 206.7 hours: Key numbers shows 206.
                totalTimeSeconds: 744120,
                maxDepth: 40,
                avgMaxDepth: 20,
                totalSites: 63,
              ),
            ),
            homeCountriesVisitedProvider.overrideWith((ref) async => 9),
            currentDiverProvider.overrideWith((ref) async => null),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('phone headline counts whole hours down', (tester) async {
      await pumpWith(tester, 500);
      expect(find.textContaining('206 hours underwater'), findsOneWidget);
    });

    testWidgets('desktop quiet stats count whole hours down', (tester) async {
      await pumpWith(tester, 1300);
      expect(find.text('206'), findsOneWidget);
      expect(find.text('207'), findsNothing);
    });
  });

  // A pull to refresh reloads the dive statistics, which careerTotalsProvider
  // depends on: the banner keeps the last totals while the new ones load
  // rather than blanking them.
  group('keeps its totals while they reload', () {
    Future<Completer<DiveStatistics>> pumpThenReload(
      WidgetTester tester,
      double width,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final overrides = await getBaseOverrides();
      final stats = DiveStatistics(
        totalDives: 248,
        totalTimeSeconds: 744120,
        maxDepth: 40,
        avgMaxDepth: 20,
        totalSites: 63,
      );
      var builds = 0;
      final reload = Completer<DiveStatistics>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            divesProvider.overrideWith((ref) async => <Dive>[]),
            diveStatisticsProvider.overrideWith(
              (ref) => builds++ == 0 ? Future.value(stats) : reload.future,
            ),
            homeCountriesVisitedProvider.overrideWith((ref) async => 9),
            currentDiverProvider.overrideWith((ref) async => null),
          ].cast(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      ProviderScope.containerOf(
        tester.element(find.byType(HeroHeader)),
      ).invalidate(diveStatisticsProvider);
      for (int i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return reload;
    }

    testWidgets('desktop quiet stats stay during a reload', (tester) async {
      final reload = await pumpThenReload(tester, 1300);
      expect(find.text('248'), findsOneWidget);
      expect(find.text('63'), findsOneWidget);
      reload.complete(
        DiveStatistics(
          totalDives: 249,
          totalTimeSeconds: 747120,
          maxDepth: 40,
          avgMaxDepth: 20,
          totalSites: 63,
        ),
      );
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('249'), findsOneWidget);
    });

    testWidgets('phone headline stays during a reload', (tester) async {
      await pumpThenReload(tester, 500);
      expect(find.textContaining('248 dives logged'), findsOneWidget);
      expect(find.text('Loading your dive stats...'), findsNothing);
    });
  });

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
