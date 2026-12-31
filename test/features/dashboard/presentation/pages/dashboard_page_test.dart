import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/presentation/widgets/ocean_background.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/dashboard/presentation/home_panels.dart';
import 'package:submersion/features/dashboard/presentation/home_presets.dart';
import 'package:submersion/features/dashboard/presentation/panels/conditional_panels.dart';
import 'package:submersion/features/dashboard/presentation/panels/first_dive_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/key_numbers_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/passport_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/recent_dives_panel.dart';
import 'package:submersion/features/dashboard/presentation/providers/gauge_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_header.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_light_chip.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_lights.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dashboard/presentation/widgets/quick_actions_card.dart';
import 'package:submersion/features/demo_mode/presentation/widgets/demo_exit_entries.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_download_prompt_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/home_species_banner.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import 'home_page_harness.dart';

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
            lastDiveTitle: 'Salt Pier',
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

  testWidgets('the first-dive panel ends under its buttons (issue #5818)', (
    tester,
  ) async {
    await pumpHome(tester, dives: 0);
    final card = tester.getRect(
      find.descendant(
        of: find.byType(FirstDivePanel),
        matching: find.byType(Card),
      ),
    );
    final button = tester.getRect(
      find.descendant(
        of: find.byType(FirstDivePanel),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(card.bottom - button.bottom, lessThanOrEqualTo(16));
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

  testWidgets('pull to refresh rereads the headline tiles\' graphics', (
    tester,
  ) async {
    var runtimes = 0;
    var depths = 0;
    var days = 0;
    await pumpHome(
      tester,
      height: 900,
      extra: [
        homeRecentRuntimesProvider.overrideWith((ref) async {
          runtimes++;
          return const <double>[];
        }),
        homeRecentDepthsProvider.overrideWith((ref) async {
          depths++;
          return const <double>[];
        }),
        homeRecentDaysProvider.overrideWith((ref) async {
          days++;
          return const <int>[];
        }),
      ],
    );
    // The harness fakes the numbers, so stand in for them as the reader.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(KeyNumbersPanel)),
    );
    for (final source in [
      homeRecentRuntimesProvider,
      homeRecentDepthsProvider,
      homeRecentDaysProvider,
    ]) {
      final reader = container.listen(source, (_, _) {});
      addTearDown(reader.close);
    }
    await tester.pump();
    expect((runtimes, depths, days), (1, 1, 1));
    final indicator = tester.state<RefreshIndicatorState>(
      find.byType(RefreshIndicator),
    );
    unawaited(indicator.show());
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect((runtimes, depths, days), (2, 2, 2));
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

  group('the passport panel', () {
    final on = AppSettings(
      homeQuickActionsPlaced: true,
      homePanelOrder: [for (final p in HomePanelType.values) p.name],
      hiddenHomePanels: {
        for (final p in HomePanelType.values)
          if (p != HomePanelType.passport && p != HomePanelType.recentDives)
            p.name,
      },
    );
    Override cards(int count, {bool shown = true}) =>
        certificationMetadataProvider.overrideWith(
          (ref) async => [
            for (var i = 0; i < count; i++)
              Certification(
                id: '$i',
                name: 'Card $i',
                agency: 'padi',
                level: 'nitrox',
                showInPassport: shown,
                createdAt: DateTime(2020),
                updatedAt: DateTime(2020),
              ),
          ],
        );

    testWidgets('spans the page and shows every card, on any width', (
      tester,
    ) async {
      for (final width in [390.0, 800.0, 1280.0]) {
        await pumpHome(tester, width: width, settings: on, extra: [cards(20)]);
        final panel = tester.getRect(find.byType(PassportPanel));
        expect(panel.width, closeTo(width - 24, 0.01));
        for (var i = 0; i < 20; i++) {
          final card = tester.getRect(find.text('Card $i'));
          expect(card.bottom, lessThan(panel.bottom), reason: '$width: $i');
        }
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('is left out without a card to show', (tester) async {
      await pumpHome(tester, settings: on, extra: [cards(2, shown: false)]);
      expect(find.byType(PassportPanel), findsNothing);
      expect(find.byType(RecentDivesPanel), findsOneWidget);
    });

    testWidgets('is off until the diver turns it on', (tester) async {
      await pumpHome(tester, extra: [cards(2)]);
      expect(find.byType(PassportPanel, skipOffstage: false), findsNothing);
    });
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
