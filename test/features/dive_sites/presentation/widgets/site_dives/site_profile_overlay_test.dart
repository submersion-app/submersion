import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_profile_batcher.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_painter.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/mock_providers.dart';

/// Records what the overlay asks for and fetches nothing.
class _RecordingBatcher extends DiveProfileBatcher {
  _RecordingBatcher(super.ref);

  final calls = <List<String>>[];

  @override
  Future<void> load(List<String> diveIds) async => calls.add([...diveIds]);
}

DiveSummary _summary(String id, int number) {
  final at = DateTime(2026, 11, number);
  return DiveSummary(
    id: id,
    diveNumber: number,
    dateTime: at,
    sortTimestamp: at.millisecondsSinceEpoch,
    maxDepth: 10.0 * number,
    runtime: const Duration(minutes: 50),
  );
}

/// A flat line at [depth] across the whole dive.
List<DiveProfilePoint> _flat(double depth) => [
  DiveProfilePoint(timestamp: 0, depth: depth),
  DiveProfilePoint(timestamp: 1000, depth: depth),
];

final _plot = find.byKey(const ValueKey('siteProfileOverlayPlot'));

bool _isBand(Widget w) =>
    w is CustomPaint && w.painter is SiteProfileBandPainter;

void main() {
  late _RecordingBatcher batcher;

  Future<void> pump(
    WidgetTester tester, {
    required List<DiveSummary> candidates,
    required Map<String, List<DiveProfilePoint>> cache,
    int? eligibleCount,
    String? highlighted,
    ValueChanged<String>? onHighlight,
    ValueChanged<String>? onOpen,
    Map<String, List<DiveProfilePoint>>? fullProfiles,
    Locale locale = const Locale('en'),
    double width = 500,
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 600);
    addTearDown(tester.view.reset);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          diveProfileBatcherProvider.overrideWith(
            (ref) => batcher = _RecordingBatcher(ref),
          ),
          batchProfileCacheProvider.overrideWith((ref) => {...cache}),
          diveProfileProvider.overrideWith(
            (ref, id) async => (fullProfiles ?? cache)[id] ?? const [],
          ),
        ].cast(),
        child: MaterialApp(
          locale: locale,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SiteProfileOverlay(
              candidates: candidates,
              eligibleCount: eligibleCount ?? candidates.length,
              highlightedDiveId: highlighted,
              onHighlight: onHighlight ?? (_) {},
              onOpen: onOpen ?? (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('draws the band and labels the first candidate', (tester) async {
    await pump(
      tester,
      candidates: [_summary('d1', 1), _summary('d2', 2)],
      cache: {'d1': _flat(10), 'd2': _flat(20)},
    );

    expect(find.byWidgetPredicate(_isBand), findsOneWidget);
    expect(find.textContaining('#1'), findsOneWidget);
  });

  testWidgets('asks the batcher for the candidates\' profiles', (tester) async {
    await pump(
      tester,
      candidates: [_summary('d1', 1), _summary('d2', 2)],
      cache: {'d1': _flat(10), 'd2': _flat(20)},
    );

    expect(batcher.calls, [
      ['d1', 'd2'],
    ]);
  });

  testWidgets('a tap near a line highlights that dive', (tester) async {
    String? picked;
    await pump(
      tester,
      candidates: [_summary('d1', 1), _summary('d2', 2)],
      cache: {'d1': _flat(10), 'd2': _flat(20)},
      onHighlight: (id) => picked = id,
    );

    // d2 is the deepest, so its line runs along the plot's bottom edge.
    final rect = tester.getRect(_plot);
    await tester.tapAt(Offset(rect.center.dx, rect.bottom - 4));

    expect(picked, 'd2');
  });

  testWidgets('the label opens the highlighted dive', (tester) async {
    String? opened;
    await pump(
      tester,
      candidates: [_summary('d1', 1), _summary('d2', 2)],
      cache: {'d1': _flat(10), 'd2': _flat(20)},
      highlighted: 'd2',
      onOpen: (id) => opened = id,
    );

    await tester.tap(find.textContaining('#2'));

    expect(opened, 'd2');
  });

  testWidgets('dives with no samples draw nothing', (tester) async {
    await pump(
      tester,
      candidates: [_summary('d1', 1)],
      cache: {'d1': const []},
    );

    expect(find.byWidgetPredicate(_isBand), findsNothing);
    expect(_plot, findsNothing);
  });

  testWidgets('past 200 dives the note says how many are drawn', (
    tester,
  ) async {
    final candidates = [
      for (var i = 0; i < 200; i++) _summary('d$i', i % 28 + 1),
    ];
    await pump(
      tester,
      candidates: candidates,
      cache: {for (final s in candidates) s.id: _flat(10)},
      eligibleCount: 412,
    );

    expect(find.text('Newest 200 of 412'), findsOneWidget);
  });

  testWidgets('no note while every eligible dive is drawn', (tester) async {
    await pump(
      tester,
      candidates: [_summary('d1', 1)],
      cache: {'d1': _flat(10)},
    );

    expect(find.textContaining('Newest'), findsNothing);
  });

  testWidgets('the time axis never reads as a missing value', (tester) async {
    await pump(
      tester,
      candidates: [_summary('d1', 1)],
      cache: {'d1': _flat(10)},
    );

    expect(find.text('--'), findsNothing);
  });

  testWidgets('the note still shows when a capped candidate has no samples', (
    tester,
  ) async {
    final candidates = [
      for (var i = 0; i < 200; i++) _summary('d$i', i % 28 + 1),
    ];
    await pump(
      tester,
      candidates: candidates,
      cache: {
        for (final s in candidates) s.id: s.id == 'd5' ? const [] : _flat(10),
      },
      eligibleCount: 412,
    );

    expect(find.text('Newest 199 of 412'), findsOneWidget);
  });

  testWidgets('the depth axis fits the highlighted dive at full resolution', (
    tester,
  ) async {
    await pump(
      tester,
      candidates: [_summary('d1', 1)],
      cache: {'d1': _flat(20)},
      fullProfiles: {'d1': _flat(31)},
    );

    expect(find.text('31m'), findsOneWidget);
  });

  testWidgets('in a right-to-left language the axis labels stay by their '
      'axes', (tester) async {
    await pump(
      tester,
      candidates: [_summary('d1', 1)],
      cache: {'d1': _flat(10)},
      locale: const Locale('he'),
    );

    final plot = tester.getRect(_plot);
    final timeEnd = find.byKey(const ValueKey('siteProfileOverlayTimeEnd'));
    final depthTop = find.byKey(const ValueKey('siteProfileOverlayDepthTop'));
    // Time runs left to right in the painted plot, so its end sits right.
    expect(tester.getCenter(timeEnd).dx, greaterThan(plot.center.dx));
    expect(tester.getRect(depthTop).right, lessThanOrEqualTo(plot.left));
  });

  testWidgets('the label wraps instead of losing its end on a narrow '
      'phone with large text', (tester) async {
    await pump(
      tester,
      candidates: [_summary('d1', 1)],
      cache: {'d1': _flat(10)},
      width: 280,
      textScale: 1.5,
    );

    final text = find.descendant(
      of: find.byKey(const ValueKey('siteProfileOverlayLabel')),
      matching: find.textContaining('#1'),
    );
    final paragraph = tester.renderObject<RenderParagraph>(text);
    // A one-line label fades whatever does not fit without ever exceeding
    // its line limit, so it must also be free to wrap.
    expect(paragraph.softWrap, isTrue);
    expect(paragraph.didExceedMaxLines, isFalse);
  });

  testWidgets('the plot is inset so strokes on its edges draw whole', (
    tester,
  ) async {
    await pump(
      tester,
      candidates: [_summary('d1', 1)],
      cache: {'d1': _flat(10)},
    );

    final band = tester.getRect(find.byWidgetPredicate(_isBand));
    expect(band, tester.getRect(_plot).deflate(Spacing.s2));
  });

  testWidgets('a site of sub-minute dives shows no missing-value time', (
    tester,
  ) async {
    await pump(
      tester,
      candidates: [_summary('d1', 1)],
      cache: {
        'd1': const [
          DiveProfilePoint(timestamp: 0, depth: 0),
          DiveProfilePoint(timestamp: 30, depth: 2),
        ],
      },
    );

    expect(find.text('--'), findsNothing);
  });
}
