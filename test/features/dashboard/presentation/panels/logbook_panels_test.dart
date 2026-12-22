import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/courses/presentation/providers/course_requirement_providers.dart';
import 'package:submersion/features/dashboard/presentation/panels/conditional_panels.dart';
import 'package:submersion/features/dashboard/presentation/panels/first_dive_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/latest_profile_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/latest_vs_average_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/recent_dives_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/species_seen_panel.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/media_ribbon_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_charts.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_draft_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart_host.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_thumbnail_scale_provider.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import 'panel_harness.dart';

Dive _dive(String id, String site, int day, double depth, int minutes) => Dive(
  id: id,
  dateTime: DateTime.utc(2026, 11, day, 10),
  entryTime: DateTime.utc(2026, 11, day, 10),
  runtime: Duration(minutes: minutes),
  maxDepth: depth,
  waterTemp: 27,
  site: DiveSite(id: 's$id', name: site),
);

final _dives = [
  _dive('d3', 'Salt Pier', 8, 18.4, 52),
  _dive('d2', 'Something Special', 7, 22, 48),
  _dive('d1', 'Hilma Hooker', 6, 29.3, 41),
];

void main() {
  group('recent dives', () {
    testWidgets('a row per dive, and a row opens its dive', (tester) async {
      final nav = await pumpPanel(
        tester,
        const RecentDivesPanel(),
        width: 900,
        overrides: [recentDivesProvider.overrideWith((ref) async => _dives)],
      );
      expect(find.text('Salt Pier'), findsOneWidget);
      expect(find.text('Hilma Hooker'), findsOneWidget);
      expect(find.text('DATE'), findsOneWidget);
      await tester.tap(find.text('Something Special'));
      await tester.pumpAndSettle();
      expect(nav.location, '/dives/d2');
    });

    testWidgets('a phone drops the date column', (tester) async {
      await pumpPanel(
        tester,
        const RecentDivesPanel(),
        width: 390,
        overrides: [recentDivesProvider.overrideWith((ref) async => _dives)],
      );
      expect(find.text('DATE'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no dives says so', (tester) async {
      await pumpPanel(
        tester,
        const RecentDivesPanel(),
        overrides: [recentDivesProvider.overrideWith((ref) async => [])],
      );
      expect(find.text('No dives logged yet'), findsOneWidget);
    });
  });

  group('latest profile', () {
    // A dive with a real profile draws the dive page's chart, compact and
    // read-only (issue #5401).
    final profiled = _dives.first.copyWith(
      profile: const [
        DiveProfilePoint(timestamp: 0, depth: 0),
        DiveProfilePoint(timestamp: 600, depth: 18.4),
        DiveProfilePoint(timestamp: 3000, depth: 5),
        DiveProfilePoint(timestamp: 3120, depth: 0),
      ],
    );

    List<Object> chartOverrides(Dive dive) => [
      homeLatestDiveProvider.overrideWith((ref) async => dive),
      diveProvider(dive.id).overrideWith((ref) async => dive),
      diveDataSourcesProvider(
        dive.id,
      ).overrideWith((ref) async => <DiveDataSource>[]),
      sourceProfilesProvider(
        dive.id,
      ).overrideWith((ref) async => <String, SourceProfile>{}),
      gasSwitchesProvider(
        dive.id,
      ).overrideWith((ref) async => <GasSwitchWithTank>[]),
      mediaForDiveProvider(dive.id).overrideWith((ref) async => <MediaItem>[]),
      sourceProfileAnalysisProvider((
        diveId: dive.id,
        sourceId: null,
      )).overrideWith((ref) async => null),
    ];

    testWidgets('draws the compact chart under its summary', (tester) async {
      await pumpPanel(
        tester,
        const LatestProfilePanel(),
        height: 260,
        overrides: chartOverrides(profiled),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Salt Pier'), findsOneWidget);
      final host = tester.widget<DiveProfileChartHost>(
        find.byType(DiveProfileChartHost),
      );
      expect(host.compact, isTrue);
      expect(
        find.ancestor(
          of: find.byType(DiveProfileChartHost),
          matching: find.byType(IgnorePointer),
        ),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    });

    // The chart must not swallow the tap: anywhere on it opens the dive.
    testWidgets('a tap on the chart itself opens the dive', (tester) async {
      final nav = await pumpPanel(
        tester,
        const LatestProfilePanel(),
        height: 260,
        overrides: chartOverrides(profiled),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.tapAt(tester.getCenter(find.byType(DiveProfileChartHost)));
      await tester.pumpAndSettle();
      expect(nav.location, '/dives/d3');
    });

    testWidgets('a dive with one sample says so', (tester) async {
      await pumpPanel(
        tester,
        const LatestProfilePanel(),
        overrides: chartOverrides(
          _dives.first.copyWith(
            profile: const [DiveProfilePoint(timestamp: 0, depth: 3)],
          ),
        ),
      );
      expect(find.text('No profile data for this dive'), findsOneWidget);
      expect(find.byType(DiveProfileChartHost), findsNothing);
    });

    testWidgets('a phone at large text lays out', (tester) async {
      await pumpPanel(
        tester,
        const LatestProfilePanel(),
        width: 390,
        height: 260,
        textScale: 1.5,
        overrides: chartOverrides(profiled),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(DiveProfileChartHost), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('latest against average', () {
    testWidgets('compares with the average when there is one', (tester) async {
      await pumpPanel(
        tester,
        const LatestVsAveragePanel(),
        overrides: [
          recentDivesProvider.overrideWith((ref) async => _dives),
          homeAveragesProvider.overrideWith(
            (ref) async => (
              averages: const HomeAverages(
                maxDepth: 21,
                runtimeSeconds: 2820,
                diveCount: 40,
              ),
              sac: null,
            ),
          ),
          homeSacSeriesProvider.overrideWith((ref) async => []),
        ],
      );
      expect(find.textContaining('avg 21'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a dive with no site goes by its own name', (tester) async {
      final handle = tester.ensureSemantics();
      final unsited = Dive(
        id: 'n1',
        dateTime: DateTime.utc(2026, 11, 9, 21),
        entryTime: DateTime.utc(2026, 11, 9, 21),
        runtime: const Duration(minutes: 40),
        maxDepth: 12,
        name: 'Night drift',
      );
      await pumpPanel(
        tester,
        const LatestVsAveragePanel(),
        overrides: [
          recentDivesProvider.overrideWith((ref) async => [unsited]),
          homeAveragesProvider.overrideWith(
            (ref) async => (
              averages: const HomeAverages(
                maxDepth: 21,
                runtimeSeconds: 2820,
                diveCount: 40,
              ),
              sac: null,
            ),
          ),
          homeSacSeriesProvider.overrideWith((ref) async => []),
        ],
      );
      expect(find.text('Night drift'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Latest dive vs average, Night drift'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('with no averages shows the values alone', (tester) async {
      await pumpPanel(
        tester,
        const LatestVsAveragePanel(),
        overrides: [
          recentDivesProvider.overrideWith((ref) async => _dives),
          homeAveragesProvider.overrideWith(
            (ref) async => (
              averages: const HomeAverages(
                maxDepth: null,
                runtimeSeconds: null,
                diveCount: 0,
              ),
              sac: null,
            ),
          ),
          homeSacSeriesProvider.overrideWith((ref) async => []),
        ],
      );
      expect(find.textContaining('avg'), findsNothing);
      expect(find.textContaining('18.4'), findsOneWidget);
    });
  });

  testWidgets('species seen lately names species and the total', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const SpeciesSeenPanel(),
      overrides: [
        homeRecentSpeciesProvider.overrideWith(
          (ref) async => const [
            SpeciesSighting(id: 'turtle', name: 'Green turtle', diveCount: 6),
            SpeciesSighting(
              id: 'angel',
              name: 'French angelfish',
              diveCount: 5,
            ),
          ],
        ),
        homeSpeciesCountProvider.overrideWith((ref) async => 143),
      ],
    );
    expect(find.text('Green turtle'), findsOneWidget);
    expect(find.text('143 total'), findsOneWidget);
  });

  // Issue #656: built-in species render in the diver's language, and a tie
  // on the cut is broken by the name on screen, not the stored English one.
  testWidgets('species seen lately are named and cut in the locale', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const SpeciesSeenPanel(),
      locale: const Locale('de'),
      overrides: [
        homeRecentSpeciesProvider.overrideWith(
          // The query's order: count, then the stored English name.
          (ref) async => const [
            SpeciesSighting(
              id: 'sp_green_sea_turtle',
              name: 'Green Sea Turtle',
              diveCount: 4,
            ),
            SpeciesSighting(
              id: 'sp_great_white_shark',
              name: 'Great White Shark',
              diveCount: 2,
            ),
            SpeciesSighting(
              id: 'sp_nurse_shark',
              name: 'Nurse Shark',
              diveCount: 2,
            ),
            SpeciesSighting(
              id: 'sp_whale_shark',
              name: 'Whale Shark',
              diveCount: 2,
            ),
          ],
        ),
        homeSpeciesCountProvider.overrideWith((ref) async => 4),
      ],
    );
    expect(find.text('Suppenschildkröte'), findsOneWidget);
    expect(find.text('Atlantischer Ammenhai'), findsOneWidget);
    expect(find.text('Walhai'), findsOneWidget);
    expect(find.text('Weißer Hai'), findsNothing);
    expect(find.text('Whale Shark'), findsNothing);
  });

  testWidgets('the first-dive panel offers to log or import', (tester) async {
    await pumpPanel(tester, const FirstDivePanel(), width: 800);
    expect(find.text('Log or import your first dive'), findsOneWidget);
    expect(find.text('Log Dive'), findsOneWidget);
    expect(find.text('Import'), findsOneWidget);
  });

  testWidgets('on this day names the year and site', (tester) async {
    final nav = await pumpPanel(
      tester,
      const OnThisDayPanel(),
      overrides: [
        onThisDayProvider.overrideWith(
          (ref) async => [
            Dive(
              id: 'old',
              dateTime: DateTime.utc(2024, 11, 20, 9),
              maxDepth: 31.2,
              runtime: const Duration(minutes: 44),
              site: const DiveSite(id: 'bh', name: 'Blue Hole, Dahab'),
            ),
          ],
        ),
      ],
    );
    expect(find.textContaining('Blue Hole, Dahab'), findsOneWidget);
    await tester.tap(find.byType(OnThisDayPanel));
    await tester.pumpAndSettle();
    expect(nav.location, '/dives/old');
  });

  testWidgets('conditional panels with nothing to show build nothing', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const Column(
        children: [
          OnThisDayPanel(),
          ActiveCoursePanel(),
          WaitingForDownloadPanel(),
          PhotosPanel(),
          RecentSitesPanel(),
        ],
      ),
      overrides: [
        onThisDayProvider.overrideWith((ref) async => []),
        activeCoursesProgressProvider.overrideWith((ref) async => []),
        recentSitesProvider.overrideWith((ref) async => []),
        recentMediaProvider.overrideWith((ref) async => <MediaItem>[]),
        draftDivesProvider.overrideWith((ref) async => <Dive>[]),
      ],
    );
    expect(find.byType(InkWell), findsNothing);
  });

  testWidgets('recent dives survive text scale 2 at phone width', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const RecentDivesPanel(),
      width: 360,
      textScale: 2,
      overrides: [recentDivesProvider.overrideWith((ref) async => _dives)],
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'each recent dive row stays its own tap target for screen readers',
    (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPanel(
        tester,
        const RecentDivesPanel(),
        width: 900,
        overrides: [recentDivesProvider.overrideWith((ref) async => _dives)],
      );
      final node = tester.getSemantics(find.text('Something Special'));
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    },
  );

  testWidgets('the photos panel opens the media library', (tester) async {
    final nav = await pumpPanel(
      tester,
      const PhotosPanel(),
      overrides: [
        recentMediaProvider.overrideWith(
          (ref) async => [
            MediaItem(
              id: 'p1',
              mediaType: MediaType.photo,
              sourceType: MediaSourceType.platformGallery,
              filePath: 'p1.jpg',
              takenAt: DateTime(2026, 7, 1),
              createdAt: DateTime(2026, 7, 1),
              updatedAt: DateTime(2026, 7, 1),
            ),
          ],
        ),
      ],
    );
    await tester.tap(find.text('Recent media'));
    await tester.pumpAndSettle();
    expect(nav.location, '/media');
  });

  // Home shows small tiles: each asks for a thumbnail at the library's size
  // step for its tile, in points (the view turns them into pixels), never
  // the full-resolution original.
  testWidgets('recent media decodes thumbnails sized to their tiles', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const PhotosPanel(),
      overrides: [
        recentMediaProvider.overrideWith(
          (ref) async => [
            for (var i = 0; i < 6; i++)
              MediaItem(
                id: 'p$i',
                diveId: 'd1',
                mediaType: MediaType.photo,
                sourceType: MediaSourceType.platformGallery,
                filePath: 'p$i.jpg',
                takenAt: DateTime(2026, 7, 1),
                createdAt: DateTime(2026, 7, 1),
                updatedAt: DateTime(2026, 7, 1),
              ),
          ],
        ),
      ],
    );
    final views = find.byType(MediaItemView);
    expect(views, findsWidgets);
    for (final e in views.evaluate()) {
      final view = e.widget as MediaItemView;
      final tile = tester.getSize(find.byWidget(view));
      expect(view.thumbnail, isTrue);
      expect(view.targetSize, mediaThumbnailDecodeTarget(tile));
    }
  });

  // Issue #5258: each tile is its photo's shape, so nothing is cropped.
  testWidgets('recent media tiles keep each photo and video at its shape', (
    tester,
  ) async {
    MediaItem item(String id, MediaType type, int width, int height) =>
        MediaItem(
          id: id,
          diveId: 'd1',
          mediaType: type,
          sourceType: MediaSourceType.platformGallery,
          filePath: '$id.jpg',
          width: width,
          height: height,
          takenAt: DateTime(2026, 7, 1),
          createdAt: DateTime(2026, 7, 1),
          updatedAt: DateTime(2026, 7, 1),
        );
    final media = [
      item('landscape', MediaType.photo, 3000, 2000),
      item('portrait', MediaType.photo, 2000, 3000),
      item('video', MediaType.video, 1920, 1080),
      item('square', MediaType.photo, 1000, 1000),
    ];
    await pumpPanel(
      tester,
      const PhotosPanel(),
      // Tall enough for two rows, so all four show.
      width: 500,
      height: 300,
      overrides: [recentMediaProvider.overrideWith((ref) async => media)],
    );
    final views = find.byType(MediaItemView);
    expect(views, findsNWidgets(media.length));
    for (final e in views.evaluate()) {
      final view = e.widget as MediaItemView;
      final tile = tester.getSize(find.byWidget(view));
      expect(
        tile.width / tile.height,
        moreOrLessEquals(view.item.width! / view.item.height!, epsilon: 0.02),
        reason: view.item.id,
      );
    }
  });

  testWidgets('latest vs average with no average draws no bars', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const LatestVsAveragePanel(),
      overrides: [
        recentDivesProvider.overrideWith((ref) async => _dives),
        homeAveragesProvider.overrideWith(
          (ref) async => (
            averages: const HomeAverages(
              maxDepth: null,
              runtimeSeconds: null,
              diveCount: 0,
            ),
            sac: null,
          ),
        ),
        homeSacSeriesProvider.overrideWith((ref) async => []),
      ],
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('latest vs average while loading does not claim no dives', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const LatestVsAveragePanel(),
      overrides: [
        recentDivesProvider.overrideWith(
          (ref) => Completer<List<Dive>>().future,
        ),
        homeAveragesProvider.overrideWith(
          (ref) async => (
            averages: const HomeAverages(
              maxDepth: 20,
              runtimeSeconds: 2000,
              diveCount: 3,
            ),
            sac: null,
          ),
        ),
        homeSacSeriesProvider.overrideWith((ref) async => []),
      ],
    );
    expect(find.text('No dives logged yet'), findsNothing);
  });

  testWidgets('the latest profile names its numbers before the site', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const LatestProfilePanel(),
      overrides: [
        homeLatestDiveProvider.overrideWith((ref) async => _dives.first),
      ],
    );
    expect(find.textContaining(RegExp(r'^18\.4')), findsOneWidget);
  });

  // Recent dives goes by a dive's name, as its card does, under a Dive
  // column; a dive with no name keeps its site (issue #5470).
  group('recent dives by name', () {
    final dives = [
      Dive(
        id: 'd412',
        diveNumber: 412,
        dateTime: DateTime.utc(2026, 11, 8),
        name: 'Deep Dive #3',
        site: const DiveSite(id: 's', name: 'Salt Pier'),
      ),
      Dive(
        id: 'd411',
        diveNumber: 411,
        dateTime: DateTime.utc(2026, 11, 7),
        name: '   ',
        site: const DiveSite(id: 'h', name: 'Hilma Hooker'),
      ),
    ];

    testWidgets('names the dive under a Dive column', (tester) async {
      await pumpPanel(
        tester,
        const RecentDivesPanel(),
        width: 900,
        locale: const Locale('en'),
        overrides: [recentDivesProvider.overrideWith((ref) async => dives)],
      );
      expect(find.text('DIVE'), findsOneWidget);
      expect(find.text('SITE'), findsNothing);
      expect(find.text('Deep Dive #3'), findsOneWidget);
      expect(find.text('Salt Pier'), findsNothing);
      expect(find.text('Hilma Hooker'), findsOneWidget);
    });

    testWidgets('the screen reader hears the name first', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPanel(
        tester,
        const RecentDivesPanel(),
        width: 900,
        locale: const Locale('en'),
        overrides: [recentDivesProvider.overrideWith((ref) async => dives)],
      );
      expect(
        find.bySemanticsLabel('Deep Dive #3, Dive 412 at Salt Pier'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Dive 411 at Hilma Hooker'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Recent dives, Deep Dive #3, Hilma Hooker'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('a dive with no number or no site reads as its card does', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpPanel(
        tester,
        const RecentDivesPanel(),
        width: 900,
        locale: const Locale('en'),
        overrides: [
          recentDivesProvider.overrideWith(
            (ref) async => [
              Dive(
                id: 'plan',
                dateTime: DateTime.utc(2026, 11, 9),
                name: 'Planned wreck',
                site: const DiveSite(id: 'w', name: 'Wreck'),
              ),
              Dive(
                id: 'd5',
                diveNumber: 5,
                dateTime: DateTime.utc(2026, 11, 8),
                name: 'Night drift',
              ),
              Dive(
                id: 'd4',
                diveNumber: 4,
                dateTime: DateTime.utc(2026, 11, 7),
              ),
            ],
          ),
        ],
      );
      expect(find.bySemanticsLabel('Planned wreck'), findsOneWidget);
      // The name leads, and a missing site is said, not left blank.
      expect(
        find.bySemanticsLabel('Night drift, Dive 5 at Unknown Site'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Dive 4 at Unknown Site'), findsOneWidget);
      handle.dispose();
    });
  });

  testWidgets('a recent dive row reads as Dive N at its site', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpPanel(
      tester,
      const RecentDivesPanel(),
      width: 900,
      overrides: [
        recentDivesProvider.overrideWith(
          (ref) async => [
            Dive(
              id: 'd412',
              diveNumber: 412,
              dateTime: DateTime.utc(2026, 11, 8),
              site: const DiveSite(id: 's', name: 'Salt Pier'),
            ),
          ],
        ),
      ],
    );
    final row = find.bySemanticsLabel('Dive 412 at Salt Pier');
    expect(row, findsOneWidget);
    final data = tester.getSemantics(row).getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.flagsCollection.isButton, isTrue);
    handle.dispose();
  });
  testWidgets('five recent dives fit a medium panel without clipping', (
    tester,
  ) async {
    final five = [
      for (var i = 0; i < 5; i++)
        Dive(
          id: 'r$i',
          dateTime: DateTime.utc(2026, 11, 8 - i, 10),
          maxDepth: 18.0 + i,
          runtime: const Duration(minutes: 50),
          site: DiveSite(id: 's$i', name: 'Site $i'),
        ),
    ];
    await pumpPanel(
      tester,
      const RecentDivesPanel(),
      width: 600,
      height: 180,
      overrides: [recentDivesProvider.overrideWith((ref) async => five)],
    );
    final panel = tester.getRect(find.byType(RecentDivesPanel));
    expect(tester.getRect(find.text('Site 4')).bottom, lessThan(panel.bottom));
    // The title line is no taller than the old small capitals one, so a
    // panel sized for five rows still has room for them with real fonts.
    expect(
      tester.getSize(find.text('Recent dives')).height,
      lessThanOrEqualTo(17),
    );
  });

  testWidgets('latest vs average marks the average on each bar', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const LatestVsAveragePanel(),
      overrides: [
        recentDivesProvider.overrideWith((ref) async => _dives),
        homeAveragesProvider.overrideWith(
          (ref) async => (
            averages: const HomeAverages(
              maxDepth: 20,
              runtimeSeconds: 2800,
              diveCount: 10,
            ),
            sac: null,
          ),
        ),
        homeSacSeriesProvider.overrideWith((ref) async => []),
      ],
    );
    expect(find.byKey(HomeBarRow.markerKey), findsNWidgets(2));
  });

  testWidgets("latest vs average shows gas in the diver's unit", (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const LatestVsAveragePanel(),
      settings: const AppSettings(volumeUnit: VolumeUnit.cubicFeet),
      overrides: [
        recentDivesProvider.overrideWith((ref) async => _dives),
        homeAveragesProvider.overrideWith(
          (ref) async => (
            averages: const HomeAverages(
              maxDepth: null,
              runtimeSeconds: null,
              diveCount: 0,
            ),
            sac: 18.0,
          ),
        ),
        homeSacSeriesProvider.overrideWith(
          (ref) async => [
            TrendDataPoint(
              date: DateTime(2026, 11, 8),
              value: 16,
              diveId: 'd3',
            ),
          ],
        ),
      ],
    );
    // 16 and 18 L/min are 0.57 and 0.64 cuft/min, at RMV's two places.
    expect(find.text('0.57 cuft/min · avg 0.64 cuft/min'), findsOneWidget);
  });

  testWidgets('the latest profile leaves out a missing site', (tester) async {
    await pumpPanel(
      tester,
      const LatestProfilePanel(),
      overrides: [
        homeLatestDiveProvider.overrideWith(
          (ref) async => Dive(
            id: 'x',
            dateTime: DateTime.utc(2026, 11, 8, 10),
            runtime: const Duration(minutes: 41),
            maxDepth: 18.2,
          ),
        ),
      ],
    );
    expect(find.text("18.2m · 41'"), findsOneWidget);
  });

  testWidgets('an unnamed recent dive adds no empty name to the label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpPanel(
      tester,
      const RecentDivesPanel(),
      width: 900,
      overrides: [
        recentDivesProvider.overrideWith(
          (ref) async => [
            _dives.first,
            Dive(id: 'x', dateTime: DateTime.utc(2026, 11, 1, 10)),
          ],
        ),
      ],
    );
    expect(find.bySemanticsLabel('Recent dives, Salt Pier'), findsOneWidget);
    handle.dispose();
  });

  // A named dive goes by its name, as its card does; the site is the
  // fallback (issue #5470).
  group('a named dive goes by its name', () {
    Dive named(String? name) => Dive(
      id: 'n',
      dateTime: DateTime.utc(2024, 11, 8, 10),
      entryTime: DateTime.utc(2024, 11, 8, 10),
      runtime: const Duration(minutes: 41),
      maxDepth: 18.2,
      name: name,
      site: const DiveSite(id: 'r', name: 'Reef'),
    );

    testWidgets('in the latest profile', (tester) async {
      await pumpPanel(
        tester,
        const LatestProfilePanel(),
        locale: const Locale('en'),
        overrides: [
          homeLatestDiveProvider.overrideWith(
            (ref) async => named('Deep Dive #3'),
          ),
        ],
      );
      expect(find.textContaining('Deep Dive #3'), findsOneWidget);
      expect(find.textContaining('Reef'), findsNothing);
    });

    testWidgets('a blank name falls back to the site', (tester) async {
      await pumpPanel(
        tester,
        const LatestProfilePanel(),
        locale: const Locale('en'),
        overrides: [
          homeLatestDiveProvider.overrideWith((ref) async => named('   ')),
        ],
      );
      expect(find.text("18.2m · 41' · Reef"), findsOneWidget);
    });

    testWidgets('in latest against average', (tester) async {
      await pumpPanel(
        tester,
        const LatestVsAveragePanel(),
        locale: const Locale('en'),
        overrides: [
          recentDivesProvider.overrideWith(
            (ref) async => [named('Deep Dive #3')],
          ),
          homeAveragesProvider.overrideWith(
            (ref) async => (
              averages: const HomeAverages(
                maxDepth: 21,
                runtimeSeconds: 2820,
                diveCount: 40,
              ),
              sac: null,
            ),
          ),
          homeSacSeriesProvider.overrideWith((ref) async => []),
        ],
      );
      expect(find.text('Deep Dive #3'), findsOneWidget);
      expect(find.text('Reef'), findsNothing);
    });

    testWidgets('on this day', (tester) async {
      await pumpPanel(
        tester,
        const OnThisDayPanel(),
        locale: const Locale('en'),
        overrides: [
          onThisDayProvider.overrideWith(
            (ref) async => [named('Deep Dive #3')],
          ),
        ],
      );
      expect(find.textContaining('Deep Dive #3'), findsOneWidget);
      expect(find.textContaining('Reef'), findsNothing);
    });
  });
}
