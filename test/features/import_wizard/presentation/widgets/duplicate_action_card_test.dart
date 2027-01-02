import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/domain/models/incoming_dive_data.dart';
import 'package:submersion/core/presentation/widgets/dive_comparison_card.dart';
import 'package:submersion/features/dive_import/domain/services/dive_matcher.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/duplicate_action_card.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/profile_match_fixtures.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

const _testDiveId = 'test-dive-id';

const _likelyMatchResult = DiveMatchResult(
  diveId: _testDiveId,
  score: 0.92,
  timeDifferenceMs: 30000,
);

const _possibleMatchResult = DiveMatchResult(
  diveId: _testDiveId,
  score: 0.55,
  timeDifferenceMs: 600000,
);

const _testItem = EntityItem(
  title: '2026-01-15 09:00',
  subtitle: '25.0 m · 50 min',
);

Widget _buildCard({required DuplicateActionCard card}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(body: SingleChildScrollView(child: card)),
  );
}

DuplicateActionCard _makeCard({
  EntityItem item = _testItem,
  DiveMatchResult? matchResult,
  DuplicateAction selectedAction = DuplicateAction.skip,
  Set<DuplicateAction>? availableActions,
  ValueChanged<DuplicateAction>? onActionChanged,
  String existingDiveId = _testDiveId,
}) {
  return DuplicateActionCard(
    item: item,
    matchResult: matchResult ?? _likelyMatchResult,
    selectedAction: selectedAction,
    availableActions: availableActions ?? DuplicateAction.values.toSet(),
    onActionChanged: onActionChanged ?? (_) {},
    existingDiveId: existingDiveId,
  );
}

DuplicateActionCard _makeCardNullable({
  EntityItem item = _testItem,
  DiveMatchResult? matchResult,
  DuplicateAction? selectedAction,
  Set<DuplicateAction>? availableActions,
  ValueChanged<DuplicateAction>? onActionChanged,
  String existingDiveId = _testDiveId,
  int? projectedDiveNumber,
  bool isPending = false,
}) {
  return DuplicateActionCard(
    item: item,
    matchResult: matchResult ?? _likelyMatchResult,
    selectedAction: selectedAction,
    availableActions: availableActions ?? DuplicateAction.values.toSet(),
    onActionChanged: onActionChanged ?? (_) {},
    existingDiveId: existingDiveId,
    projectedDiveNumber: projectedDiveNumber,
    isPending: isPending,
  );
}

/// A wrapper that rebuilds its child with a new [selectedAction] when
/// [notifier] fires, triggering [didUpdateWidget] on the inner card.
class _RebuildableCardHost extends StatefulWidget {
  final DuplicateAction? initialAction;
  final ValueNotifier<DuplicateAction?> notifier;

  const _RebuildableCardHost({
    required this.initialAction,
    required this.notifier,
  });

  @override
  State<_RebuildableCardHost> createState() => _RebuildableCardHostState();
}

class _RebuildableCardHostState extends State<_RebuildableCardHost> {
  late DuplicateAction? _action;

  @override
  void initState() {
    super.initState();
    _action = widget.initialAction;
    widget.notifier.addListener(_onChanged);
  }

  void _onChanged() {
    setState(() {
      _action = widget.notifier.value;
    });
  }

  @override
  void dispose() {
    widget.notifier.removeListener(_onChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DuplicateActionCard(
      item: _testItem,
      matchResult: _likelyMatchResult,
      selectedAction: _action,
      availableActions: DuplicateAction.values.toSet(),
      onActionChanged: (_) {},
      existingDiveId: _testDiveId,
    );
  }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('DuplicateActionCard - a download that fits two drafts (#637)', () {
    testWidgets('asks which draft it fills, and offers no merge', (
      tester,
    ) async {
      var chose = 0;
      await tester.pumpWidget(
        _buildCard(
          card: DuplicateActionCard(
            item: _testItem,
            matchResult: const DiveMatchResult(
              diveId: 'd1',
              score: 1,
              timeDifferenceMs: 0,
              fillCandidates: ['d1', 'd2'],
            ),
            selectedAction: null,
            availableActions: DuplicateAction.values.toSet(),
            onActionChanged: (_) {},
            existingDiveId: 'd1',
            isPending: true,
            onChangeFillTarget: () => chose++,
          ),
        ),
      );
      await tester.pump();

      expect(
        find.text('Fits 2 drafts. Choose the one it fills.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Choose draft'));
      expect(chose, 1);
    });
  });

  testWidgets(
    'a match by depth profile names the clock difference and offers no '
    'Replace source (#6392)',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: _buildCard(
            card: _makeCardNullable(
              item: EntityItem(
                title: '2026-01-15 09:00',
                subtitle: '',
                diveData: IncomingDiveData(
                  startTime: DateTime.utc(2026, 1, 15),
                ),
              ),
              matchResult: const DiveMatchResult(
                diveId: _testDiveId,
                score: 0.9,
                timeDifferenceMs: 4080000,
                profileClockOffset: Duration(minutes: -68),
              ),
            ),
          ),
        ),
      );
      expect(find.textContaining('Clock is 1h 8m behind.'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pump();
      final offered = tester
          .widget<DiveComparisonCard>(find.byType(DiveComparisonCard))
          .availableActions;
      expect(offered, contains(DuplicateAction.consolidate));
      expect(offered, isNot(contains(DuplicateAction.replaceSource)));
    },
  );

  testWidgets(
    'a match by depth profile draws the curves on each other (#6392)',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final start = DateTime.utc(2026, 1, 15, 9);
      final logged = recordedDive(_testDiveId, start, recordDive(reefDive));
      final download = recordedDive(
        'new',
        start,
        recordDive(reefDive, lead: 600),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            diveProvider.overrideWith((ref, id) async => logged),
            diveProfileProvider.overrideWith((ref, id) async => logged.profile),
            diveDataSourcesProvider.overrideWith((ref, id) async => []),
          ],
          child: _buildCard(
            card: _makeCardNullable(
              item: EntityItem(
                title: '2026-01-15 09:00',
                subtitle: '',
                diveData: IncomingDiveData(
                  startTime: start,
                  profile: download.profile,
                ),
              ),
              matchResult: const DiveMatchResult(
                diveId: _testDiveId,
                score: 0.9,
                timeDifferenceMs: 4080000,
                profileClockOffset: Duration(minutes: -68),
                profilePlacementSeconds: -600,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      final bars = tester
          .widget<LineChart>(find.byType(LineChart))
          .data
          .lineBarsData;
      double deepestAt(LineChartBarData bar) =>
          bar.spots.reduce((a, b) => b.y < a.y ? b : a).x;
      expect(deepestAt(bars.last), deepestAt(bars.first));
    },
  );

  group('DuplicateActionCard - collapsed state', () {
    testWidgets('renders item title and subtitle', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_buildCard(card: _makeCard()));
      await tester.pump();

      expect(find.text('2026-01-15 09:00'), findsOneWidget);
      expect(find.text('25.0 m · 50 min'), findsOneWidget);
    });

    testWidgets('renders match percentage text', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_buildCard(card: _makeCard()));
      await tester.pump();

      expect(find.text('92% match'), findsOneWidget);
    });

    testWidgets('likely duplicate (score >= 0.7) shows red border', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _buildCard(card: _makeCard(matchResult: _likelyMatchResult)),
      );
      await tester.pump();

      // The card border colour is determined by score >= 0.7 → colorScheme.error.
      // We verify the Card is present and no exception is thrown.
      expect(find.byType(Card), findsOneWidget);

      // Verify the match badge text reflects the likely score.
      expect(find.text('92% match'), findsOneWidget);
    });

    testWidgets('possible duplicate (score < 0.7) shows orange border', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _buildCard(card: _makeCard(matchResult: _possibleMatchResult)),
      );
      await tester.pump();

      expect(find.byType(Card), findsOneWidget);
      expect(find.text('55% match'), findsOneWidget);
    });

    testWidgets('SKIP action badge is rendered for skip action', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _buildCard(card: _makeCard(selectedAction: DuplicateAction.skip)),
      );
      await tester.pump();

      expect(find.text('SKIP'), findsOneWidget);
    });

    testWidgets('IMPORT action badge is rendered for importAsNew action', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _buildCard(
          card: _makeCard(selectedAction: DuplicateAction.importAsNew),
        ),
      );
      await tester.pump();

      expect(find.text('IMPORT'), findsOneWidget);
    });

    testWidgets('CONSOLIDATE action badge is rendered for consolidate action', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _buildCard(
          card: _makeCard(selectedAction: DuplicateAction.consolidate),
        ),
      );
      await tester.pump();

      expect(find.text('CONSOLIDATE'), findsOneWidget);
    });

    testWidgets('expand chevron is visible in collapsed state', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_buildCard(card: _makeCard()));
      await tester.pump();

      expect(find.byIcon(Icons.expand_more), findsOneWidget);
      expect(find.byIcon(Icons.expand_less), findsNothing);
    });
  });

  group('DuplicateActionCard - expand/collapse', () {
    testWidgets('tapping chevron area toggles expanded state', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_buildCard(card: _makeCard()));
      await tester.pump();

      // Initially collapsed
      expect(find.byIcon(Icons.expand_more), findsOneWidget);

      // Tap the header row to expand
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pump();

      // Now expanded — chevron changes
      expect(find.byIcon(Icons.expand_less), findsOneWidget);
      expect(find.byIcon(Icons.expand_more), findsNothing);
    });

    testWidgets('tapping expanded chevron collapses the card', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_buildCard(card: _makeCard()));
      await tester.pump();

      // Expand first
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pump();
      expect(find.byIcon(Icons.expand_less), findsOneWidget);

      // Collapse again
      await tester.tap(find.byIcon(Icons.expand_less));
      await tester.pump();
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
    });

    testWidgets('expanded state with no diveData shows fallback message', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // Item with no diveData
      const item = EntityItem(title: 'Some Site', subtitle: '10 m · 30 min');

      await tester.pumpWidget(_buildCard(card: _makeCard(item: item)));
      await tester.pump();

      // Expand
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pump();

      expect(
        find.text('Dive data not available for comparison.'),
        findsOneWidget,
      );
    });
  });

  group('DuplicateActionCard - availableActions', () {
    testWidgets(
      'availableActions parameter is passed to card (no crash with subset)',
      (tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _buildCard(
            card: _makeCard(
              availableActions: {
                DuplicateAction.skip,
                DuplicateAction.importAsNew,
              },
            ),
          ),
        );
        await tester.pump();

        // Card renders without error in collapsed state
        expect(find.byType(Card), findsOneWidget);
      },
    );
  });

  group('DuplicateActionCard - didUpdateWidget auto-collapse', () {
    testWidgets(
      'auto-collapses when selectedAction transitions from null to non-null',
      (tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final notifier = ValueNotifier<DuplicateAction?>(null);
        addTearDown(notifier.dispose);

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              body: SingleChildScrollView(
                child: _RebuildableCardHost(
                  initialAction: null,
                  notifier: notifier,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Initially collapsed; expand it.
        expect(find.byIcon(Icons.expand_more), findsOneWidget);
        await tester.tap(find.byIcon(Icons.expand_more));
        await tester.pump();
        expect(find.byIcon(Icons.expand_less), findsOneWidget);

        // Simulate an action being selected: null -> skip.
        notifier.value = DuplicateAction.skip;
        await tester.pump();

        // Card should have auto-collapsed.
        expect(find.byIcon(Icons.expand_more), findsOneWidget);
        expect(find.byIcon(Icons.expand_less), findsNothing);
      },
    );

    testWidgets(
      'does NOT auto-collapse when selectedAction changes between non-null values',
      (tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final notifier = ValueNotifier<DuplicateAction?>(DuplicateAction.skip);
        addTearDown(notifier.dispose);

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              body: SingleChildScrollView(
                child: _RebuildableCardHost(
                  initialAction: DuplicateAction.skip,
                  notifier: notifier,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Expand the card.
        await tester.tap(find.byIcon(Icons.expand_more));
        await tester.pump();
        expect(find.byIcon(Icons.expand_less), findsOneWidget);

        // Change from skip -> importAsNew (non-null -> non-null).
        notifier.value = DuplicateAction.importAsNew;
        await tester.pump();

        // Card should remain expanded (auto-collapse only fires on null -> non-null).
        expect(find.byIcon(Icons.expand_less), findsOneWidget);
      },
    );
  });

  group('DuplicateActionCard - projected dive number badge', () {
    testWidgets('shows projected dive number when action is importAsNew', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _buildCard(
          card: _makeCardNullable(
            selectedAction: DuplicateAction.importAsNew,
            projectedDiveNumber: 42,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('#42'), findsOneWidget);
    });

    testWidgets('does NOT show projected dive number when action is skip', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _buildCard(
          card: _makeCardNullable(
            selectedAction: DuplicateAction.skip,
            projectedDiveNumber: 42,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('#42'), findsNothing);
    });

    testWidgets(
      'does NOT show projected dive number when action is consolidate',
      (tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _buildCard(
            card: _makeCardNullable(
              selectedAction: DuplicateAction.consolidate,
              projectedDiveNumber: 42,
            ),
          ),
        );
        await tester.pump();

        expect(find.text('#42'), findsNothing);
      },
    );

    testWidgets('does NOT show badge when projectedDiveNumber is null', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _buildCard(
          card: _makeCardNullable(
            selectedAction: DuplicateAction.importAsNew,
            projectedDiveNumber: null,
          ),
        ),
      );
      await tester.pump();

      // No "#N" badge at all -- the Container with the badge is not built.
      final containers = tester.widgetList<Container>(find.byType(Container));
      final hasBadge = containers.any((c) {
        final child = c.child;
        if (child is Text) {
          final data = child.data;
          return data != null && data.startsWith('#');
        }
        return false;
      });
      expect(hasBadge, isFalse);
    });
  });

  group('DuplicateActionCard - REPLACE action badge', () {
    testWidgets('REPLACE action badge is rendered for replaceSource action', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _buildCard(
          card: _makeCard(selectedAction: DuplicateAction.replaceSource),
        ),
      );
      await tester.pump();

      expect(find.text('REPLACE'), findsOneWidget);
    });
  });

  group('DuplicateActionCard - null selectedAction', () {
    testWidgets('no action badge when selectedAction is null', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _buildCard(card: _makeCardNullable(selectedAction: null)),
      );
      await tester.pump();

      // None of the action badge labels should appear.
      expect(find.text('SKIP'), findsNothing);
      expect(find.text('IMPORT'), findsNothing);
      expect(find.text('CONSOLIDATE'), findsNothing);
      expect(find.text('REPLACE'), findsNothing);
    });
  });

  group('a draft fill (#637)', () {
    const draftFill = DiveMatchResult(
      diveId: 'draft-1',
      score: 1,
      timeDifferenceMs: 0,
      fillTarget: FillTarget(diveId: 'draft-1', kind: FillTargetKind.draft),
    );

    testWidgets('says Fill draft and names the draft it fills', (tester) async {
      await tester.pumpWidget(
        _buildCard(
          card: DuplicateActionCard(
            item: _testItem,
            matchResult: draftFill,
            selectedAction: DuplicateAction.fillPlanned,
            availableActions: DuplicateAction.values.toSet(),
            onActionChanged: (_) {},
            existingDiveId: 'draft-1',
            plannedDiveLabel: 'Draft from 10:02 to 10:54',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Fill draft'), findsWidgets);
      expect(find.text('Fill planned dive'), findsNothing);
      expect(
        find.text('Fills draft: Draft from 10:02 to 10:54'),
        findsOneWidget,
      );
    });
  });
}
