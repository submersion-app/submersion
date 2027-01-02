import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_session_repository.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_template_repository.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';

import '../../../helpers/test_database.dart';

void main() {
  group('Pre-dive checklist sync', () {
    setUp(() async {
      await setUpTestDatabase();
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
    });

    test('user template + session survive export and JSON round-trip; '
        'built-ins are skipped', () async {
      final templateRepository = PreDiveTemplateRepository();
      final sessionRepository = PreDiveSessionRepository();

      final template = await templateRepository.createTemplate(
        PreDiveChecklistTemplate(
          id: '',
          name: 'My Buddy Check',
          strictOrder: true,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      await templateRepository.saveItems(template.id, [
        PreDiveChecklistTemplateItem(
          id: '',
          templateId: template.id,
          title: 'Gas on',
          isRequired: true,
          valueOptional: true,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        PreDiveChecklistTemplateItem(
          id: '',
          templateId: template.id,
          title: 'Cell check',
          itemType: PreDiveItemType.value,
          valueLabel: 'Cell 1',
          valueUnit: 'mV',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ]);

      final session = await sessionRepository.startSession(
        template: template,
        items: [
          PreDiveSessionItem(
            id: '',
            sessionId: '',
            title: 'Gas on',
            isRequired: true,
            valueOptional: true,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        ],
      );
      final sessionItems = await sessionRepository.getItemsForSession(
        session.id,
      );
      await sessionRepository.updateItemState(
        sessionId: session.id,
        itemId: sessionItems.single.id,
        state: PreDiveItemState.done,
      );

      final serializer = SyncDataSerializer();
      final syncRepository = SyncRepository();
      final deviceId = await syncRepository.getDeviceId();
      final deletions = await syncRepository.getAllDeletions();

      final payload = await serializer.exportData(
        deviceId: deviceId,
        lastSyncTimestamp: null,
        deletions: deletions,
      );
      final data = payload.data;

      // User rows exported.
      expect(data.preDiveChecklistTemplates, hasLength(1));
      expect(data.preDiveChecklistTemplates.single['id'], template.id);
      expect(data.preDiveChecklistTemplateItems, hasLength(2));
      expect(data.preDiveSessions, hasLength(1));
      expect(data.preDiveSessionItems, hasLength(1));
      expect(data.preDiveSessionItems.single['state'], 'done');

      // The optional value travels, and a peer from before v830 that omits
      // it neither fails to apply nor resets the choice here (issue #6271).
      final sentItem = data.preDiveChecklistTemplateItems.singleWhere(
        (r) => r['title'] == 'Gas on',
      );
      for (final (type, row) in [
        ('preDiveChecklistTemplateItems', sentItem),
        ('preDiveSessionItems', data.preDiveSessionItems.single),
      ]) {
        expect(row['valueOptional'], isTrue);
        final legacy = {...row}..remove('valueOptional');
        await serializer.upsertRecords(type, [legacy]);
        final kept = await serializer.fetchRecord(type, row['id'] as String);
        expect(kept!['valueOptional'], isTrue);
      }

      // Built-in templates (seeded in beforeOpen) and their items are
      // re-seeded identically on every device and must not export.
      final exportedTemplateIds = data.preDiveChecklistTemplates
          .map((r) => r['id'])
          .toSet();
      expect(
        exportedTemplateIds.any((id) => (id as String).startsWith('builtin-')),
        isFalse,
        reason: 'built-in templates must not export',
      );
      final exportedItemIds = data.preDiveChecklistTemplateItems
          .map((r) => r['id'])
          .toSet();
      expect(
        exportedItemIds.any((id) => (id as String).startsWith('builtin-')),
        isFalse,
        reason: 'built-in template items must not export',
      );

      // JSON round-trip preserves all four lists.
      final roundTripped = SyncData.fromJson(
        jsonDecode(jsonEncode(data.toJson())) as Map<String, dynamic>,
      );
      expect(roundTripped.preDiveChecklistTemplates, hasLength(1));
      expect(roundTripped.preDiveChecklistTemplateItems, hasLength(2));
      expect(roundTripped.preDiveSessions, hasLength(1));
      expect(roundTripped.preDiveSessionItems, hasLength(1));
      expect(roundTripped.preDiveSessions.single['id'], session.id);
    });

    test('the cell linearity link and frozen reading survive the '
        'export and JSON round-trip', () async {
      // The columns ride along on Drift's generated fromJson/toJson, so this
      // pins the generated mapping rather than hand-written serializer code:
      // a future hand-rolled branch cannot drop the fields unnoticed.
      final templateRepository = PreDiveTemplateRepository();
      final sessionRepository = PreDiveSessionRepository();

      final template = await templateRepository.createTemplate(
        PreDiveChecklistTemplate(
          id: '',
          name: 'CCR Build',
          strictOrder: true,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      await templateRepository.saveItems(template.id, [
        PreDiveChecklistTemplateItem(
          id: 'air1',
          templateId: template.id,
          title: 'Cell 1 mV in air',
          itemType: PreDiveItemType.value,
          valueLabel: 'Cell 1',
          valueUnit: 'mV',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        PreDiveChecklistTemplateItem(
          id: 'o2-1',
          templateId: template.id,
          title: 'Cell 1 mV in O2',
          sortOrder: 1,
          itemType: PreDiveItemType.cellLinearity,
          valueLabel: 'Cell 1',
          valueUnit: 'mV',
          valueMin: 95,
          sourceItemId: 'air1',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ]);

      final session = await sessionRepository.startSession(
        template: template,
        items: [
          PreDiveSessionItem(
            id: 'sess-o2-1',
            sessionId: '',
            title: 'Cell 1 mV in O2',
            itemType: PreDiveItemType.cellLinearity,
            valueUnit: 'mV',
            sourceItemId: 'sess-air1',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        ],
      );
      await sessionRepository.updateItemState(
        sessionId: session.id,
        itemId: 'sess-o2-1',
        state: PreDiveItemState.done,
        valueNumber: 48.0,
        sourceValueNumber: 10.1,
      );

      final serializer = SyncDataSerializer();
      final syncRepository = SyncRepository();
      final payload = await serializer.exportData(
        deviceId: await syncRepository.getDeviceId(),
        lastSyncTimestamp: null,
        deletions: await syncRepository.getAllDeletions(),
      );

      final roundTripped = SyncData.fromJson(
        jsonDecode(jsonEncode(payload.data.toJson())) as Map<String, dynamic>,
      );

      final linearityTemplateItem = roundTripped.preDiveChecklistTemplateItems
          .firstWhere((r) => r['id'] == 'o2-1');
      expect(linearityTemplateItem['itemType'], 'cellLinearity');
      expect(linearityTemplateItem['sourceItemId'], 'air1');

      final linearitySessionItem = roundTripped.preDiveSessionItems.firstWhere(
        (r) => r['id'] == 'sess-o2-1',
      );
      expect(linearitySessionItem['sourceItemId'], 'sess-air1');
      expect(linearitySessionItem['sourceValueNumber'], 10.1);
      expect(linearitySessionItem['valueNumber'], 48.0);
    });
  });
}
