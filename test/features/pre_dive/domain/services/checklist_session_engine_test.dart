import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/pre_dive/domain/services/checklist_session_engine.dart';

void main() {
  final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);

  PreDiveSession session({
    bool strict = false,
    PreDiveSessionStatus status = PreDiveSessionStatus.inProgress,
  }) => PreDiveSession(
    id: 's1',
    templateName: 'T',
    strictOrder: strict,
    startedAt: now,
    status: status,
    createdAt: now,
    updatedAt: now,
  );

  PreDiveSessionItem item(
    int order, {
    PreDiveItemState state = PreDiveItemState.pending,
    bool required = false,
  }) => PreDiveSessionItem(
    id: 'i$order',
    sessionId: 's1',
    title: 'Item $order',
    sortOrder: order,
    state: state,
    isRequired: required,
    createdAt: now,
    updatedAt: now,
  );

  group('nextActionableItem / isItemActionable', () {
    test('free order: every pending item is actionable', () {
      final items = [item(0, state: PreDiveItemState.done), item(1), item(2)];
      final s = session();
      expect(
        ChecklistSessionEngine.isItemActionable(s, items, items[1]),
        isTrue,
      );
      expect(
        ChecklistSessionEngine.isItemActionable(s, items, items[2]),
        isTrue,
      );
      expect(
        ChecklistSessionEngine.isItemActionable(s, items, items[0]),
        isFalse,
      );
    });

    test('strict order: only the first pending item is actionable', () {
      final items = [item(0, state: PreDiveItemState.done), item(1), item(2)];
      final s = session(strict: true);
      expect(ChecklistSessionEngine.nextActionableItem(s, items)!.id, 'i1');
      expect(
        ChecklistSessionEngine.isItemActionable(s, items, items[1]),
        isTrue,
      );
      expect(
        ChecklistSessionEngine.isItemActionable(s, items, items[2]),
        isFalse,
      );
    });

    test('locked session: nothing is actionable', () {
      final items = [item(0)];
      final s = session(status: PreDiveSessionStatus.completed);
      expect(
        ChecklistSessionEngine.isItemActionable(s, items, items[0]),
        isFalse,
      );
      expect(ChecklistSessionEngine.nextActionableItem(s, items), isNull);
    });
  });

  group('canComplete', () {
    test('truth table over required/optional and states', () {
      // required pending -> false
      expect(
        ChecklistSessionEngine.canComplete([item(0, required: true)]),
        isFalse,
      );
      // required skipped -> false (skip is not a valid required outcome)
      expect(
        ChecklistSessionEngine.canComplete([
          item(0, required: true, state: PreDiveItemState.skipped),
        ]),
        isFalse,
      );
      // required done -> true
      expect(
        ChecklistSessionEngine.canComplete([
          item(0, required: true, state: PreDiveItemState.done),
        ]),
        isTrue,
      );
      // required flagged -> true (informed decision, confirmed in UI)
      expect(
        ChecklistSessionEngine.canComplete([
          item(0, required: true, state: PreDiveItemState.flagged),
        ]),
        isTrue,
      );
      // optional pending does not block
      expect(
        ChecklistSessionEngine.canComplete([
          item(0),
          item(1, required: true, state: PreDiveItemState.done),
        ]),
        isTrue,
      );
      // empty list completes
      expect(ChecklistSessionEngine.canComplete(const []), isTrue);
    });
  });

  test('flaggedCount and resolvedCount', () {
    final items = [
      item(0, state: PreDiveItemState.flagged),
      item(1, state: PreDiveItemState.done),
      item(2),
    ];
    expect(ChecklistSessionEngine.flaggedCount(items), 1);
    expect(ChecklistSessionEngine.resolvedCount(items), 2);
  });

  group('pause re-check (#6075)', () {
    final t0 = DateTime(2026, 12, 13, 7, 35);
    const tenMinutes = Duration(minutes: 10);

    PreDiveSessionItem step(
      int order,
      PreDiveItemState state, {
      DateTime? at,
      DateTime? reconfirmedAt,
      DateTime? recheckFailedAt,
    }) => item(order, state: state).copyWith(
      completedAt: at,
      reconfirmedAt: reconfirmedAt,
      recheckFailedAt: recheckFailedAt,
    );

    PreDiveSessionItem done(
      int order,
      DateTime at, {
      DateTime? reconfirmedAt,
    }) => step(
      order,
      PreDiveItemState.done,
      at: at,
      reconfirmedAt: reconfirmedAt,
    );

    PreDiveSessionItem pending(int order, {DateTime? recheckFailedAt}) =>
        step(order, PreDiveItemState.pending, recheckFailedAt: recheckFailedAt);

    bool due(
      List<PreDiveSessionItem> items, {
      required DateTime now,
      bool strict = true,
      PreDiveSessionStatus status = PreDiveSessionStatus.inProgress,
      Duration? pause = tenMinutes,
    }) => ChecklistSessionEngine.isRecheckDue(
      session: session(strict: strict, status: status),
      items: items,
      pause: pause,
      now: now,
    );

    test('due once the pause has passed since the last tick', () {
      final items = [done(0, t0), pending(1)];
      expect(due(items, now: t0.add(tenMinutes)), isFalse);
      expect(due(items, now: t0.add(const Duration(minutes: 11))), isTrue);
    });

    test('never due on a free-order or locked run, or with the pause off', () {
      final items = [done(0, t0), pending(1)];
      final late = t0.add(const Duration(hours: 2));
      expect(due(items, now: late), isTrue);
      expect(due(items, now: late, strict: false), isFalse);
      expect(
        due(items, now: late, status: PreDiveSessionStatus.completed),
        isFalse,
      );
      expect(
        due(items, now: late, status: PreDiveSessionStatus.aborted),
        isFalse,
      );
      expect(due(items, now: late, pause: null), isFalse);
    });

    test('no candidate, never due', () {
      final late = t0.add(const Duration(hours: 2));
      final after = t0.add(const Duration(minutes: 1));
      expect(due(const [], now: late), isFalse);
      expect(due([pending(0), pending(1)], now: late), isFalse);
      expect(
        due([step(0, PreDiveItemState.skipped, at: t0), pending(1)], now: late),
        isFalse,
      );
      // The latest resolved step was flagged: it claims no completion, and
      // the done step before it is not asked about in its place.
      expect(
        due([
          done(0, t0),
          step(1, PreDiveItemState.flagged, at: after),
          pending(2),
        ], now: late),
        isFalse,
      );
    });

    test('the candidate is the latest tick, not the last row', () {
      final items = [
        done(0, t0.add(const Duration(minutes: 5))),
        done(1, t0),
        pending(2),
      ];
      expect(ChecklistSessionEngine.recheckCandidate(items)!.id, 'i0');
    });

    test('equal tick times pick the later item in the list', () {
      expect(
        ChecklistSessionEngine.recheckCandidate([done(0, t0), done(1, t0)])!.id,
        'i1',
      );
    });

    test('a valid re-confirmation restarts the pause', () {
      final items = [
        done(0, t0, reconfirmedAt: t0.add(const Duration(minutes: 30))),
        pending(1),
      ];
      expect(due(items, now: t0.add(const Duration(minutes: 35))), isFalse);
      expect(due(items, now: t0.add(const Duration(minutes: 41))), isTrue);
    });

    test('a stale re-confirmation does not restart it', () {
      final items = [
        done(0, t0, reconfirmedAt: t0.subtract(const Duration(hours: 1))),
        pending(1),
      ];
      expect(due(items, now: t0.add(const Duration(minutes: 11))), isTrue);
    });

    test('a No on one step does not make the step before it due', () {
      final no = t0.add(const Duration(minutes: 20));
      final items = [done(0, t0), pending(1, recheckFailedAt: no), pending(2)];
      expect(ChecklistSessionEngine.recheckCandidate(items)!.id, 'i0');
      expect(ChecklistSessionEngine.recheckReference(items), no);
      expect(due(items, now: no.add(const Duration(minutes: 1))), isFalse);
      expect(due(items, now: no.add(const Duration(minutes: 11))), isTrue);
    });

    test('a settled moment restarts the pause, an older one does not', () {
      final items = [done(0, t0), pending(1)];
      final settled = t0.add(const Duration(minutes: 20));
      bool dueAt(DateTime now, DateTime settledAt) =>
          ChecklistSessionEngine.isRecheckDue(
            session: session(strict: true),
            items: items,
            pause: tenMinutes,
            now: now,
            settledAt: settledAt,
          );
      expect(dueAt(settled.add(const Duration(minutes: 5)), settled), isFalse);
      expect(dueAt(settled.add(const Duration(minutes: 11)), settled), isTrue);
      expect(
        dueAt(
          t0.add(const Duration(minutes: 11)),
          t0.subtract(const Duration(hours: 1)),
        ),
        isTrue,
      );
    });

    test('a clock that moved back is never due', () {
      expect(
        due([
          done(0, t0),
          pending(1),
        ], now: t0.subtract(const Duration(hours: 3))),
        isFalse,
      );
    });

    test('a finished list is still due, so Complete can ask', () {
      expect(due([done(0, t0)], now: t0.add(const Duration(hours: 1))), isTrue);
    });
  });
}
