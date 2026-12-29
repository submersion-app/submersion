import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/recheck_failed_merge.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_session_repository.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_template_repository.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';

import '../../../helpers/test_database.dart';

const _entity = 'preDiveSessionItems';

/// "Found not done" is history (issue #6075): a "No" on one device survives
/// an edit of the same step on another, whichever copy wins the row.
void main() {
  group('withLatestRecheckFailure', () {
    Map<String, dynamic> row(int? failedAt) => {
      'id': 'i1',
      'recheckFailedAt': failedAt,
    };

    test('the winning row gains the losing copy\'s time', () {
      final merged = withLatestRecheckFailure(
        _entity,
        {...row(null), 'note': 'new'},
        {...row(5), 'note': 'old'},
      );
      expect(merged['recheckFailedAt'], 5);
      expect(merged['note'], 'new');
    });

    test('the later of two times stands', () {
      expect(
        withLatestRecheckFailure(_entity, row(5), row(9))['recheckFailedAt'],
        9,
      );
    });

    test('a row that already holds the latest is returned as it is', () {
      for (final other in [row(null), row(5), row(9), null]) {
        final mine = row(9);
        expect(
          identical(withLatestRecheckFailure(_entity, mine, other), mine),
          isTrue,
        );
      }
    });

    test('other entities are left alone', () {
      final mine = row(null);
      expect(
        identical(withLatestRecheckFailure('dives', mine, row(5)), mine),
        isTrue,
      );
    });
  });

  group('between devices', () {
    late PreDiveSessionRepository repository;
    late String sessionId;
    late String itemId;
    late Map<String, dynamic> session;

    /// The step ticked and never found undone: the copy the other device
    /// edits.
    late Map<String, dynamic> ticked;

    Future<Map<String, dynamic>> fetch() async =>
        (await SyncDataSerializer().fetchRecord(_entity, itemId))!;

    Future<PreDiveSessionItem> read() async =>
        (await repository.getItemsForSession(sessionId)).single;

    Future<String> laterClock() async {
      await SyncRepository().ensureSyncClockConfigured();
      return SyncClock.instance.issue()!;
    }

    Future<void> answerNo() => repository.recordRecheckFailed(
      sessionId: sessionId,
      itemId: itemId,
      tickedAt: DateTime.fromMillisecondsSinceEpoch(
        ticked['completedAt'] as int,
      ),
    );

    SyncService service() => SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
    );

    SyncPayload payload(int exportedAt, Map<String, dynamic> item) =>
        SyncPayload(
          version: 1,
          exportedAt: exportedAt,
          deviceId: 'peer',
          checksum: '',
          data: SyncData(
            preDiveSessions: [session],
            preDiveSessionItems: [item],
          ),
          deletions: const {},
        );

    setUp(() async {
      await setUpTestDatabase();
      repository = PreDiveSessionRepository();
      final now = DateTime.now();
      final template = await PreDiveTemplateRepository().createTemplate(
        PreDiveChecklistTemplate(
          id: '',
          name: 'CCR Build',
          createdAt: now,
          updatedAt: now,
        ),
      );
      sessionId = (await repository.startSession(
        template: template,
        items: [
          PreDiveSessionItem(
            id: '',
            sessionId: '',
            title: 'Loop assembled',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      )).id;
      itemId = (await repository.getItemsForSession(sessionId)).single.id;
      await repository.updateItemState(
        sessionId: sessionId,
        itemId: itemId,
        state: PreDiveItemState.done,
      );
      ticked = await fetch();
      session = {
        ...(await SyncDataSerializer().fetchRecord(
          'preDiveSessions',
          sessionId,
        ))!,
        // Adopting drops the template it was built from.
        'templateId': null,
      };
    });

    tearDown(() async {
      await tearDownTestDatabase();
      SyncClock.instance.reset();
      DatabaseService.instance.resetForTesting();
    });

    test('a newer note from a peer keeps the "No" answered here', () async {
      await answerNo();
      final failedAt = (await read()).recheckFailedAt;
      expect(failedAt, isNotNull);

      await service().debugApplyPayload(
        payload(0, {...ticked, 'note': 'peer', 'hlc': await laterClock()}),
      );

      expect((await read()).note, 'peer', reason: 'the newer row wins');
      expect((await read()).recheckFailedAt, failedAt);
    });

    test('a newer note here takes the "No" a peer answered', () async {
      final peerClock = await laterClock();
      final failedAt = (ticked['completedAt'] as int) + 1000;
      await repository.updateItemState(
        sessionId: sessionId,
        itemId: itemId,
        state: PreDiveItemState.done,
        note: 'mine',
      );

      await service().debugApplyPayload(
        payload(0, {
          ...ticked,
          'state': 'pending',
          'completedAt': null,
          'recheckFailedAt': failedAt,
          'hlc': peerClock,
        }),
      );

      final item = await read();
      expect(item.note, 'mine', reason: 'the newer row wins');
      expect(item.recheckFailedAt?.millisecondsSinceEpoch, failedAt);
    });

    for (final keep in [
      ConflictResolution.keepLocal,
      ConflictResolution.keepRemote,
    ]) {
      test('a conflict settled by ${keep.name} keeps the "No"', () async {
        final failedHere = keep == ConflictResolution.keepRemote;
        if (failedHere) await answerNo();
        await SyncRepository().markRecordConflict(
          entityType: _entity,
          recordId: itemId,
          conflictDataJson: jsonEncode({
            ...ticked,
            'recheckFailedAt': failedHere
                ? null
                : (ticked['completedAt'] as int) + 1000,
          }),
          localUpdatedAt: 1000,
        );

        await service().resolveConflict(_entity, itemId, keep);

        expect((await read()).recheckFailedAt, isNotNull);
      });
    }

    for (final streaming in [false, true]) {
      test('adopting a library ${streaming ? 'as a stream' : 'in memory'} '
          'keeps the "No" an earlier copy carries', () async {
        final failedAt = (ticked['completedAt'] as int) + 1000;
        final copies = [
          payload(1, {...ticked, 'recheckFailedAt': failedAt}),
          payload(2, {...ticked, 'note': 'later', 'hlc': await laterClock()}),
        ];
        if (streaming) {
          final dir = await Directory.systemTemp.createTemp('recheck_adopt');
          addTearDown(() => dir.delete(recursive: true));
          final base = File(p.join(dir.path, 'base.json'));
          await base.writeAsString(
            jsonEncode(
              const SyncPayload(
                version: 1,
                exportedAt: 0,
                deviceId: 'peer',
                checksum: '',
                data: SyncData(),
                deletions: {},
              ).toJson(),
            ),
          );
          await service().debugAdoptStreaming([base.path], [0], copies);
        } else {
          await service().debugAdoptInMemory(copies);
        }

        final item = await read();
        expect(item.note, 'later');
        expect(item.recheckFailedAt?.millisecondsSinceEpoch, failedAt);
      });
    }
  });
}
