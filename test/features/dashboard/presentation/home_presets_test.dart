import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dashboard/presentation/home_layout.dart';
import 'package:submersion/features/dashboard/presentation/home_panels.dart';
import 'package:submersion/features/dashboard/presentation/home_presets.dart';

void main() {
  test('each preset lists known panels once, key numbers first', () {
    for (final p in HomeLayoutPreset.values) {
      final panels = homePresetPanels(p);
      expect(panels.toSet().length, panels.length, reason: '$p');
      expect(panels.first, HomePanelType.keyNumbers, reason: '$p');
    }
  });

  test('presets differ from one another', () {
    final lists = HomeLayoutPreset.values.map(homePresetPanels).toList();
    for (var i = 0; i < lists.length; i++) {
      for (var j = i + 1; j < lists.length; j++) {
        expect(lists[i], isNot(lists[j]));
      }
    }
  });

  test('a preset layout holds every panel once, others hidden', () {
    for (final p in HomeLayoutPreset.values) {
      final layout = homeLayoutForPreset(p);
      expect(layout.order.toSet(), HomePanelType.values.toSet());
      expect(layout.order.length, HomePanelType.values.length);
      expect(layout.visible, homePresetPanels(p));
    }
  });

  test('matchingPreset finds each preset from its own layout', () {
    for (final p in HomeLayoutPreset.values) {
      expect(matchingPreset(homeLayoutForPreset(p)), p);
    }
  });

  test('nothing stored resolves to Balanced', () {
    final layout = resolveHomeLayout(
      storedOrder: null,
      storedHidden: null,
      legacyHiddenCards: const {},
    );
    expect(layout.visible, homePresetPanels(HomeLayoutPreset.balanced));
    expect(matchingPreset(layout), HomeLayoutPreset.balanced);
  });

  test('a card hidden before the upgrade stays hidden', () {
    final layout = resolveHomeLayout(
      storedOrder: null,
      storedHidden: null,
      legacyHiddenCards: const {'photoRibbon', 'hero', 'milestones'},
    );
    expect(layout.visible, isNot(contains(HomePanelType.photoRibbon)));
    expect(layout.visible, contains(HomePanelType.recentDives));
    expect(matchingPreset(layout), isNull);
  });

  test('unknown and duplicate names are dropped, missing panels hidden', () {
    final layout = resolveHomeLayout(
      storedOrder: const ['recentDives', 'bogus', 'recentDives', 'keyNumbers'],
      storedHidden: const {'bogus'},
      legacyHiddenCards: const {},
    );
    expect(layout.order.toSet(), HomePanelType.values.toSet());
    expect(layout.order.length, HomePanelType.values.length);
    expect(layout.visible, [
      HomePanelType.recentDives,
      HomePanelType.keyNumbers,
    ]);
  });

  test('a panel missing from the stored order is slotted after its '
      'nearest earlier neighbour', () {
    final stored = homeLayoutForPreset(HomeLayoutPreset.balanced).order
        .where((p) => p != HomePanelType.gearService)
        .map((p) => p.name)
        .toList();
    final layout = resolveHomeLayout(
      storedOrder: stored,
      storedHidden: const {},
      legacyHiddenCards: const {},
    );
    final i = layout.order.indexOf(HomePanelType.gearService);
    // Recent outings is gear service's nearest earlier panel in the enum.
    expect(layout.order[i - 1], HomePanelType.recentOutings);
    expect(layout.hidden, contains(HomePanelType.gearService));
  });

  test('a stored layout ignores the legacy hidden cards', () {
    final layout = resolveHomeLayout(
      storedOrder: homeLayoutForPreset(
        HomeLayoutPreset.balanced,
      ).order.map((p) => p.name).toList(),
      storedHidden: const {},
      legacyHiddenCards: const {'recentDives'},
    );
    expect(layout.visible, contains(HomePanelType.recentDives));
  });

  test('withPanelEnabled and withOrder keep every panel exactly once', () {
    final base = homeLayoutForPreset(HomeLayoutPreset.balanced);
    final off = base.withPanelEnabled(HomePanelType.recentDives, false);
    expect(off.visible, isNot(contains(HomePanelType.recentDives)));
    final on = off.withPanelEnabled(HomePanelType.sacTrend, true);
    expect(on.visible, contains(HomePanelType.sacTrend));
    final moved = on.withOrder(on.order.reversed.toList());
    expect(moved.order.first, on.order.last);
    expect(moved.hidden, on.hidden);
  });

  test('an order with no known panel falls back to Balanced', () {
    for (final stored in [
      null,
      const <String>[],
      const ['bogus', 'nope'],
    ]) {
      final layout = resolveHomeLayout(
        storedOrder: stored,
        storedHidden: const {'sacTrend'},
        legacyHiddenCards: const {},
      );
      expect(layout.visible, homePresetPanels(HomeLayoutPreset.balanced));
    }
  });

  test('the passport panel is off in every preset', () {
    for (final preset in HomeLayoutPreset.values) {
      expect(
        homeLayoutForPreset(preset).hidden,
        contains(HomePanelType.passport),
        reason: preset.name,
      );
    }
  });

  group('recent outings (issue #4898)', () {
    const waiting = [
      HomePanelType.waitingForDownload,
      HomePanelType.preDive,
      HomePanelType.activeCourses,
    ];

    test('Balanced leads with recent outings in place of the calendar', () {
      final panels = homePresetPanels(HomeLayoutPreset.balanced);
      expect(panels.sublist(0, 5), [
        HomePanelType.keyNumbers,
        ...waiting,
        HomePanelType.recentOutings,
      ]);
      expect(panels, isNot(contains(HomePanelType.activityCalendar)));
      // Quick Actions shares the outings row at its right; gear follows.
      expect(panels.sublist(5, 7), [
        HomePanelType.quickActions,
        HomePanelType.gearService,
      ]);
    });

    test('Logbook leads with recent outings, then latest vs average', () {
      final panels = homePresetPanels(HomeLayoutPreset.logbook);
      expect(panels.sublist(0, 7), [
        HomePanelType.keyNumbers,
        ...waiting,
        HomePanelType.recentOutings,
        HomePanelType.quickActions,
        HomePanelType.latestVsAverage,
      ]);
    });

    test('Trends keeps the calendar and Ready is unchanged', () {
      expect(
        homePresetPanels(HomeLayoutPreset.trends),
        allOf(
          contains(HomePanelType.activityCalendar),
          isNot(contains(HomePanelType.recentOutings)),
        ),
      );
      expect(
        homePresetPanels(HomeLayoutPreset.ready),
        isNot(contains(HomePanelType.recentOutings)),
      );
    });

    for (final preset in [
      HomeLayoutPreset.balanced,
      HomeLayoutPreset.logbook,
    ]) {
      test('on desktop the outings row is full in ${preset.name}', () {
        // With nothing waiting on the diver, as on most days.
        final visible = [
          for (final p in homePresetPanels(preset))
            if (!homePanelSpec(p).conditional) p,
        ];
        final row = packHomeRows(
          visible,
          HomeWidthTier.desktop,
        ).firstWhere((r) => r.panels.contains(HomePanelType.recentOutings));
        expect(row.panels, hasLength(2));
        expect(row.units.fold(0, (a, b) => a + b), homeRowUnits);
      });
    }
  });

  group('quick actions at the top right', () {
    /// The rows a desktop shows when no "only when relevant" panel has
    /// anything to say.
    List<HomeRow> desktopRows(List<HomePanelType> visible) => packHomeRows([
      for (final p in visible)
        if (!homePanelSpec(p).conditional) p,
    ], HomeWidthTier.desktop);

    test('every preset closes its first row under key numbers with it', () {
      for (final preset in HomeLayoutPreset.values) {
        final rows = desktopRows(homePresetPanels(preset));
        expect(rows.first.panels, [HomePanelType.keyNumbers]);
        expect(
          rows[1].panels.last,
          HomePanelType.quickActions,
          reason: preset.name,
        );
      }
    });

    test('a fresh install shows it, even if an old Home hid the card', () {
      final layout = resolveHomeLayout(
        storedOrder: null,
        storedHidden: null,
        legacyHiddenCards: const {'quickActions'},
      );
      expect(layout.visible, contains(HomePanelType.quickActions));
    });

    test('a saved preset layout gets it once and is still that preset', () {
      // Balanced as saved before Quick Actions joined it.
      final old = [
        for (final p in homePresetPanels(HomeLayoutPreset.balanced))
          if (p != HomePanelType.quickActions) p,
      ];
      final layout = resolveHomeLayout(
        storedOrder: [
          for (final p in HomePanelType.values)
            if (p != HomePanelType.quickActions) p.name,
        ]..sort((a, b) => _rank(old, a).compareTo(_rank(old, b))),
        storedHidden: {
          for (final p in HomePanelType.values)
            if (!old.contains(p)) p.name,
        },
        legacyHiddenCards: const {},
        quickActionsPlaced: false,
      );
      expect(layout.visible, contains(HomePanelType.quickActions));
      expect(matchingPreset(layout), HomeLayoutPreset.balanced);
    });

    test('a custom layout gets it beside its first content panel', () {
      final layout = resolveHomeLayout(
        storedOrder: [
          HomePanelType.keyNumbers.name,
          HomePanelType.latestProfile.name,
          HomePanelType.recentDives.name,
          HomePanelType.gasMix.name,
        ],
        storedHidden: {HomePanelType.quickActions.name},
        legacyHiddenCards: const {},
        quickActionsPlaced: false,
      );
      expect(layout.visible.take(4), [
        HomePanelType.keyNumbers,
        HomePanelType.latestProfile,
        HomePanelType.quickActions,
        HomePanelType.recentDives,
      ]);
    });

    test('once placed, a diver who hides it keeps it hidden', () {
      final layout = resolveHomeLayout(
        storedOrder: [for (final p in HomePanelType.values) p.name],
        storedHidden: {HomePanelType.quickActions.name},
        legacyHiddenCards: const {},
        quickActionsPlaced: true,
      );
      expect(layout.visible, isNot(contains(HomePanelType.quickActions)));
    });

    test('homePlaceQuickActions follows a full-width first panel', () {
      expect(
        homePlaceQuickActions([
          HomePanelType.keyNumbers,
          HomePanelType.recentSitesMap,
        ]).last,
        HomePanelType.quickActions,
      );
    });
  });
}

int _rank(List<HomePanelType> shown, String name) {
  final i = shown.indexWhere((p) => p.name == name);
  return i == -1
      ? 1000 + HomePanelType.values.indexWhere((p) => p.name == name)
      : i;
}
