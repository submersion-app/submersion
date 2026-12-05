import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/presentation/widgets/ocean_background.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/checklists/presentation/providers/checklist_providers.dart';
import 'package:submersion/features/courses/presentation/providers/course_requirement_providers.dart';
import 'package:submersion/features/dashboard/presentation/home_panels.dart';
import 'package:submersion/features/dashboard/presentation/home_presets.dart';
import 'package:submersion/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:submersion/features/dashboard/presentation/panels/conditional_panels.dart';
import 'package:submersion/features/dashboard/presentation/panels/first_dive_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/key_numbers_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/recent_dives_panel.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/gauge_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_outings_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/media_ribbon_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_header.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_light_chip.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_lights.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dashboard/presentation/widgets/quick_actions_card.dart';
import 'package:submersion/features/demo_mode/presentation/providers/demo_mode_providers.dart';
import 'package:submersion/features/demo_mode/presentation/widgets/demo_exit_entries.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_draft_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/pre_dive/presentation/providers/pre_dive_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_download_prompt_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/home_species_banner.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// How often each counted provider was built, by name.
final builds = <String, int>{};

T _count<T>(String name, T value) {
  builds.update(name, (n) => n + 1, ifAbsent: () => 1);
  return value;
}

final _dives = [
  Dive(
    id: 'd1',
    dateTime: DateTime.utc(2026, 11, 8, 10),
    maxDepth: 18.4,
    runtime: const Duration(minutes: 52),
    site: const DiveSite(id: 's1', name: 'Salt Pier'),
  ),
];

DiveStatistics _stats(int dives) => DiveStatistics(
  totalDives: dives,
  totalTimeSeconds: dives * 3000,
  maxDepth: 30,
  avgMaxDepth: 20,
  totalSites: dives == 0 ? 0 : 1,
);

const _gauges = DashboardGauges(
  hasGear: true,
  insurance: null,
  noFlyStatus: null,
  daysSinceLastDive: 12,
);

Future<void> pumpHome(
  WidgetTester tester, {
  double width = 1280,
  double height = 3000,
  double textScale = 1,
  double bottomInset = 0,
  int dives = 1,
  AppSettings settings = const AppSettings(),
  bool demo = false,
  List<Dive> onThisDay = const [],
  List<Override> extra = const [],
  DashboardGauges gauges = _gauges,
  bool gaugesFail = false,
  Diver? diver,
  HomeKeyNumbers? keyNumbers,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(bottom: bottomInset);
  addTearDown(tester.view.reset);
  builds.clear();
  final overrides = await getBaseOverrides(
    settingsNotifier: MockSettingsNotifier(settings),
  );
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const DashboardPage()),
      GoRoute(
        path: '/settings/appearance/home',
        builder: (_, _) => const Scaffold(),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...overrides,
        demoModeActiveProvider.overrideWithValue(demo),
        currentDiverProvider.overrideWith((ref) async => null),
        diverCountProvider.overrideWith((ref) async => 1),
        dashboardDiverProvider.overrideWith((ref) async => diver),
        dashboardGaugesProvider.overrideWith(
          (ref) async => gaugesFail
              ? throw StateError('no gauges')
              : _count('gauges', gauges),
        ),
        diveStatisticsProvider.overrideWith(
          (ref) async => _count('stats', _stats(dives)),
        ),
        recentDivesProvider.overrideWith(
          (ref) async => _count('recentDives', dives == 0 ? <Dive>[] : _dives),
        ),
        homeKeyNumbersProvider.overrideWith(
          (ref) async => _count(
            'keyNumbers',
            keyNumbers ??
                HomeKeyNumbers(
                  careerDives: dives,
                  careerTimeSeconds: dives * 3000,
                ),
          ),
        ),
        homeActivityDaysProvider.overrideWith(
          (ref) async => _count('activity', <DateTime, int>{}),
        ),
        homeRecentOutingsProvider.overrideWith(
          (ref) async => _count('outings', <HomeOuting>[]),
        ),
        homeMonthlyDivesProvider.overrideWith(
          (ref) async => _count('months', [
            for (var m = 1; m <= 12; m++) MonthCount(2026, m, m % 4),
          ]),
        ),
        homeSacSeriesProvider.overrideWith((ref) async => _count('sac', [])),
        homeAveragesProvider.overrideWith(
          (ref) async => _count('averages', (
            averages: const HomeAverages(
              maxDepth: 20,
              runtimeSeconds: 2800,
              diveCount: 10,
            ),
            sac: null,
          )),
        ),
        homeGasMixProvider.overrideWith(
          (ref) async => _count('gasMix', [
            DistributionSegment(label: 'Air', count: 1, percentage: 100),
          ]),
        ),
        homeDiveTypesProvider.overrideWith(
          (ref) async => _count('diveTypes', <DistributionSegment>[]),
        ),
        homeTopBuddiesProvider.overrideWith(
          (ref) async => _count('buddies', <RankingItem>[]),
        ),
        homeRecentSpeciesProvider.overrideWith(
          (ref) async => _count('species', const <SpeciesSighting>[]),
        ),
        homeGearServiceProvider.overrideWith(
          (ref) async => _count('gear', <GearServiceBar>[]),
        ),
        homeComingDueProvider.overrideWith(
          (ref) async => _count('comingDue', <ComingDueItem>[]),
        ),
        homeLatestProfileProvider.overrideWith(
          (ref) async => _count('profile', null),
        ),
        recentMediaProvider.overrideWith(
          (ref) async => _count('photos', <MediaItem>[]),
        ),
        recentSitesProvider.overrideWith(
          (ref) async => _count('sites', <RecentSitePin>[]),
        ),
        onThisDayProvider.overrideWith(
          (ref) async => _count('onThisDay', onThisDay),
        ),
        activeCoursesProgressProvider.overrideWith(
          (ref) async => _count('courses', []),
        ),
        draftDivesProvider.overrideWith(
          (ref) async => _count('drafts', <Dive>[]),
        ),
        homeTripChecklistProvider.overrideWith((ref) async => null),
        preDiveActiveSessionProvider.overrideWith((ref) async => null),
        preDiveSessionsProvider.overrideWith((ref) async => []),
        preDiveTemplatesProvider.overrideWith((ref) async => []),
        homeSpeciesCountProvider.overrideWith((ref) async => 0),
        ...extra,
      ].cast(),
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets(
    'bottom safe area clears content without shortening the viewport',
    (tester) async {
      await pumpHome(tester, width: 394, height: 678);
      final scrollView = find.byType(CustomScrollView);
      final scrollable = find
          .descendant(of: scrollView, matching: find.byType(Scrollable))
          .first;
      final withoutInset = tester
          .state<ScrollableState>(scrollable)
          .position
          .maxScrollExtent;

      tester.view.padding = const FakeViewPadding(bottom: 34);
      await tester.pump();

      expect(tester.getRect(scrollView).bottom, 678);
      expect(
        tester.state<ScrollableState>(scrollable).position.maxScrollExtent,
        closeTo(withoutInset + 34, 0.01),
      );
      expect(tester.takeException(), isNull);
    },
  );

  // The Key numbers row is sized from the numbers as they stand each frame,
  // the same value the panel draws from, so no tile count overflows it on a
  // phone, while loading or after.
  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('three key numbers fit their row at $width, scale $scale', (
        tester,
      ) async {
        await pumpHome(
          tester,
          width: width,
          textScale: scale,
          keyNumbers: const HomeKeyNumbers(
            careerDives: 412,
            careerTimeSeconds: 386 * 3600,
            daysSinceLastDive: 12,
            lastDiveId: 'd',
            lastDiveSite: 'Salt Pier',
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Last dive', skipOffstage: false), findsOneWidget);
      });
    }
  }

  group('welcome banner', () {
    Future<void> scrollDown(WidgetTester tester) async {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      // Long enough for the overscroll stretch to settle; the ocean never
      // stops animating, so pumpAndSettle would not return.
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    for (final width in [390.0, 1280.0]) {
      testWidgets('the welcome banner and a lights row under it at $width', (
        tester,
      ) async {
        await pumpHome(tester, width: width, height: 900);
        expect(find.byType(HeroHeader), findsOneWidget);
        expect(find.textContaining(RegExp('^Good ')), findsOneWidget);
        // The lights sit in their own row, under the ocean.
        final row = find.byType(HomeLightsRow);
        expect(row, findsOneWidget);
        expect(
          find.descendant(of: row, matching: find.byType(HomeLightChip)),
          findsWidgets,
        );
        expect(
          find.descendant(
            of: find.byType(OceanBackground),
            matching: find.byType(HomeLightChip),
          ),
          findsNothing,
        );
        // Straight under the banner, and the first panel straight under
        // the lights: the lights' 44-point hit areas are the only gap.
        final banner = tester.getRect(find.byType(OceanBackground));
        final rowRect = tester.getRect(row);
        expect(rowRect.top, moreOrLessEquals(banner.bottom));
        final keys = tester.getRect(find.byType(KeyNumbersPanel));
        expect(keys.top - rowRect.bottom, moreOrLessEquals(2));
      });
    }

    for (final width in [390.0, 1280.0]) {
      testWidgets('the banner has no + menu at $width', (tester) async {
        await pumpHome(tester, width: width, height: 900);
        expect(
          find.descendant(
            of: find.byType(HeroHeader),
            matching: find.byIcon(Icons.add),
          ),
          findsNothing,
        );
        expect(find.byTooltip('Quick actions'), findsNothing);
      });
    }

    for (final width in [390.0, 1280.0]) {
      testWidgets('the lights start at the left edge at $width', (
        tester,
      ) async {
        // One light, so the row has room to show where it starts.
        await pumpHome(
          tester,
          width: width,
          height: 900,
          settings: AppSettings(
            hiddenHomeChips: {
              for (final t in HomeChipType.values)
                if (t != HomeChipType.lastDive) t.name,
            },
          ),
        );
        final banner = tester.getRect(find.byType(OceanBackground));
        final first = tester.getRect(
          find
              .descendant(
                of: find.byType(HomeLightsRow),
                matching: find.byType(HomeLightChip),
              )
              .first,
        );
        // Under the banner's left edge, not centred under it.
        expect(first.left - banner.left, lessThan(12));
      });
    }

    testWidgets('the Quick Actions card sits at the top right on desktop', (
      tester,
    ) async {
      await pumpHome(tester, width: 1280, height: 1600);
      final card = find.byType(QuickActionsCard, skipOffstage: false);
      expect(card, findsOneWidget);
      final keys = tester.getRect(find.byType(KeyNumbersPanel));
      final rect = tester.getRect(card);
      // The first row under the key numbers, at its right edge.
      expect(rect.top, greaterThan(keys.bottom));
      expect(rect.top - keys.bottom, lessThan(24));
      expect(keys.right - rect.right, lessThan(4));
      expect(rect.left, greaterThan(keys.center.dx));
    });

    testWidgets('with every light hidden and nothing loud, no empty row', (
      tester,
    ) async {
      await pumpHome(
        tester,
        width: 1280,
        height: 900,
        settings: AppSettings(
          hiddenHomeChips: {for (final t in HomeChipType.values) t.name},
        ),
      );
      expect(find.byType(HomeLightsRow), findsNothing);
      // The panels keep their usual 12-point gap under the banner.
      final banner = tester.getRect(find.byType(OceanBackground));
      final keys = tester.getRect(find.byType(KeyNumbersPanel));
      expect(keys.top - banner.bottom, moreOrLessEquals(12));
    });

    testWidgets('a screen reader names the welcome banner', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpHome(tester, width: 1280, height: 900);
      expect(
        find.bySemanticsLabel(RegExp('^Dashboard greeting banner')),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('the banner stays whole at the top when the page scrolls', (
      tester,
    ) async {
      await pumpHome(tester, width: 1280, height: 700);
      final before = tester.getRect(find.byType(HeroHeader));
      await scrollDown(tester);
      expect(tester.getRect(find.byType(HeroHeader)), before);
      expect(find.byType(HomeLightChip).hitTestable(), findsWidgets);
    });

    for (final width in [320.0, 1280.0]) {
      testWidgets('a hidden safety light stays tappable after scrolling at '
          '$width', (tester) async {
        await pumpHome(
          tester,
          width: width,
          height: 700,
          settings: AppSettings(
            hiddenHomeChips: {for (final t in HomeChipType.values) t.name},
          ),
          gauges: DashboardGauges(
            hasGear: true,
            insurance: DiverInsurance(
              provider: 'DAN',
              expiryDate: DateTime(2020),
            ),
            noFlyStatus: null,
            daysSinceLastDive: 12,
          ),
        );
        await scrollDown(tester);
        final insurance = find.byWidgetPredicate(
          (w) => w is HomeLightChip && w.light.type == HomeChipType.insurance,
        );
        expect(insurance.hitTestable(), findsOneWidget);
      });
    }

    testWidgets('the retry light shows when the lights fail to load', (
      tester,
    ) async {
      await pumpHome(tester, width: 1280, height: 900, gaugesFail: true);
      expect(find.text('Status unavailable - tap to retry'), findsOneWidget);
    });

    for (final textScale in [1.0, 2.0]) {
      testWidgets('banner fits a 320 pt phone at text scale $textScale', (
        tester,
      ) async {
        await pumpHome(
          tester,
          width: 320,
          height: 800,
          textScale: textScale,
          dives: 15000,
          diver: Diver(
            id: 'long',
            name: 'Maximiliana-Alexandrina Wolfeschlegelstein',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        );
        expect(tester.takeException(), isNull);
        await scrollDown(tester);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('empty states', () {
    Finder actionsOutsideFirstDive() => find.byWidgetPredicate(
      (w) => w is FilledButton || w is ButtonStyleButton,
      skipOffstage: false,
    );

    // A layout with both panels that can invite an action.
    const withBuddies = AppSettings(
      homePanelOrder: ['keyNumbers', 'gearService', 'topBuddies'],
    );
    final noGearNoBuddies = [
      homeHasGearProvider.overrideWith((ref) async => false),
      allBuddiesProvider.overrideWith((ref) async => <Buddy>[]),
    ];

    testWidgets('the layout offers both actions once there are dives', (
      tester,
    ) async {
      await pumpHome(tester, settings: withBuddies, extra: noGearNoBuddies);
      expect(find.text('Add gear', skipOffstage: false), findsOneWidget);
      expect(find.text('Add a buddy', skipOffstage: false), findsOneWidget);
    });

    testWidgets('empty log shows no actions on dive-driven panels', (
      tester,
    ) async {
      await pumpHome(
        tester,
        dives: 0,
        settings: withBuddies,
        extra: noGearNoBuddies,
      );
      expect(find.text('Add gear', skipOffstage: false), findsNothing);
      expect(find.text('Add a buddy', skipOffstage: false), findsNothing);
      final buttons = actionsOutsideFirstDive().evaluate().where(
        (e) =>
            e.findAncestorWidgetOfExactType<FirstDivePanel>() == null &&
            e.findAncestorWidgetOfExactType<HomePanel>() != null,
      );
      expect(buttons, isEmpty);
    });

    testWidgets('with dives, the gear panel invites the diver to add gear', (
      tester,
    ) async {
      await pumpHome(
        tester,
        extra: [homeHasGearProvider.overrideWith((ref) async => false)],
      );
      expect(find.text('Add gear', skipOffstage: false), findsOneWidget);
    });
  });

  testWidgets('nothing stored shows the header and the Balanced panels', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(find.byType(HeroHeader), findsOneWidget);
    expect(find.byType(KeyNumbersPanel, skipOffstage: false), findsOneWidget);
    expect(find.byType(RecentDivesPanel, skipOffstage: false), findsOneWidget);
    expect(find.text('Gas mix', skipOffstage: false), findsOneWidget);
    // Not in Balanced.
    expect(find.text('Top buddies', skipOffstage: false), findsNothing);
  });

  testWidgets('a hidden panel is absent and its data is never read', (
    tester,
  ) async {
    await pumpHome(
      tester,
      settings: const AppSettings(
        homePanelOrder: ['keyNumbers', 'onThisDay', 'gasMix', 'recentDives'],
        hiddenHomePanels: {'onThisDay', 'gasMix'},
      ),
    );
    expect(find.text('Gas mix', skipOffstage: false), findsNothing);
    expect(builds['gasMix'], isNull);
    expect(builds['onThisDay'], isNull);
    expect(find.byType(RecentDivesPanel, skipOffstage: false), findsOneWidget);
  });

  testWidgets('conditional panels with nothing to show leave no box', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(find.byType(OnThisDayPanel, skipOffstage: false), findsNothing);
    expect(find.byType(PhotosPanel, skipOffstage: false), findsNothing);
    expect(find.byType(PreDivePanel, skipOffstage: false), findsNothing);
  });

  testWidgets('a conditional panel with content appears', (tester) async {
    await pumpHome(
      tester,
      onThisDay: [
        Dive(
          id: 'old',
          dateTime: DateTime.utc(2024, 11, 20),
          site: const DiveSite(id: 'b', name: 'Blue Hole'),
        ),
      ],
    );
    expect(find.byType(OnThisDayPanel, skipOffstage: false), findsOneWidget);
  });

  testWidgets('a hidden key numbers panel loads nothing', (tester) async {
    final layout = homeLayoutForPreset(
      HomeLayoutPreset.balanced,
    ).withPanelEnabled(HomePanelType.keyNumbers, false);
    await pumpHome(
      tester,
      settings: AppSettings(
        homePanelOrder: layout.orderNames,
        hiddenHomePanels: layout.hiddenNames,
      ),
    );
    expect(find.byType(KeyNumbersPanel, skipOffstage: false), findsNothing);
    expect(builds['keyNumbers'], isNull);
  });

  testWidgets('with every tile off the key numbers row is absent', (
    tester,
  ) async {
    await pumpHome(
      tester,
      settings: AppSettings(
        hiddenHomeKeyNumbers: {for (final t in HomeKeyNumber.values) t.name},
      ),
    );
    expect(find.byType(KeyNumbersPanel, skipOffstage: false), findsNothing);
  });

  testWidgets('the first-dive panel fits a 320 phone at text scale 2', (
    tester,
  ) async {
    await pumpHome(tester, dives: 0, width: 320, height: 4000, textScale: 2);
    expect(find.byType(FirstDivePanel, skipOffstage: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no dives and every panel hidden still offers a first dive', (
    tester,
  ) async {
    await pumpHome(
      tester,
      dives: 0,
      settings: AppSettings(
        // Saved after Quick Actions was placed, so what is hidden stays so.
        homeQuickActionsPlaced: true,
        homePanelOrder: [for (final p in HomePanelType.values) p.name],
        hiddenHomePanels: {for (final p in HomePanelType.values) p.name},
      ),
    );
    expect(find.byType(FirstDivePanel, skipOffstage: false), findsOneWidget);
  });

  testWidgets('with key numbers hidden the first-dive panel leads', (
    tester,
  ) async {
    final layout = homeLayoutForPreset(
      HomeLayoutPreset.balanced,
    ).withPanelEnabled(HomePanelType.keyNumbers, false);
    await pumpHome(
      tester,
      dives: 0,
      settings: AppSettings(
        homePanelOrder: layout.orderNames,
        hiddenHomePanels: layout.hiddenNames,
      ),
    );
    final first = tester.getRect(find.byType(FirstDivePanel));
    final dives = tester.getRect(
      find.byType(RecentDivesPanel, skipOffstage: false),
    );
    expect(first.top, lessThan(dives.top));
    expect(
      tester.getRect(find.text('Recent outings')).top,
      greaterThan(first.top),
    );
  });

  testWidgets('a diver with no dives sees the first-dive panel', (
    tester,
  ) async {
    await pumpHome(tester, dives: 0);
    expect(find.byType(FirstDivePanel, skipOffstage: false), findsOneWidget);
  });

  testWidgets('all panels hidden keeps the header and the customise link', (
    tester,
  ) async {
    await pumpHome(
      tester,
      settings: AppSettings(
        // Saved after Quick Actions was placed, so what is hidden stays so.
        homeQuickActionsPlaced: true,
        homePanelOrder: [for (final p in HomePanelType.values) p.name],
        hiddenHomePanels: {for (final p in HomePanelType.values) p.name},
      ),
    );
    expect(find.byType(HeroHeader), findsOneWidget);
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l10n.dashboard_allHidden_customize), findsOneWidget);
  });

  testWidgets('panels on but with nothing to show never claim to be hidden', (
    tester,
  ) async {
    // Only On this day is on, and today it has nothing.
    await pumpHome(
      tester,
      settings: AppSettings(
        // Saved after Quick Actions was placed, so what is hidden stays so.
        homeQuickActionsPlaced: true,
        homePanelOrder: [for (final p in HomePanelType.values) p.name],
        hiddenHomePanels: {
          for (final p in HomePanelType.values)
            if (p != HomePanelType.onThisDay) p.name,
        },
      ),
    );
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l10n.dashboard_allHidden_message), findsOneWidget);
    expect(find.textContaining('hidden'), findsNothing);
    expect(find.textContaining('cards'), findsNothing);
  });

  testWidgets('demo mode puts its card above the panels', (tester) async {
    await pumpHome(tester, demo: true);
    final demo = tester.getRect(find.byType(DemoModeDashboardCard));
    final keys = tester.getRect(find.byType(KeyNumbersPanel));
    expect(demo.top, lessThan(keys.top));
  });

  // Issue #4881: the species model offer heads the page, under demo mode's
  // way out and above the panels.
  testWidgets('Home holds the species model banner slot under the demo card', (
    tester,
  ) async {
    // Shown, so it has a size: a hidden banner is a zero-height sliver,
    // which the finder skips as offstage.
    await pumpHome(
      tester,
      demo: true,
      extra: [
        homeSpeciesBannerProvider.overrideWithValue(true),
        speciesDownloadPromptProvider.overrideWithValue(true),
      ],
    );
    final slot = tester.getRect(find.byType(HomeSpeciesBanner));
    expect(slot.height, greaterThan(0));
    final demo = tester.getRect(find.byType(DemoModeDashboardCard));
    final keys = tester.getRect(find.byType(KeyNumbersPanel));
    expect(slot.top, greaterThanOrEqualTo(demo.bottom));
    expect(slot.bottom, lessThanOrEqualTo(keys.top));
  });

  testWidgets('pull to refresh refetches', (tester) async {
    await pumpHome(tester);
    final before = builds['stats'] ?? 0;
    final indicator = tester.state<RefreshIndicatorState>(
      find.byType(RefreshIndicator),
    );
    unawaited(indicator.show());
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(builds['stats'], greaterThan(before));
  });

  for (final width in [320.0, 390.0, 799.0, 800.0, 1199.0, 1200.0, 1600.0]) {
    testWidgets('every panel on: no layout error at $width wide', (
      tester,
    ) async {
      await pumpHome(
        tester,
        width: width,
        settings: AppSettings(
          homePanelOrder: [for (final p in HomePanelType.values) p.name],
          hiddenHomePanels: const {},
          hiddenHomeKeyNumbers: const {},
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('every panel on: no overflow at text scale 2 on a phone', (
    tester,
  ) async {
    await pumpHome(
      tester,
      width: 390,
      height: 6000,
      textScale: 2,
      settings: AppSettings(
        homePanelOrder: [for (final p in HomePanelType.values) p.name],
        hiddenHomePanels: const {},
        hiddenHomeKeyNumbers: const {},
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('page order: banner, demo card, panels', (tester) async {
    await pumpHome(tester, width: 1280, height: 1600, demo: true);
    final demo = tester.getRect(find.byType(DemoModeDashboardCard));
    final banner = tester.getRect(find.byType(HeroHeader));
    final keys = tester.getRect(find.byType(KeyNumbersPanel));
    // The pinned banner heads the page; demo mode's way out heads the
    // scrolling part under it.
    expect(banner.bottom, lessThanOrEqualTo(demo.top));
    expect(demo.bottom, lessThanOrEqualTo(keys.top));
  });
}
