import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/dive_detail_layout.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_detail_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/draft_dive_banner.dart';
import 'package:submersion/features/dive_log/presentation/widgets/planned_dive_banner.dart';
import 'package:submersion/features/planner/presentation/providers/plan_log_links.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_frame.dart';
import 'package:submersion/shared/widgets/record_editing/record_pane_row.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The dive page spaces its banner and cards like the dashboard: one shared
/// card gap between any two of them, and the same side margins for all
/// (issue #5539).
void main() {
  late DiveRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> pumpDetail(
    WidgetTester tester, {
    required Dive dive,
    bool embedded = false,
    DiveDetailLayout layout = DiveDetailLayout.detailed,
    List<Override> extra = const [],
  }) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(
        AppSettings(diveDetailLayout: layout),
      ),
    );
    final router = GoRouter(
      initialLocation: '/detail',
      routes: [
        GoRoute(
          path: '/detail',
          builder: (context, state) {
            final page = DiveDetailPage(diveId: dive.id, embedded: embedded);
            return embedded ? Scaffold(body: page) : page;
          },
        ),
      ],
    );
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.toString().contains('overflowed')) return;
      originalOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = originalOnError);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          diveRepositoryProvider.overrideWithValue(repository),
          diveProvider(dive.id).overrideWith((ref) async => dive),
          diveDataSourcesProvider(
            dive.id,
          ).overrideWith((ref) async => <DiveDataSource>[]),
          planForLoggedDiveProvider(dive.id).overrideWith((ref) async => null),
          ...extra,
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// A planned dive as the issue shows it: nothing measured yet, so no
  /// profile and no estimate of one, but its cylinders set up.
  final planned =
      createTestDiveWithBottomTime(
        diveNumber: null,
        bottomTime: null,
        runtime: null,
        maxDepth: null,
        avgDepth: null,
        waterTemp: null,
      ).copyWith(
        isPlanned: true,
        tanks: const [
          DiveTank(
            id: 'diluent',
            name: 'Diluent',
            role: TankRole.backGas,
            startPressure: 200,
            endPressure: 110,
            gasMix: GasMix(o2: 21, he: 0),
          ),
        ],
      );

  /// The banner's visible surface: its card's [Material], inside any margin
  /// the card keeps.
  Rect cardOf(WidgetTester tester, Type banner) => tester.getRect(
    find
        .descendant(
          of: find.descendant(
            of: find.byType(banner),
            matching: find.byType(Card),
          ),
          matching: find.byType(Material),
        )
        .first,
  );

  Rect headerCard(WidgetTester tester) =>
      tester.getRect(find.byWidgetPredicate((w) => w is RecordCardFrame).first);

  /// The master-detail pane's toolbar, pinned above the scrolling cards.
  Rect toolbar(WidgetTester tester) =>
      tester.getRect(find.byType(RecordPaneRow));

  Rect section(WidgetTester tester, String id) =>
      tester.getRect(find.byKey(ValueKey('diveSection_$id')));

  /// Every section that draws something, top to bottom.
  List<Rect> drawnSections(WidgetTester tester) {
    final rects = [
      for (final element
          in find
              .byWidgetPredicate(
                (w) =>
                    w.key is ValueKey<String> &&
                    (w.key! as ValueKey<String>).value.startsWith(
                      'diveSection',
                    ),
              )
              .evaluate())
        tester.getRect(find.byWidget(element.widget)),
    ]..removeWhere((r) => r.height == 0);
    return rects..sort((a, b) => a.top.compareTo(b.top));
  }

  group('the planned dive banner', () {
    testWidgets('lines up with the header card on both sides', (tester) async {
      await pumpDetail(tester, dive: planned);

      final banner = cardOf(tester, PlannedDiveBanner);
      final header = headerCard(tester);
      expect(banner.left, header.left);
      expect(banner.right, header.right);
    });

    testWidgets('sits one card gap above the header card', (tester) async {
      await pumpDetail(tester, dive: planned);

      final banner = cardOf(tester, PlannedDiveBanner);
      expect(headerCard(tester).top - banner.bottom, CardSpacing.gap);
    });

    // The pane's banners sit above the scrolling cards, so they take the
    // page's own side padding, which the list layout narrows.
    for (final layout in DiveDetailLayout.values) {
      testWidgets('lines up with the cards in the master-detail pane '
          '(${layout.name})', (tester) async {
        await pumpDetail(tester, dive: planned, embedded: true, layout: layout);

        final banner = cardOf(tester, PlannedDiveBanner);
        final header = headerCard(tester);
        expect(banner.left, header.left);
        expect(banner.right, header.right);
      });

      // Pinned under the toolbar, it still sits one card gap above the
      // header card, and the page's own margin below the toolbar.
      testWidgets('sits one card gap above the header card in the '
          'master-detail pane (${layout.name})', (tester) async {
        await pumpDetail(tester, dive: planned, embedded: true, layout: layout);

        final banner = cardOf(tester, PlannedDiveBanner);
        expect(headerCard(tester).top - banner.bottom, CardSpacing.gap);
        expect(banner.top - toolbar(tester).bottom, layout.pagePadding);
      });

      testWidgets('without a banner, the header card keeps the page margin '
          'under the toolbar (${layout.name})', (tester) async {
        await pumpDetail(
          tester,
          dive: createTestDiveWithBottomTime(),
          embedded: true,
          layout: layout,
        );

        expect(
          headerCard(tester).top - toolbar(tester).bottom,
          layout.pagePadding,
        );
      });
    }
  });

  testWidgets('the draft banner lines up and sits one card gap above', (
    tester,
  ) async {
    await pumpDetail(
      tester,
      dive: createTestDiveWithBottomTime(diveNumber: null).copyWith(
        isDraft: true,
        entryTime: DateTime(2026, 6, 1, 9),
        exitTime: DateTime(2026, 6, 1, 9, 50),
      ),
    );

    final banner = cardOf(tester, DraftDiveBanner);
    final header = headerCard(tester);
    expect(banner.left, header.left);
    expect(banner.right, header.right);
    expect(header.top - banner.bottom, CardSpacing.gap);
  });

  // The Safety review leads the sections and has nothing to show on a
  // planned dive: its place must not add a second gap above the Cylinders.
  testWidgets('the first card that draws sits one card gap under the header', (
    tester,
  ) async {
    await pumpDetail(tester, dive: planned);

    expect(
      section(tester, 'tanks').top - headerCard(tester).bottom,
      CardSpacing.gap,
    );
  });

  // A section that draws nothing, such as Signatures on a dive without
  // buddies or a course, takes no gap with it.
  testWidgets('every card sits one card gap from the next', (tester) async {
    await pumpDetail(tester, dive: planned);

    final rects = drawnSections(tester);
    expect(rects.length, greaterThan(3));
    for (var i = 1; i < rects.length; i++) {
      expect(
        rects[i].top - rects[i - 1].bottom,
        CardSpacing.gap,
        reason: 'gap above card $i at ${rects[i].top}',
      );
    }
  });

  // The buddies' signatures draw a placeholder while the buddies load, so
  // the card keeps its place then rather than moving in under the page once
  // they land.
  testWidgets('Signatures keeps its place while the buddies load', (
    tester,
  ) async {
    final loading = Completer<List<BuddyWithRole>>();
    await pumpDetail(
      tester,
      dive: planned,
      extra: [
        buddiesForDiveProvider(
          planned.id,
        ).overrideWith((ref) => loading.future),
      ],
    );

    expect(section(tester, 'signatures').height, greaterThan(0));
  });
}
