import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/presentation/widgets/ocean_background.dart';
import 'package:submersion/features/dashboard/presentation/panels/key_numbers_panel.dart';
import 'package:submersion/features/dashboard/presentation/providers/gauge_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_lights.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dashboard/presentation/widgets/quick_actions_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/demo_mode/presentation/widgets/demo_exit_entries.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_download_prompt_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/home_species_banner.dart';

import 'home_page_harness.dart';

/// The drawn box of a card under [of]: its Material, inside any margin.
Rect _box(WidgetTester tester, Finder of) => tester.getRect(
  find.descendant(of: of, matching: find.byType(Material)).first,
);

final _progress = speciesBatchProgressProvider.overrideWithValue(
  const SpeciesBatchProgress(
    diveNumber: 1,
    diveCount: 55,
    itemsDone: 3,
    itemsTotal: 435,
  ),
);

final _newMedia = speciesNewMediaProvider.overrideWith(
  (ref) async => const SpeciesNewMedia(diveIds: ['d1'], items: 12),
);

/// The gap between the panels' rows, which every card above them keeps too
/// (issue #5405: the cards had the page's 12-point gutter instead).
const _panelGap = 8.0;

final _banner = [
  homeSpeciesBannerProvider.overrideWithValue(true),
  speciesDownloadPromptProvider.overrideWithValue(true),
];

/// Issue #5405: the cards above Home's panels keep the panels' gutters and
/// gaps, and every panel fills its slot in the grid.
void main() {
  for (final width in [390.0, 1280.0]) {
    testWidgets('the species progress card lines up with the panels at '
        '$width', (tester) async {
      await pumpHome(tester, width: width, height: 1600, extra: [_progress]);
      final card = _box(
        tester,
        find.byKey(const ValueKey('species_batch_progress')),
      );
      final keys = tester.getRect(find.byType(KeyNumbersPanel));
      final lights = tester.getRect(find.byType(HomeLightsRow));
      // The panels' own gap under it, not the 2 points left under the
      // lights, whose hit areas make the rest of the gap.
      expect(keys.top - card.bottom, moreOrLessEquals(_panelGap));
      expect(card.top - lights.bottom, moreOrLessEquals(2));
      expect(card.left, moreOrLessEquals(keys.left));
      expect(card.right, moreOrLessEquals(keys.right));
    });
  }

  testWidgets('stacked cards above the panels keep one gap between each', (
    tester,
  ) async {
    await pumpHome(
      tester,
      height: 1600,
      demo: true,
      extra: [_progress, _newMedia],
    );
    final demo = _box(tester, find.byType(DemoModeDashboardCard));
    final media = _box(tester, find.byKey(const ValueKey('species_new_media')));
    final progress = _box(
      tester,
      find.byKey(const ValueKey('species_batch_progress')),
    );
    final keys = tester.getRect(find.byType(KeyNumbersPanel));
    final lights = tester.getRect(find.byType(HomeLightsRow));
    expect(demo.top - lights.bottom, moreOrLessEquals(2));
    expect(media.top - demo.bottom, moreOrLessEquals(_panelGap));
    expect(progress.top - media.bottom, moreOrLessEquals(_panelGap));
    expect(keys.top - progress.bottom, moreOrLessEquals(_panelGap));
    for (final card in [demo, media, progress]) {
      expect(card.left, moreOrLessEquals(keys.left));
      expect(card.right, moreOrLessEquals(keys.right));
    }
  });

  testWidgets('the species model banner leaves the gap above the panels', (
    tester,
  ) async {
    await pumpHome(tester, height: 1600, extra: _banner);
    final banner = _box(tester, find.byType(HomeSpeciesBanner));
    final keys = tester.getRect(find.byType(KeyNumbersPanel));
    expect(banner.height, greaterThan(0));
    // A banner: edge to edge, unlike the cards.
    expect(banner.left, moreOrLessEquals(0));
    expect(banner.width, moreOrLessEquals(1280));
    expect(keys.top - banner.bottom, moreOrLessEquals(_panelGap));
  });

  // The banner has no gap above it of its own: the one above comes from the
  // header's spacer, the one below from the banner, so a card under it still
  // sits one gap away.
  testWidgets('the species model banner keeps one gap to a card under it', (
    tester,
  ) async {
    await pumpHome(tester, height: 1600, extra: [..._banner, _newMedia]);
    final banner = _box(tester, find.byType(HomeSpeciesBanner));
    final media = _box(tester, find.byKey(const ValueKey('species_new_media')));
    final keys = tester.getRect(find.byType(KeyNumbersPanel));
    final lights = tester.getRect(find.byType(HomeLightsRow));
    expect(banner.top - lights.bottom, moreOrLessEquals(2));
    expect(media.top - banner.bottom, moreOrLessEquals(_panelGap));
    expect(keys.top - media.bottom, moreOrLessEquals(_panelGap));
  });

  // The header keeps the page's 12-point margin under it, like the one above
  // and beside it; only the gaps between stacked boxes are the panels' 8.
  testWidgets('with no lights, a card sits the page gap under the banner', (
    tester,
  ) async {
    await pumpHome(
      tester,
      height: 1600,
      extra: [_progress],
      settings: AppSettings(
        hiddenHomeChips: {for (final t in HomeChipType.values) t.name},
      ),
    );
    expect(find.byType(HomeLightsRow), findsNothing);
    final banner = tester.getRect(find.byType(OceanBackground));
    final card = _box(
      tester,
      find.byKey(const ValueKey('species_batch_progress')),
    );
    final keys = tester.getRect(find.byType(KeyNumbersPanel));
    expect(card.top - banner.bottom, moreOrLessEquals(12));
    expect(keys.top - card.bottom, moreOrLessEquals(_panelGap));
  });

  // Pins _panelGap to the grid, so the cards' gap cannot drift from the one
  // between the panels' rows.
  testWidgets('the panels\' rows sit the panel gap apart', (tester) async {
    await pumpHome(tester, width: 1280, height: 1600);
    final keys = tester.getRect(find.byType(KeyNumbersPanel));
    final below = tester
        .widgetList<HomePanel>(find.byType(HomePanel))
        .map((p) => tester.getRect(find.byWidget(p)))
        .where((r) => r.top > keys.bottom)
        .map((r) => r.top)
        .reduce((a, b) => a < b ? a : b);
    expect(below - keys.bottom, moreOrLessEquals(_panelGap));
  });

  testWidgets('Quick Actions fills its slot, level with its row', (
    tester,
  ) async {
    await pumpHome(tester, width: 1280, height: 1600);
    final slot = tester.getRect(find.byType(QuickActionsCard));
    final card = _box(tester, find.byType(QuickActionsCard));
    expect(card.top, moreOrLessEquals(slot.top));
    expect(card.bottom, moreOrLessEquals(slot.bottom));
    // The panels beside it in its row share its top and bottom.
    final neighbours =
        [
              for (final e in find.byType(HomePanel).evaluate())
                tester.getRect(find.byElementPredicate((x) => identical(x, e))),
            ]
            .where(
              (r) =>
                  r.right <= slot.left &&
                  r.top < slot.bottom &&
                  r.bottom > slot.top,
            )
            .toList();
    expect(neighbours, isNotEmpty);
    for (final r in neighbours) {
      expect(r.top, moreOrLessEquals(card.top));
      expect(r.bottom, moreOrLessEquals(card.bottom));
    }
  });
}
