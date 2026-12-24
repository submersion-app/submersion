import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_bulk_delete_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_snapshot.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_list_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/highlight_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_content.dart';
import 'package:submersion/shared/selection/selection_controller.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/shared/widgets/hold_to_edit/hold_to_edit.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/select_items_menu.dart';
import '../../../../helpers/test_app.dart';
import '../../../../support/haptics_recorder.dart';

DiveSummary summary(String id, [DateTime? dt]) =>
    DiveSummary(id: id, dateTime: dt ?? DateTime(2026, 1, 1), sortTimestamp: 0);

Dive _makeDive({required String id, DiveSite? site, DateTime? dateTime}) {
  final dt = dateTime ?? DateTime(2026, 1, 1);
  return Dive(id: id, dateTime: dt, entryTime: dt, site: site);
}

/// Fake [DiveRepository] for the combine dialog's `getDivesByIds`.
class _FakeDiveRepository implements DiveRepository {
  _FakeDiveRepository(this.dives);
  final List<Dive> dives;

  @override
  Future<List<Dive>> getDivesByIds(List<String> ids) async =>
      dives.where((d) => ids.contains(d.id)).toList();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fake [DiveMergeService] whose `apply` returns a canned merged dive.
class _StubMergeService implements DiveMergeService {
  _StubMergeService(this.mergedDiveId);
  final String mergedDiveId;

  @override
  Future<DiveMergeOutcome> apply(List<String> diveIds) async =>
      DiveMergeOutcome(
        mergedDive: Dive(id: mergedDiveId, dateTime: DateTime(2026, 1, 1)),
        snapshot: DiveMergeSnapshot(
          mergedDiveId: mergedDiveId,
          diveRows: const [],
          tankRows: const [],
          weightRows: const [],
          customFieldRows: const [],
          equipmentRows: const [],
          diveTypeRows: const [],
          tagRows: const [],
          buddyRows: const [],
          sightingRows: const [],
          eventRows: const [],
          gasSwitchRows: const [],
          dataSourceRows: const [],
          tideRows: const [],
          mediaDiveIds: const {},
        ),
      );

  final undone = <String>[];

  @override
  Future<void> undo(DiveMergeSnapshot snapshot) async =>
      undone.add(snapshot.mergedDiveId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Stand-in for [PaginatedDiveListNotifier] that serves a fixed list of
/// dives without touching the database. Mirrors the equivalent mock in
/// dive_list_content_test.dart.
class _MockPaginatedNotifier
    extends StateNotifier<AsyncValue<PaginatedDiveListState>>
    implements PaginatedDiveListNotifier {
  _MockPaginatedNotifier(List<DiveSummary> dives, {this.afterRefresh})
    : super(
        AsyncValue.data(PaginatedDiveListState(dives: dives, hasMore: false)),
      );

  /// When set, [refresh] swaps the list to this -- simulating the DB reload
  /// after a combine picking up the newly created merged dive.
  final List<DiveSummary>? afterRefresh;

  @override
  Future<void> refresh() async {
    if (afterRefresh != null) {
      state = AsyncValue.data(
        PaginatedDiveListState(dives: afterRefresh!, hasMore: false),
      );
    }
  }

  // Scrolling to the bottom trips the list's load-more listener.
  @override
  Future<void> loadNextPage() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// [_MockPaginatedNotifier] with a bulk delete whose Undo reports [complete].
class _UndoableNotifier extends _MockPaginatedNotifier {
  _UndoableNotifier(super.dives, {required this.complete});

  final bool complete;

  @override
  Future<DeletedDives> bulkDeleteDives(List<String> ids) async => DeletedDives(
    dives: [for (final id in ids) _makeDive(id: id)],
    operationId: 'operation',
    documents: const [],
  );

  @override
  Future<bool> restoreDives(DeletedDives deleted) async => complete;
}

void main() {
  /// The Combine bulk action, keyed by SelectionAppBar.
  final combineButton = find.byKey(const ValueKey('selection_action_combine'));

  // Range selection moved to the shared selection package as idsInRange,
  // which works on ids rather than DiveSummary so every surface can use it.
  // Kept here against the dive id list to prove the dive path still behaves.
  test('idsInRange returns inclusive span regardless of direction', () {
    final ids = ['a', 'b', 'c', 'd'].map(summary).map((d) => d.id).toList();
    expect(idsInRange(ids, 'b', 'd'), ['b', 'c', 'd']);
    expect(idsInRange(ids, 'd', 'b'), ['b', 'c', 'd']); // reversed
    expect(idsInRange(ids, 'c', 'c'), ['c']); // single
  });

  test('inDateRange includes dives on the boundary days', () {
    final r = DateTimeRange(
      start: DateTime(2026, 6, 1),
      end: DateTime(2026, 6, 3),
    );
    expect(inDateRange(summary('a', DateTime(2026, 6, 1, 8)), r), isTrue);
    expect(inDateRange(summary('b', DateTime(2026, 6, 3, 23)), r), isTrue);
    expect(inDateRange(summary('c', DateTime(2026, 5, 31)), r), isFalse);
  });

  for (final holdToEdit in const [false, true]) {
    final setting = holdToEdit ? 'on' : 'off';
    testWidgets('long-press on a dive row does not enter selection mode '
        '(hold to edit $setting)', (tester) async {
      final summaries = [
        _makeDive(
          id: 'd1',
          site: const DiveSite(id: 's1', name: 'Aaa'),
        ),
      ].map(DiveSummary.fromDive).toList();
      final base = await getBaseOverrides();
      final opened = <String?>[];

      await tester.pumpWidget(
        testApp(
          overrides: [
            ...base,
            diveListViewModeProvider.overrideWith(
              (ref) => ListViewMode.detailed,
            ),
            paginatedDiveListProvider.overrideWith(
              (ref) => _MockPaginatedNotifier(summaries),
            ),
          ],
          // Routed through the callback rather than context.push, so a row
          // that opened would show here.
          child: HoldToEditScope(
            enabled: holdToEdit,
            child: DiveListContent(
              showAppBar: false,
              onItemSelected: opened.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.longPress(
        find.byWidgetPredicate((w) => w is DiveListTile && w.diveId == 'd1'),
      );
      await tester.pumpAndSettle();

      // The contextual bar is the tell: it only exists in selection mode.
      expect(find.byKey(const ValueKey('selection_exit')), findsNothing);
      // With hold to edit on (#5732) a hold charges it: released before the
      // ring is full it neither selects, nor opens the dive as a tap would.
      // Off, the row has no long-press handler and the hold resolves as an
      // ordinary tap on release.
      expect(opened, holdToEdit ? isEmpty : ['d1']);
    });
  }

  testWidgets('the dive open in the pane has no hold-to-edit', (tester) async {
    final summaries = [
      _makeDive(
        id: 'd1',
        site: const DiveSite(id: 's1', name: 'Aaa'),
      ),
    ].map(DiveSummary.fromDive).toList();
    final base = await getBaseOverrides();
    final opened = <String?>[];

    await tester.pumpWidget(
      testApp(
        overrides: [
          ...base,
          diveListViewModeProvider.overrideWith((ref) => ListViewMode.detailed),
          paginatedDiveListProvider.overrideWith(
            (ref) => _MockPaginatedNotifier(summaries),
          ),
        ],
        // d1 is the dive the pane shows: its own lock unlocks it there, and
        // a second editor pushed over it would edit the same dive twice.
        child: HoldToEditScope(
          enabled: true,
          child: DiveListContent(
            showAppBar: false,
            selectedId: 'd1',
            onItemSelected: opened.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final finger = await tester.startGesture(
      tester.getCenter(
        find.byWidgetPredicate((w) => w is DiveListTile && w.diveId == 'd1'),
      ),
    );
    await tester.pump(HoldToEdit.holdDelay + HoldToEdit.fillTime);
    await tester.pump();
    expect(find.byKey(HoldToEdit.ringKey), findsNothing);
    await finger.up();
    await tester.pumpAndSettle();

    // No editor was pushed (there is no router here to push to); the hold
    // ends as the tap it was before.
    expect(opened, ['d1']);
  });

  testWidgets('in map mode the dive the map picked still holds to edit', (
    tester,
  ) async {
    final summaries = [
      _makeDive(
        id: 'd1',
        site: const DiveSite(id: 's1', name: 'Aaa'),
      ),
    ].map(DiveSummary.fromDive).toList();
    final base = await getBaseOverrides();

    await tester.pumpWidget(
      testApp(
        overrides: [
          ...base,
          diveListViewModeProvider.overrideWith((ref) => ListViewMode.detailed),
          paginatedDiveListProvider.overrideWith(
            (ref) => _MockPaginatedNotifier(summaries),
          ),
        ],
        // The map, not a pane, shows d1: no sitting stands beside the list.
        child: HoldToEditScope(
          enabled: true,
          child: DiveListContent(
            showAppBar: false,
            selectedId: 'd1',
            isMapMode: true,
            onItemSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final finger = await tester.startGesture(
      tester.getCenter(
        find.byWidgetPredicate((w) => w is DiveListTile && w.diveId == 'd1'),
      ),
    );
    await tester.pump(HoldToEdit.holdDelay);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(HoldToEdit.ringKey), findsOneWidget);

    // Let go early: nothing to push to here.
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('Combine action appears only with 2+ selected', (tester) async {
    final dives = [
      _makeDive(
        id: 'd1',
        site: const DiveSite(id: 's1', name: 'Aaa'),
      ),
      _makeDive(
        id: 'd2',
        site: const DiveSite(id: 's2', name: 'Bbb'),
      ),
    ];
    final summaries = dives.map(DiveSummary.fromDive).toList();
    final base = await getBaseOverrides();
    final overrides = [
      ...base,
      diveListViewModeProvider.overrideWith((ref) => ListViewMode.detailed),
      paginatedDiveListProvider.overrideWith(
        (ref) => _MockPaginatedNotifier(summaries),
      ),
    ];

    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: const DiveListContent(showAppBar: false),
      ),
    );
    await tester.pumpAndSettle();

    Finder tileFinder(String id) =>
        find.byWidgetPredicate((w) => w is DiveListTile && w.diveId == id);

    // Select, then check d1 -> selection mode with only d1 checked. Combine is
    // a baseline-adjacent extra rendered as an inline icon; below its minCount
    // of 2 it is disabled rather than hidden, so the user can see the action
    // exists and learn what it needs.
    await enterSelectionViaMenu(tester);
    await tester.tap(tileFinder('d1'));
    await tester.pumpAndSettle();
    expect(combineButton, findsOneWidget);
    expect(
      tester.widget<IconButton>(combineButton).onPressed,
      isNull,
      reason: 'Combine must be visible but disabled with one dive checked',
    );

    // Tap d2 -> two dives checked, Combine becomes enabled.
    await tester.tap(tileFinder('d2'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<IconButton>(combineButton).onPressed,
      isNotNull,
      reason: 'Combine must enable at two checked dives',
    );
  });

  testWidgets('successful combine selects the merged dive', (tester) async {
    final dives = [
      _makeDive(
        id: 'd1',
        site: const DiveSite(id: 's1', name: 'Aaa'),
        dateTime: DateTime(2026, 1, 1, 9),
      ),
      _makeDive(
        id: 'd2',
        site: const DiveSite(id: 's2', name: 'Bbb'),
        dateTime: DateTime(2026, 1, 1, 11),
      ),
    ];
    final summaries = dives.map(DiveSummary.fromDive).toList();
    final selections = <String?>[];
    final base = await getBaseOverrides();
    final overrides = [
      ...base,
      diveListViewModeProvider.overrideWith((ref) => ListViewMode.detailed),
      paginatedDiveListProvider.overrideWith(
        (ref) => _MockPaginatedNotifier(summaries),
      ),
      diveRepositoryProvider.overrideWithValue(_FakeDiveRepository(dives)),
      diveMergeServiceProvider.overrideWithValue(_StubMergeService('merged-1')),
    ];

    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: DiveListContent(
          showAppBar: false,
          onItemSelected: selections.add,
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder tileFinder(String id) =>
        find.byWidgetPredicate((w) => w is DiveListTile && w.diveId == id);

    await enterSelectionViaMenu(tester);
    await tester.tap(tileFinder('d1'));
    await tester.pumpAndSettle();
    await tester.tap(tileFinder('d2'));
    await tester.pumpAndSettle();

    await tester.tap(combineButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Combine into one dive'));
    await tester.pumpAndSettle();

    // The merged dive replaced the sources and becomes the list selection:
    // both the detail pane (onItemSelected) and the list-row highlight
    // (highlightedDiveIdProvider) must point at the merged dive.
    expect(selections, isNotEmpty);
    expect(selections.last, 'merged-1');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DiveListContent)),
    );
    expect(container.read(highlightedDiveIdProvider), 'merged-1');
  });

  for (final (complete, message) in [
    (true, 'Dives restored'),
    (false, 'Dives restored, but some recorded data could not be recovered'),
  ]) {
    testWidgets('Undo after Delete says "$message"', (tester) async {
      final haptics = recordHaptics();
      final base = await getBaseOverrides();
      await tester.pumpWidget(
        withHaptics(
          testApp(
            overrides: [
              ...base,
              diveListViewModeProvider.overrideWith(
                (ref) => ListViewMode.detailed,
              ),
              paginatedDiveListProvider.overrideWith(
                (ref) => _UndoableNotifier([
                  DiveSummary.fromDive(_makeDive(id: 'd1')),
                ], complete: complete),
              ),
            ],
            child: const DiveListContent(showAppBar: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await enterSelectionViaMenu(tester);
      await tester.tap(
        find.byWidgetPredicate((w) => w is DiveListTile && w.diveId == 'd1'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_delete')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Delete'),
        ),
      );
      await tester.pumpAndSettle();
      // The delete is confirmed under the finger (issue #5715).
      expect(haptics.where((h) => h == Haptic.medium), hasLength(1));

      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));

      expect(find.text(message), findsOneWidget);
    });
  }

  testWidgets('undoing a combine rebuilds the restored dives\' summaries', (
    tester,
  ) async {
    // The condition engine reads the summaries: the originals come back and
    // the merged dive is gone.
    final requests = <String>[];
    SensorSummaryScheduler.instance.summaryRequestListener = (ids, force) =>
        requests.add('${(ids.toList()..sort()).join(',')}:$force');
    addTearDown(
      () => SensorSummaryScheduler.instance.summaryRequestListener = null,
    );
    final dives = [
      _makeDive(
        id: 'd1',
        site: const DiveSite(id: 's1', name: 'Aaa'),
        dateTime: DateTime(2026, 1, 1, 9),
      ),
      _makeDive(
        id: 'd2',
        site: const DiveSite(id: 's2', name: 'Bbb'),
        dateTime: DateTime(2026, 1, 1, 11),
      ),
    ];
    final merge = _StubMergeService('merged-1');
    final base = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...base,
          diveListViewModeProvider.overrideWith((ref) => ListViewMode.detailed),
          paginatedDiveListProvider.overrideWith(
            (ref) => _MockPaginatedNotifier(
              dives.map(DiveSummary.fromDive).toList(),
            ),
          ),
          diveRepositoryProvider.overrideWithValue(_FakeDiveRepository(dives)),
          diveMergeServiceProvider.overrideWithValue(merge),
        ],
        child: const DiveListContent(showAppBar: false),
      ),
    );
    await tester.pumpAndSettle();
    Finder tileFinder(String id) =>
        find.byWidgetPredicate((w) => w is DiveListTile && w.diveId == id);
    await enterSelectionViaMenu(tester);
    await tester.tap(tileFinder('d1'));
    await tester.pumpAndSettle();
    await tester.tap(tileFinder('d2'));
    await tester.pumpAndSettle();
    await tester.tap(combineButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Combine into one dive'));
    await tester.pumpAndSettle();
    expect(requests, ['d1,d2,merged-1:true'], reason: 'the combine itself');

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(merge.undone, ['merged-1']);
    expect(requests, ['d1,d2,merged-1:true', 'd1,d2,merged-1:true']);
  });

  testWidgets('successful combine scrolls the merged dive into view', (
    tester,
  ) async {
    final sources = [
      _makeDive(id: 'd0', dateTime: DateTime(2026, 1, 1, 9)),
      _makeDive(id: 'd1', dateTime: DateTime(2026, 1, 1, 10)),
    ];
    final fillers = [
      for (var i = 0; i < 30; i++)
        _makeDive(id: 'f$i', dateTime: DateTime(2026, 1, 2, 0, i)),
    ];
    final merged = _makeDive(id: 'merged-1', dateTime: DateTime(2025, 1, 1));

    // Before combine the list shows the sources plus fillers (no merged dive).
    // After the reload it becomes the fillers plus the merged dive at the very
    // bottom -- off-screen until the list scrolls to it.
    final before = [...sources, ...fillers].map(DiveSummary.fromDive).toList();
    final after = [...fillers, merged].map(DiveSummary.fromDive).toList();

    final base = await getBaseOverrides();
    final overrides = [
      ...base,
      diveListViewModeProvider.overrideWith((ref) => ListViewMode.detailed),
      paginatedDiveListProvider.overrideWith(
        (ref) => _MockPaginatedNotifier(before, afterRefresh: after),
      ),
      diveRepositoryProvider.overrideWithValue(_FakeDiveRepository(sources)),
      diveMergeServiceProvider.overrideWithValue(_StubMergeService('merged-1')),
    ];

    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: const DiveListContent(showAppBar: false),
      ),
    );
    await tester.pumpAndSettle();

    Finder tileFinder(String id) =>
        find.byWidgetPredicate((w) => w is DiveListTile && w.diveId == id);

    // Merged dive not present / off-screen before the combine.
    expect(tileFinder('merged-1'), findsNothing);

    await enterSelectionViaMenu(tester);
    await tester.tap(tileFinder('d0'));
    await tester.pumpAndSettle();
    await tester.tap(tileFinder('d1'));
    await tester.pumpAndSettle();
    await tester.tap(combineButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Combine into one dive'));
    await tester.pumpAndSettle();

    // The reloaded list scrolled the merged dive into view.
    expect(tileFinder('merged-1'), findsOneWidget);
  });
}
