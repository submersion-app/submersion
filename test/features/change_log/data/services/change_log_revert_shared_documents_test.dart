import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_revert_plan.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/domain/entities/document_page.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// A document shared through a shared site library (issue #4713) changes
/// only through its library: its role check, its clocks and its upload. A
/// revert writes rows directly and only for personal sync, so every revert
/// item about one is blocked rather than applied.
void main() {
  late AppDatabase db;
  late DocumentRepository documents;
  late ChangeLogRevertService service;
  final repository = ChangeLogRepository();
  final now = DateTime.utc(2026, 11, 28);

  setUp(() async {
    db = await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 5000);
    documents = DocumentRepository(cancelReminders: (_) async {});
    service = ChangeLogRevertService(
      afterDiveWrites: (_) {},
      documents: documents,
    );
    await db.customStatement(
      'INSERT INTO dive_sites (id, name, created_at, updated_at, '
      "shared_library_id) VALUES ('s1', 'Reef', 0, 0, 'L')",
    );
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  Future<void> startFresh() async {
    await repository.settleAll();
    await clearLog(db);
    await db.customStatement('DELETE FROM change_log_operations');
    await SyncRepository().clearPendingRecords();
  }

  Future<String> newestOperation() async {
    await repository.settleAll();
    final row = await db
        .customSelect(
          'SELECT id FROM change_log_operations '
          'WHERE event_count > 0 ORDER BY last_event_id DESC LIMIT 1',
        )
        .getSingle();
    return row.read<String>('id');
  }

  DocumentPage page() => DocumentPage(
    id: '',
    documentId: '',
    pageIndex: 0,
    fileName: 'map.pdf',
    mimeType: 'application/pdf',
    sizeBytes: 3,
    bytes: Uint8List.fromList([1, 2, 3]),
    createdAt: now,
    updatedAt: now,
  );

  Future<Document> sharedDocument({List<DocumentPage> pages = const []}) =>
      documents.save(
        Document(
          id: '',
          diverId: null,
          owner: const DocumentOwner(DocumentOwnerKind.site, 's1'),
          sharedLibraryId: 'L',
          type: DocumentType.map,
          title: 'Access',
          createdAt: now,
          updatedAt: now,
        ),
        pages,
      );

  test('an edit to a shared document is blocked, not reverted', () async {
    final doc = await sharedDocument();
    await startFresh();
    await documents.save(doc.copyWith(title: 'Shore access'), const []);

    final plan = await service.planOperation(await newestOperation());
    final about = [
      for (final item in plan.items)
        if (item.event.table == 'documents') item,
    ];
    expect(about, isNotEmpty);
    expect(
      about.map((i) => i.block),
      everyElement(ChangeLogBlock.sharedLibrary),
    );

    await service.execute(plan);
    expect((await documents.getById(doc.id))!.title, 'Shore access');
  });

  test('a shared document removed here is not brought back', () async {
    final doc = await sharedDocument();
    await startFresh();
    await documents.delete(doc.id);

    final plan = await service.planOperation(await newestOperation());
    expect(plan.items, isNotEmpty);
    expect(
      plan.items.map((i) => i.block),
      everyElement(ChangeLogBlock.sharedLibrary),
    );

    await service.execute(plan);
    expect(await documents.getById(doc.id), isNull);
  });

  test(
    "a removed shared document's pages are not brought back either",
    () async {
      final doc = await sharedDocument(pages: [page()]);
      await startFresh();
      await documents.delete(doc.id);

      final plan = await service.planOperation(await newestOperation());
      expect(plan.items.map((i) => i.event.table), contains('document_pages'));
      expect(
        plan.items.map((i) => i.block),
        everyElement(ChangeLogBlock.sharedLibrary),
      );

      await service.execute(plan);
      expect(await documents.getById(doc.id), isNull);
      expect(await documents.getPages(doc.id), isEmpty);
    },
  );
}
