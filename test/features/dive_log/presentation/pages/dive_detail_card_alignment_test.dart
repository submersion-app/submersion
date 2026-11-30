import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_layout.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/safety_review_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_section_list.dart';

import '../../../../helpers/test_database.dart';
import 'dive_detail_page_unlock_harness.dart';

/// The cards of the dive detail page line up with one another (issue
/// #5242): their edges share the page's columns, their content starts the
/// same distance in, every info icon sits in its card's top end corner, and
/// the gap between two cards is the same wherever they are.
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  /// The content inset every card shares.
  const inset = Spacing.s16;

  // 30 m for half an hour, a fast ascent to 10 m and stops on the way up,
  // so the deco, tissue, O2 and safety review cards all have something to
  // show.
  final profile = [
    for (var t = 0; t <= 45 * 60; t += 10)
      DiveProfilePoint(timestamp: t, depth: _depthAt(t)),
  ];
  final logged = dive.copyWith(
    tanks: const [
      DiveTank(id: 'a', volume: 12, startPressure: 200, endPressure: 60),
    ],
    runtime: const Duration(minutes: 45),
    maxDepth: 30,
    profile: profile,
  );
  final analysis = ProfileAnalysisService()
      .analyze(
        diveId: dive.id,
        depths: [for (final p in profile) p.depth],
        timestamps: [for (final p in profile) p.timestamp],
      )
      .copyWith(
        sacSegments: const [
          SacSegment(
            startTimestamp: 0,
            endTimestamp: 300,
            avgDepth: 18.0,
            minDepth: 0.0,
            maxDepth: 24.0,
            sacRate: 0.8,
            gasConsumed: 4.0,
            segmentationType: SacSegmentationType.timeInterval,
          ),
        ],
      );
  final finding = SafetyFinding(
    id: 'f1',
    diveId: dive.id,
    ruleId: SafetyRuleId.rapidAscent,
    severity: SafetySeverity.significant,
    startTimestamp: 38 * 60,
    endTimestamp: 39 * 60,
    value: 20,
    engineVersion: 1,
    createdAt: DateTime.utc(2026),
  );

  Future<void> open(WidgetTester tester, double width) async {
    await pumpPage(
      tester,
      stored: logged,
      visible: const {
        DiveDetailSectionId.decoStatus,
        DiveDetailSectionId.tissueLoading,
        DiveDetailSectionId.safetyReview,
        DiveDetailSectionId.tanks,
        DiveDetailSectionId.sacSegments,
        DiveDetailSectionId.details,
        DiveDetailSectionId.notes,
      },
      embedded: true,
      size: Size(width, 3000),
      extra: <Override>[
        profileAnalysisProvider(dive.id).overrideWith((ref) async => analysis),
        gasSwitchesProvider(
          dive.id,
        ).overrideWith((ref) async => <GasSwitchWithTank>[]),
        sourceProfilesProvider(
          dive.id,
        ).overrideWith((ref) async => <String, SourceProfile>{}),
        tankPressuresProvider(
          dive.id,
        ).overrideWith((ref) async => <String, List<TankPressurePoint>>{}),
        safetyReviewProvider(dive.id).overrideWith(
          (ref) async => SafetyReview(
            diveId: dive.id,
            engineVersion: 1,
            reviewedAt: DateTime.utc(2026),
            findings: [finding],
          ),
        ),
      ],
    );
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
  }

  for (final width in [1200.0, 700.0]) {
    group('at ${width.toInt()} px', () {
      testWidgets('every card shares the page columns', (tester) async {
        await open(tester, width);
        final cards = _cards(tester);
        expect(cards, hasLength(greaterThanOrEqualTo(8)));
        // At most one left edge and one right edge per column, the deco
        // pair making two: a card drawn without the usual margin stands
        // out past its neighbours.
        expect(
          {for (final c in cards) c.rect.left}.length,
          lessThanOrEqualTo(2),
          reason: _describe(cards),
        );
        expect(
          {for (final c in cards) c.rect.right}.length,
          lessThanOrEqualTo(2),
          reason: _describe(cards),
        );
      });

      testWidgets('every card starts its content the same distance in', (
        tester,
      ) async {
        await open(tester, width);
        for (final card in _cards(tester)) {
          final first = _leftmostContent(tester, card);
          expect(
            first - card.rect.left,
            inset,
            reason:
                '${card.title} starts its content ${first - card.rect.left}'
                ' px in',
          );
        }
      });

      testWidgets('every info icon sits in its card\'s top end corner', (
        tester,
      ) async {
        await open(tester, width);
        var checked = 0;
        for (final card in _cards(tester)) {
          final info = find.descendant(
            of: card.finder,
            matching: find.byIcon(Icons.info_outline),
          );
          if (info.evaluate().isEmpty) continue;
          final icon = tester.getRect(info.first);
          // A card that folds keeps its arrow in the corner, and the info
          // icon just before it.
          final folds = find
              .descendant(
                of: card.finder,
                matching: find.byIcon(Icons.expand_more),
              )
              .evaluate()
              .isNotEmpty;
          if (!folds) {
            expect(
              card.rect.right - icon.right,
              inset,
              reason:
                  '${card.title}: info icon ${card.rect.right - icon.right}'
                  ' px from the edge',
            );
            checked++;
          }
          // On the card's first line, whatever else shares it.
          expect(
            icon.top - card.rect.top,
            lessThanOrEqualTo(inset + 12),
            reason:
                '${card.title}: info icon ${icon.top - card.rect.top} px '
                'from the top',
          );
        }
        expect(checked, greaterThanOrEqualTo(5));
      });

      testWidgets('the gap between two cards is the same everywhere', (
        tester,
      ) async {
        await open(tester, width);
        final cards = _cards(tester);
        final gaps = <String, double>{};
        for (final card in cards) {
          // The nearest card below in the same column.
          final below =
              cards
                  .where(
                    (c) =>
                        c.rect.top >= card.rect.bottom &&
                        c.rect.left < card.rect.right &&
                        c.rect.right > card.rect.left,
                  )
                  .toList()
                ..sort((a, b) => a.rect.top.compareTo(b.rect.top));
          if (below.isEmpty) continue;
          gaps['${card.title} -> ${below.first.title}'] =
              below.first.rect.top - card.rect.bottom;
        }
        expect(gaps, isNotEmpty);
        final expected = DiveDetailLayout.detailed.sectionGap + 2 * _margin;
        for (final MapEntry(:key, :value) in gaps.entries) {
          expect(value, closeTo(expected, 0.5), reason: key);
        }
      });
    });
  }
}

/// A card's default outer margin, which every card on the page keeps.
const _margin = 4.0;

double _depthAt(int t) {
  if (t < 120) return t / 120 * 30;
  if (t < 38 * 60) return 30;
  if (t < 39 * 60) return 30 - (t - 38 * 60) / 60 * 20;
  if (t < 44 * 60) return t < 41 * 60 ? 9 : 5;
  return 5 - (t - 44 * 60) / 60 * 5;
}

typedef _Card = ({Finder finder, Rect rect, String title});

/// The cards of the section list, each as drawn (its surface, without the
/// margin around it), in paint order.
List<_Card> _cards(WidgetTester tester) {
  final list = find.byType(DiveDetailSectionList);
  final cards = <_Card>[];
  for (final element
      in find.descendant(of: list, matching: find.byType(Card)).evaluate()) {
    final finder = find.byWidget(element.widget);
    final surface = find
        .descendant(of: finder, matching: find.byType(Material))
        .first;
    final text = find.descendant(of: finder, matching: find.byType(Text)).first;
    cards.add((
      finder: finder,
      rect: tester.getRect(surface),
      title: tester.widget<Text>(text).data ?? '?',
    ));
  }
  // A card inside another card (none today) would count twice.
  return cards;
}

/// The left edge of whatever a card draws first on the left: text, an icon
/// or a divider.
double _leftmostContent(WidgetTester tester, _Card card) {
  final lefts = [
    for (final type in [Text, RichText, Icon])
      for (final e
          in find
              .descendant(of: card.finder, matching: find.byType(type))
              .evaluate())
        tester.getRect(find.byWidget(e.widget).first).left,
  ];
  return lefts.reduce((a, b) => a < b ? a : b);
}

String _describe(List<_Card> cards) => [
  for (final c in cards)
    '${c.title}: ${c.rect.left.toStringAsFixed(1)}-'
        '${c.rect.right.toStringAsFixed(1)}',
].join('\n');
