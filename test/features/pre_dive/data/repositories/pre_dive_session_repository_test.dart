import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/equipment/domain/entities/overdue_service_entry.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_session_repository.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_template_repository.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart'
    as domain;
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart'
    as domain;

import '../../../../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PreDiveSessionRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = PreDiveSessionRepository();
    // Persist the template row so the session's template FK resolves.
    await PreDiveTemplateRepository().createTemplate(
      domain.PreDiveChecklistTemplate(
        id: 'tpl-1',
        name: 'CCR Build',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  final now = DateTime.now();

  Future<void> insertDiver(String id) async {
    final db = DatabaseService.instance.database;
    await db.customStatement(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('$id', '$id', 0, 0)",
    );
  }

  Future<void> insertDive(String id) async {
    final db = DatabaseService.instance.database;
    await db.customStatement(
      'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
      "VALUES ('$id', 0, 0, 0)",
    );
  }

  Future<int> tombstoneCount(String entityType, String recordId) async {
    final db = DatabaseService.instance.database;
    final rows = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM deletion_log '
          'WHERE entity_type = ? AND record_id = ?',
          variables: [Variable(entityType), Variable(recordId)],
        )
        .get();
    return rows.first.read<int>('n');
  }

  domain.PreDiveChecklistTemplate template({bool strict = false}) =>
      domain.PreDiveChecklistTemplate(
        id: 'tpl-1',
        name: 'CCR Build',
        strictOrder: strict,
        createdAt: now,
        updatedAt: now,
      );

  domain.PreDiveSessionItem draft(String title, {int order = 0}) =>
      domain.PreDiveSessionItem(
        id: '',
        sessionId: '',
        title: title,
        sortOrder: order,
        createdAt: now,
        updatedAt: now,
      );

  Future<domain.PreDiveSession> start({bool strict = false}) =>
      repository.startSession(
        template: template(strict: strict),
        items: [draft('A'), draft('B', order: 1)],
      );

  test('startSession snapshots template name and strictOrder', () async {
    final session = await start(strict: true);
    expect(session.id, isNotEmpty);
    expect(session.templateName, 'CCR Build');
    expect(session.strictOrder, isTrue);
    expect(session.status, domain.PreDiveSessionStatus.inProgress);
    final items = await repository.getItemsForSession(session.id);
    expect(items.map((i) => i.title).toList(), ['A', 'B']);
    expect(items.every((i) => i.sessionId == session.id), isTrue);
    expect(items.every((i) => i.id.isNotEmpty), isTrue);
  });

  test('updateItemState stamps and clears completedAt', () async {
    final session = await start();
    final items = await repository.getItemsForSession(session.id);
    await repository.updateItemState(
      sessionId: session.id,
      itemId: items[0].id,
      state: domain.PreDiveItemState.done,
    );
    var reread = await repository.getItemsForSession(session.id);
    expect(reread[0].state, domain.PreDiveItemState.done);
    expect(reread[0].completedAt, isNotNull);
    await repository.updateItemState(
      sessionId: session.id,
      itemId: items[0].id,
      state: domain.PreDiveItemState.pending,
    );
    reread = await repository.getItemsForSession(session.id);
    expect(reread[0].completedAt, isNull);
  });

  test('flag with note and value round-trip', () async {
    final session = await start();
    final items = await repository.getItemsForSession(session.id);
    await repository.updateItemState(
      sessionId: session.id,
      itemId: items[1].id,
      state: domain.PreDiveItemState.flagged,
      valueNumber: 7.9,
      note: 'cell 2 sluggish',
    );
    final reread = await repository.getItemsForSession(session.id);
    expect(reread[1].state, domain.PreDiveItemState.flagged);
    expect(reread[1].valueNumber, 7.9);
    expect(reread[1].note, 'cell 2 sluggish');
  });

  test('updateItemState freezes the overdue-services snapshot when leaving '
      'pending, and clears it back to null on reset', () async {
    final session = await start();
    final items = await repository.getItemsForSession(session.id);
    const entries = [
      OverdueServiceEntry(kindName: 'Visual inspection', divesRemaining: -2),
    ];
    await repository.updateItemState(
      sessionId: session.id,
      itemId: items[0].id,
      state: domain.PreDiveItemState.done,
      overdueServices: entries,
    );
    var reread = await repository.getItemsForSession(session.id);
    expect(reread[0].overdueServices, entries);

    await repository.updateItemState(
      sessionId: session.id,
      itemId: items[0].id,
      state: domain.PreDiveItemState.pending,
      overdueServices: entries,
    );
    reread = await repository.getItemsForSession(session.id);
    // Reset always clears the frozen snapshot, even if a caller (wrongly)
    // passes a non-null value along with the pending transition.
    expect(reread[0].overdueServices, isNull);
  });

  test(
    'updateItemState with no overdueServices passed leaves it null',
    () async {
      final session = await start();
      final items = await repository.getItemsForSession(session.id);
      await repository.updateItemState(
        sessionId: session.id,
        itemId: items[0].id,
        state: domain.PreDiveItemState.done,
      );
      final reread = await repository.getItemsForSession(session.id);
      expect(reread[0].overdueServices, isNull);
    },
  );

  test('completed sessions are immutable', () async {
    final session = await start();
    final items = await repository.getItemsForSession(session.id);
    await repository.completeSession(session.id);
    final locked = await repository.getSessionById(session.id);
    expect(locked!.status, domain.PreDiveSessionStatus.completed);
    expect(locked.completedAt, isNotNull);
    expect(
      () => repository.updateItemState(
        sessionId: session.id,
        itemId: items[0].id,
        state: domain.PreDiveItemState.done,
      ),
      throwsStateError,
    );
    expect(() => repository.completeSession(session.id), throwsStateError);
    expect(() => repository.abortSession(session.id), throwsStateError);
  });

  test('a run with a required step pending is not completed', () async {
    final session = await repository.startSession(
      template: template(),
      items: [draft('A').copyWith(isRequired: true), draft('B', order: 1)],
    );

    expect(await repository.completeSession(session.id), isFalse);

    final open = (await repository.getSessionById(session.id))!;
    expect(open.status, domain.PreDiveSessionStatus.inProgress);
    expect(open.completedAt, isNull);

    await repository.updateItemState(
      sessionId: session.id,
      itemId: (await repository.getItemsForSession(session.id)).first.id,
      state: domain.PreDiveItemState.done,
    );
    expect(await repository.completeSession(session.id), isTrue);
    expect(
      (await repository.getSessionById(session.id))!.status,
      domain.PreDiveSessionStatus.completed,
    );
  });

  test('link and unlink work on locked sessions', () async {
    await insertDive('dive-1');
    final session = await start();
    await repository.completeSession(session.id);
    await repository.linkToDive(session.id, 'dive-1');
    expect((await repository.getSessionForDive('dive-1'))!.id, session.id);
    expect(await repository.getUnlinkedSessions(), isEmpty);
    await repository.unlinkFromDive(session.id);
    expect(await repository.getSessionForDive('dive-1'), isNull);
    expect(await repository.getUnlinkedSessions(), hasLength(1));
  });

  test('getLinkedDiveIds reports which dives are already spoken for', () async {
    // The manual link picker (#1066) must not offer a dive that already has a
    // run, the same one-to-one rule ChecklistDiveLinker enforces.
    await insertDive('dive-1');
    await insertDive('dive-2');
    expect(await repository.getLinkedDiveIds(), isEmpty);

    final session = await start();
    await repository.linkToDive(session.id, 'dive-1');
    expect(await repository.getLinkedDiveIds(), {'dive-1'});

    await repository.unlinkFromDive(session.id);
    expect(await repository.getLinkedDiveIds(), isEmpty);
  });

  test('getActiveSession returns latest inProgress only', () async {
    final s1 = await start();
    await repository.completeSession(s1.id);
    final s2 = await start();
    expect((await repository.getActiveSession())!.id, s2.id);
    await repository.abortSession(s2.id);
    expect(await repository.getActiveSession(), isNull);
  });

  test(
    'getSessionStats counts totals, resolved and flagged per session',
    () async {
      final s1 = await start();
      final s1Items = await repository.getItemsForSession(s1.id);
      await repository.updateItemState(
        sessionId: s1.id,
        itemId: s1Items[0].id,
        state: domain.PreDiveItemState.flagged,
      );
      await repository.completeSession(s1.id);

      final s2 = await start();
      final s2Items = await repository.getItemsForSession(s2.id);
      await repository.updateItemState(
        sessionId: s2.id,
        itemId: s2Items[0].id,
        state: domain.PreDiveItemState.done,
      );
      await repository.updateItemState(
        sessionId: s2.id,
        itemId: s2Items[1].id,
        state: domain.PreDiveItemState.skipped,
      );

      final stats = await repository.getSessionStats();

      // s1: one flagged (which also counts as resolved), one still pending.
      expect(stats[s1.id]!.total, 2);
      expect(stats[s1.id]!.resolved, 1);
      expect(stats[s1.id]!.flagged, 1);
      // s2: done + skipped are both resolved, neither is flagged.
      expect(stats[s2.id]!.total, 2);
      expect(stats[s2.id]!.resolved, 2);
      expect(stats[s2.id]!.flagged, 0);
    },
  );

  test('getSessionStats omits sessions belonging to another diver', () async {
    await insertDiver('me');
    await insertDiver('someone-else');
    // An unscoped session stays visible to every diver.
    final mine = await start();
    final theirs = await repository.startSession(
      template: template(),
      items: [draft('A')],
      diverId: 'someone-else',
    );

    final stats = await repository.getSessionStats(diverId: 'me');

    expect(stats.containsKey(mine.id), isTrue);
    expect(stats.containsKey(theirs.id), isFalse);
  });

  test('getItemsForSessions returns items grouped by session id', () async {
    final s1 = await start();
    final s2 = await start();

    final grouped = await repository.getItemsForSessions([s1.id, s2.id]);

    expect(grouped[s1.id]!.map((i) => i.title).toList(), ['A', 'B']);
    expect(grouped[s2.id]!.map((i) => i.title).toList(), ['A', 'B']);
  });

  test('getItemsForSessions returns an empty map for no ids', () async {
    await start();
    expect(await repository.getItemsForSessions([]), isEmpty);
  });

  test('deleteSession tombstones session and items', () async {
    final session = await start();
    final items = await repository.getItemsForSession(session.id);
    await repository.deleteSession(session.id);
    expect(await repository.getSessionById(session.id), isNull);
    expect(await repository.getItemsForSession(session.id), isEmpty);
    expect(items, hasLength(2));
    expect(await tombstoneCount('preDiveSessions', session.id), 1);
    for (final it in items) {
      expect(await tombstoneCount('preDiveSessionItems', it.id), 1);
    }
  });

  group('sections (#3360)', () {
    // startSession mints a fresh id for a section whose id arrives blank
    // (same as it does for items), so an item referencing a section by id
    // must be given that section's REAL id upfront -- a non-blank id here,
    // not the empty placeholder other drafts leave for the repository to
    // fill in.
    domain.PreDiveSessionSection sectionDraft(String title, {int order = 0}) =>
        domain.PreDiveSessionSection(
          id: 'section-${title.toLowerCase()}',
          sessionId: '',
          title: title,
          sortOrder: order,
          createdAt: now,
          updatedAt: now,
        );

    test('startSession persists sections and links items to them', () async {
      final section = sectionDraft('Assembly');
      final session = await repository.startSession(
        template: template(),
        sections: [section],
        items: [draft('A').copyWith(sectionId: section.id)],
      );

      final sections = await repository.getSectionsForSession(session.id);
      expect(sections.single.title, 'Assembly');
      final items = await repository.getItemsForSession(session.id);
      expect(items.single.sectionId, sections.single.id);
    });

    test(
      'a session with no sections has none, items stay unsectioned',
      () async {
        final session = await start();
        expect(await repository.getSectionsForSession(session.id), isEmpty);
        final items = await repository.getItemsForSession(session.id);
        expect(items.every((i) => i.sectionId == null), isTrue);
      },
    );

    test(
      'getSectionsForSessions returns sections grouped by session id',
      () async {
        final section = sectionDraft('Cells');
        final s1 = await repository.startSession(
          template: template(),
          sections: [section],
          items: const [],
        );
        final s2 = await start();

        final grouped = await repository.getSectionsForSessions([s1.id, s2.id]);

        expect(grouped[s1.id]!.single.title, 'Cells');
        expect(grouped.containsKey(s2.id), isFalse);
      },
    );

    test('deleteSession also tombstones its sections', () async {
      final section = sectionDraft('Assembly');
      final session = await repository.startSession(
        template: template(),
        sections: [section],
        items: const [],
      );
      final sections = await repository.getSectionsForSession(session.id);

      await repository.deleteSession(session.id);

      expect(await repository.getSectionsForSession(session.id), isEmpty);
      expect(
        await tombstoneCount('preDiveSessionSections', sections.single.id),
        1,
      );
    });
  });

  group('cell linearity persistence (#986)', () {
    domain.PreDiveSessionItem linearityDraft({
      required String id,
      String title = 'Cell 1 mV in O2',
      String? sourceItemId,
      int order = 0,
    }) => domain.PreDiveSessionItem(
      id: id,
      sessionId: '',
      title: title,
      sortOrder: order,
      itemType: domain.PreDiveItemType.cellLinearity,
      valueLabel: 'Cell 1',
      valueUnit: 'mV',
      sourceItemId: sourceItemId,
      createdAt: now,
      updatedAt: now,
    );

    test('startSession honours ids the composer already minted', () async {
      final session = await repository.startSession(
        template: template(),
        items: [
          domain.PreDiveSessionItem(
            id: 'pre-minted-1',
            sessionId: '',
            title: 'Cell 1 mV in air',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );
      final items = await repository.getItemsForSession(session.id);
      expect(items.single.id, 'pre-minted-1');
    });

    test('startSession still mints an id when one is blank', () async {
      final session = await repository.startSession(
        template: template(),
        items: [draft('Check air')],
      );
      final items = await repository.getItemsForSession(session.id);
      expect(items.single.id, isNotEmpty);
    });

    test('startSession persists the link', () async {
      final session = await repository.startSession(
        template: template(),
        items: [
          domain.PreDiveSessionItem(
            id: 'air1',
            sessionId: '',
            title: 'Cell 1 mV in air',
            itemType: domain.PreDiveItemType.value,
            createdAt: now,
            updatedAt: now,
          ),
          linearityDraft(id: 'o2-1', sourceItemId: 'air1', order: 1),
        ],
      );
      final items = await repository.getItemsForSession(session.id);
      final linearity = items.firstWhere((i) => i.id == 'o2-1');
      expect(linearity.itemType, domain.PreDiveItemType.cellLinearity);
      expect(linearity.sourceItemId, 'air1');
    });

    test('resolving a linearity item freezes the air reading', () async {
      final session = await repository.startSession(
        template: template(),
        items: [linearityDraft(id: 'o2-1', sourceItemId: 'air1')],
      );
      await repository.updateItemState(
        sessionId: session.id,
        itemId: 'o2-1',
        state: domain.PreDiveItemState.done,
        valueNumber: 48.0,
        sourceValueNumber: 10.1,
      );
      final item = (await repository.getItemsForSession(session.id)).single;
      expect(item.valueNumber, 48.0);
      expect(item.sourceValueNumber, 10.1);
      expect(item.linearityPercent!.round(), 99);
    });

    test('resetting clears the frozen reading but keeps the link', () async {
      final session = await repository.startSession(
        template: template(),
        items: [linearityDraft(id: 'o2-1', sourceItemId: 'air1')],
      );
      await repository.updateItemState(
        sessionId: session.id,
        itemId: 'o2-1',
        state: domain.PreDiveItemState.done,
        valueNumber: 48.0,
        sourceValueNumber: 10.1,
      );
      await repository.updateItemState(
        sessionId: session.id,
        itemId: 'o2-1',
        state: domain.PreDiveItemState.pending,
      );
      final item = (await repository.getItemsForSession(session.id)).single;
      expect(item.sourceValueNumber, isNull);
      expect(item.sourceItemId, 'air1', reason: 'the link itself survives');
    });

    test('a note edit leaves the frozen reading alone', () async {
      final session = await repository.startSession(
        template: template(),
        items: [linearityDraft(id: 'o2-1', sourceItemId: 'air1')],
      );
      await repository.updateItemState(
        sessionId: session.id,
        itemId: 'o2-1',
        state: domain.PreDiveItemState.done,
        valueNumber: 48.0,
        sourceValueNumber: 10.1,
      );
      // No sourceValueNumber passed: the frozen figure must not be wiped.
      await repository.updateItemState(
        sessionId: session.id,
        itemId: 'o2-1',
        state: domain.PreDiveItemState.done,
        note: 'cell 1 a little sluggish',
      );
      final item = (await repository.getItemsForSession(session.id)).single;
      expect(item.sourceValueNumber, 10.1);
      expect(item.note, 'cell 1 a little sluggish');
    });
  });

  group('re-check (#6075)', () {
    late domain.PreDiveSession session;
    late String itemId;

    setUp(() async {
      session = await repository.startSession(
        template: template(strict: true),
        items: [draft('Loop assembled'), draft('Next', order: 1)],
      );
      itemId = (await repository.getItemsForSession(session.id)).first.id;
    });

    Future<domain.PreDiveSessionItem> read() async =>
        (await repository.getItemsForSession(
          session.id,
        )).firstWhere((i) => i.id == itemId);

    /// Stamps are epoch milliseconds, so two writes in one test need a gap.
    Future<void> tick() =>
        Future<void>.delayed(const Duration(milliseconds: 5));

    Future<void> resolve({
      domain.PreDiveItemState state = domain.PreDiveItemState.done,
      double? valueNumber,
      String? note,
      List<OverdueServiceEntry>? overdueServices,
      double? sourceValueNumber,
    }) => repository.updateItemState(
      sessionId: session.id,
      itemId: itemId,
      state: state,
      valueNumber: valueNumber,
      note: note,
      overdueServices: overdueServices,
      sourceValueNumber: sourceValueNumber,
    );

    /// Both answer about [tickedAt], or about the tick stored now.
    Future<bool> confirm({DateTime? tickedAt}) async =>
        repository.recordReconfirmed(
          sessionId: session.id,
          itemId: itemId,
          tickedAt: tickedAt ?? (await read()).completedAt ?? now,
        );

    Future<bool> sayNo({DateTime? tickedAt}) async =>
        repository.recordRecheckFailed(
          sessionId: session.id,
          itemId: itemId,
          tickedAt: tickedAt ?? (await read()).completedAt ?? now,
        );

    test('an answer about an older tick changes nothing', () async {
      await resolve();
      final shown = (await read()).completedAt!;
      await tick();
      // Reset and ticked again on another device while the question stood.
      await resolve(state: domain.PreDiveItemState.pending);
      await resolve();
      final before = await read();

      expect(await confirm(tickedAt: shown), isFalse);
      expect(await sayNo(tickedAt: shown), isFalse);

      expect(await read(), before);
      expect(await confirm(tickedAt: before.completedAt), isTrue);
      expect(await sayNo(tickedAt: before.completedAt), isTrue);
    });

    test('a cleared reading is removed, not left as it was', () async {
      await resolve(state: domain.PreDiveItemState.flagged, valueNumber: 38);
      await resolve(state: domain.PreDiveItemState.pending);
      await repository.updateItemState(
        sessionId: session.id,
        itemId: itemId,
        state: domain.PreDiveItemState.done,
        clearsReading: true,
      );
      expect((await read()).valueNumber, isNull);
    });

    test('clearing a reading removes one written as text too', () async {
      await repository.updateItemState(
        sessionId: session.id,
        itemId: itemId,
        state: domain.PreDiveItemState.done,
        valueText: 'Full',
      );
      await resolve(state: domain.PreDiveItemState.pending);
      await repository.updateItemState(
        sessionId: session.id,
        itemId: itemId,
        state: domain.PreDiveItemState.done,
        clearsReading: true,
      );
      expect((await read()).valueText, isNull);
    });

    test('clearing the reading of a done step is a new tick', () async {
      await resolve(valueNumber: 38);
      final before = await read();
      await tick();
      await repository.updateItemState(
        sessionId: session.id,
        itemId: itemId,
        state: domain.PreDiveItemState.done,
        clearsReading: true,
      );
      final after = await read();
      expect(after.valueNumber, isNull);
      expect(after.completedAt!.isAfter(before.completedAt!), isTrue);
    });

    test('a note-only write leaves the audit record alone', () async {
      const frozen = [
        OverdueServiceEntry(kindName: 'Visual inspection', divesRemaining: -2),
      ];
      await resolve(
        valueNumber: 48,
        overdueServices: frozen,
        sourceValueNumber: 10.1,
      );
      final before = await read();
      await tick();

      // As agent access does it: the source row's reading as it is now.
      await resolve(note: 'checked twice', sourceValueNumber: 12.5);

      final after = await read();
      expect(after.note, 'checked twice');
      expect(after.completedAt, before.completedAt);
      expect(after.overdueServices, frozen);
      expect(after.sourceValueNumber, 10.1);
      expect(after.valueNumber, 48);
    });

    test('a new reading on the same state stamps a new tick time', () async {
      await resolve(valueNumber: 11);
      final before = await read();
      await tick();
      await resolve(valueNumber: 12);
      final after = await read();
      expect(after.valueNumber, 12);
      expect(after.completedAt!.isAfter(before.completedAt!), isTrue);
    });

    test('a change of state stamps a new tick time', () async {
      await resolve();
      final before = await read();
      await tick();
      await resolve(state: domain.PreDiveItemState.flagged, note: 'torn');
      expect((await read()).completedAt!.isAfter(before.completedAt!), isTrue);
    });

    test('recordReconfirmed stores a time and leaves the tick alone', () async {
      await resolve();
      final before = await read();
      await tick();
      await confirm();
      final after = await read();
      expect(after.validReconfirmedAt, isNotNull);
      expect(after.reconfirmedAfter! > Duration.zero, isTrue);
      expect(after.completedAt, before.completedAt);
      expect(after.state, domain.PreDiveItemState.done);
    });

    test(
      'recordReconfirmed does nothing to an item that is not done',
      () async {
        await confirm();
        expect((await read()).reconfirmedAt, isNull);
        await resolve(state: domain.PreDiveItemState.flagged);
        await confirm();
        expect((await read()).reconfirmedAt, isNull);
      },
    );

    test('a note-only write keeps the re-confirmation', () async {
      await resolve();
      await confirm();
      final before = await read();
      await resolve(note: 'fine');
      expect((await read()).reconfirmedAt, before.reconfirmedAt);
    });

    test(
      'a reset and a fresh resolve both clear the re-confirmation',
      () async {
        await resolve();
        await confirm();
        await resolve(state: domain.PreDiveItemState.pending);
        expect((await read()).reconfirmedAt, isNull);

        await resolve(valueNumber: 11);
        await confirm();
        await resolve(valueNumber: 12);
        expect((await read()).reconfirmedAt, isNull);
      },
    );

    test('recordRecheckFailed records the time and resets the item', () async {
      await resolve(
        valueNumber: 11.2,
        overdueServices: const [OverdueServiceEntry(kindName: 'VIP')],
        sourceValueNumber: 10.1,
      );
      await confirm();
      await sayNo();
      final after = await read();
      expect(after.state, domain.PreDiveItemState.pending);
      expect(after.completedAt, isNull);
      expect(after.reconfirmedAt, isNull);
      expect(after.overdueServices, isNull);
      expect(after.sourceValueNumber, isNull);
      expect(after.recheckFailedAt, isNotNull);
      expect(after.valueNumber, 11.2, reason: 'a reset keeps the number');
    });

    test(
      'later ticks, resets and answers keep the found-not-done time',
      () async {
        await resolve();
        await sayNo();
        final failedAt = (await read()).recheckFailedAt;
        await tick();
        await resolve();
        await confirm();
        await resolve(note: 'redone');
        expect((await read()).recheckFailedAt, failedAt);
        expect((await read()).validReconfirmedAt, isNotNull);
        await resolve(state: domain.PreDiveItemState.pending);
        expect((await read()).recheckFailedAt, failedAt);
      },
    );

    test(
      'recordRecheckFailed does nothing to an item that is not done',
      () async {
        await sayNo();
        expect((await read()).recheckFailedAt, isNull);
        await resolve(state: domain.PreDiveItemState.flagged);
        await sayNo();
        expect((await read()).state, domain.PreDiveItemState.flagged);
        expect((await read()).recheckFailedAt, isNull);
      },
    );

    test('a locked session rejects both answers', () async {
      await resolve();
      await repository.completeSession(session.id);
      await expectLater(confirm(), throwsStateError);
      await expectLater(sayNo(), throwsStateError);
      expect((await read()).state, domain.PreDiveItemState.done);
    });

    test('both answers advance the row clock, so they sync', () async {
      Future<String?> hlc() async {
        final row = await DatabaseService.instance.database
            .customSelect(
              'SELECT hlc FROM pre_dive_session_items WHERE id = ?',
              variables: [Variable(itemId)],
            )
            .getSingle();
        return row.read<String?>('hlc');
      }

      await resolve();
      final ticked = await hlc();
      await confirm();
      final confirmed = await hlc();
      expect(confirmed, isNot(ticked));
      await sayNo();
      expect(await hlc(), isNot(confirmed));
    });
  });
}
