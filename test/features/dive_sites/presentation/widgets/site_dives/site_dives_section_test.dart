import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_profile_batcher.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_item.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_dive_statistics.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_dives_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_dives/site_dives_section.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_painter.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/mock_providers.dart';

/// Fetches nothing: the tests seed the profile cache themselves.
class _QuietBatcher extends DiveProfileBatcher {
  _QuietBatcher(super.ref);

  @override
  Future<void> load(List<String> diveIds) async {}
}

/// Newest first, as the site's summaries read: dive `d1` is the newest.
List<DiveSummary> _summaries(int count, {bool newestPlanned = false}) => [
  for (var i = 1; i <= count; i++)
    DiveSummary(
      id: 'd$i',
      diveNumber: 1000 - i,
      dateTime: DateTime(2026, 11, 30).subtract(Duration(days: i)),
      sortTimestamp: DateTime(
        2026,
        11,
        30,
      ).subtract(Duration(days: i)).millisecondsSinceEpoch,
      maxDepth: 18,
      runtime: const Duration(minutes: 50),
      isPlanned: newestPlanned && i == 1,
    ),
];

const _line = [
  DiveProfilePoint(timestamp: 0, depth: 0),
  DiveProfilePoint(timestamp: 600, depth: 18),
  DiveProfilePoint(timestamp: 3000, depth: 0),
];

bool _isBand(Widget w) =>
    w is CustomPaint && w.painter is SiteProfileBandPainter;

void main() {
  Future<void> pump(
    WidgetTester tester,
    List<DiveSummary> summaries, {
    bool withProfiles = true,
    Set<String> noSamples = const {},
    bool readFails = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 20000);
    addTearDown(tester.view.reset);
    final overrides = await getBaseOverrides();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: SingleChildScrollView(
              child: SiteDivesSection(
                siteId: 'site-1',
                totalCount: summaries.length,
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/dives',
          builder: (_, _) => const Scaffold(body: Text('DIVE_LIST_PAGE')),
        ),
        GoRoute(
          path: '/dives/:id',
          builder: (_, state) =>
              Scaffold(body: Text('DIVE_${state.pathParameters['id']}')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          siteDiveSummariesProvider.overrideWith(
            (ref, args) async => readFails
                ? throw StateError('read failed')
                : summaries.take(args.limit).toList(),
          ),
          siteDiveStatisticsProvider('site-1').overrideWith(
            (_) async => SiteDiveStatistics(
              diveCount: summaries.where((s) => !s.isPlanned).length,
            ),
          ),
          diveProfileBatcherProvider.overrideWith(_QuietBatcher.new),
          batchProfileCacheProvider.overrideWith(
            (ref) => {
              for (final s in summaries)
                s.id: withProfiles && !noSamples.contains(s.id)
                    ? _line
                    : const <DiveProfilePoint>[],
            },
          ),
          diveProfileProvider.overrideWith((ref, id) async => _line),
        ].cast(),
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the newest five and expands to all of them', (
    tester,
  ) async {
    await pump(tester, _summaries(7));

    expect(find.byType(DiveListItem), findsNWidgets(5));
    await tester.tap(find.text('Show all 7'));
    await tester.pumpAndSettle();

    expect(find.byType(DiveListItem), findsNWidgets(7));
    expect(find.text('Show less'), findsOneWidget);
    await tester.tap(find.text('Show less'));
    await tester.pumpAndSettle();
    expect(find.byType(DiveListItem), findsNWidgets(5));
  });

  testWidgets('pages past fifty rows with Show more', (tester) async {
    await pump(tester, _summaries(60));

    await tester.tap(find.text('Show all 60'));
    await tester.pumpAndSettle();
    expect(find.byType(DiveListItem), findsNWidgets(50));

    await tester.tap(find.text('Show more'));
    await tester.pumpAndSettle();
    expect(find.byType(DiveListItem), findsNWidgets(60));
    expect(find.text('Show more'), findsNothing);
  });

  testWidgets('a short list has no Show all, and opens in Dives', (
    tester,
  ) async {
    await pump(tester, _summaries(3));

    expect(find.byType(DiveListItem), findsNWidgets(3));
    expect(find.textContaining('Show all'), findsNothing);
    await tester.tap(find.text('Open in Dives'));
    await tester.pumpAndSettle();

    expect(find.text('DIVE_LIST_PAGE'), findsOneWidget);
  });

  testWidgets('a row opens its dive', (tester) async {
    await pump(tester, _summaries(3));

    await tester.tap(find.byType(DiveListItem).first);
    await tester.pumpAndSettle();

    expect(find.text('DIVE_d1'), findsOneWidget);
  });

  testWidgets('dives without samples list without a chart', (tester) async {
    await pump(tester, _summaries(3), withProfiles: false);

    expect(find.byType(DiveListItem), findsNWidgets(3));
    expect(find.byWidgetPredicate(_isBand), findsNothing);
  });

  testWidgets('a planned newest dive is not the default highlight', (
    tester,
  ) async {
    await pump(tester, _summaries(3, newestPlanned: true));

    final label = find.byKey(const ValueKey('siteProfileOverlayLabel'));
    expect(
      find.descendant(of: label, matching: find.textContaining('#998')),
      findsOneWidget,
    );
  });

  testWidgets('a failed read still offers Open in Dives, with no spinner', (
    tester,
  ) async {
    await pump(tester, _summaries(3), readFails: true);

    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byType(DiveListItem), findsNothing);
    expect(find.text('Open in Dives'), findsOneWidget);
  });

  Future<void> hover(WidgetTester tester, Finder target) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(target));
    await tester.pumpAndSettle();
  }

  Finder labelText(String text) => find.descendant(
    of: find.byKey(const ValueKey('siteProfileOverlayLabel')),
    matching: find.textContaining(text),
  );

  testWidgets('hovering a row highlights its dive on the chart', (
    tester,
  ) async {
    await pump(tester, _summaries(3));
    expect(labelText('#999'), findsOneWidget);

    await hover(tester, find.byType(DiveListItem).at(2));

    expect(labelText('#997'), findsOneWidget);
    // The chart's label names the dive; rows keep the Dives list's stripe
    // for the dive open in a pane, not for this.
    for (final row in tester.widgetList<DiveListItem>(
      find.byType(DiveListItem),
    )) {
      expect(row.isHighlighted, isFalse);
    }
  });

  testWidgets('hovering a dive the chart does not draw changes nothing', (
    tester,
  ) async {
    await pump(tester, _summaries(3, newestPlanned: true));
    expect(labelText('#998'), findsOneWidget);

    await hover(tester, find.byType(DiveListItem).first);

    expect(labelText('#998'), findsOneWidget);
    final planned = tester.widget<DiveListItem>(
      find.byType(DiveListItem).first,
    );
    expect(planned.isHighlighted, isFalse);
  });

  testWidgets('hovering a dive without samples changes nothing', (
    tester,
  ) async {
    await pump(tester, _summaries(3), noSamples: {'d2'});
    expect(labelText('#999'), findsOneWidget);

    await hover(tester, find.byType(DiveListItem).at(1));

    expect(labelText('#999'), findsOneWidget);
    final row = tester.widget<DiveListItem>(find.byType(DiveListItem).at(1));
    expect(row.isHighlighted, isFalse);
  });
}
