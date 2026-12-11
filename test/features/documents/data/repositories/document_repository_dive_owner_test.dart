import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';

import '../../../../helpers/test_database.dart';

/// Filing documents under a dive, and back to Personal, for a sitting on
/// the dive that holds the link until Save (issue #4527, plan 6).
void main() {
  late AppDatabase db;
  late DocumentRepository repo;

  Document personal() => Document(
    id: '',
    diverId: 'd1',
    owner: const DocumentOwner.personal(),
    type: DocumentType.other,
    title: 'Insurance',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  setUp(() async {
    db = await setUpTestDatabase();
    repo = DocumentRepository();
    await db.customStatement(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('d1', 'Ana', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO dives (id, diver_id, dive_date_time, created_at, '
      "updated_at) VALUES ('dive-1', 'd1', 0, 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  test('linkOwner files a document under a dive and unlinkOwner makes it '
      'Personal again', () async {
    final doc = await repo.save(personal(), const []);
    const dive = DocumentOwner(DocumentOwnerKind.dive, 'dive-1');
    await repo.linkOwner(dive, [doc.id]);
    expect((await repo.getById(doc.id))!.owners, [dive]);

    await repo.unlinkOwner(dive, [doc.id]);
    expect((await repo.getById(doc.id))!.owner, const DocumentOwner.personal());
  });

  // Issue #5272: a document filed under a second record keeps the first.
  test('attaching from a second record keeps the first link', () async {
    await db.customStatement(
      'INSERT INTO dive_sites (id, name, created_at, updated_at) '
      "VALUES ('site-1', 'Reef', 0, 0)",
    );
    final doc = await repo.save(personal(), const []);
    const dive = DocumentOwner(DocumentOwnerKind.dive, 'dive-1');
    const site = DocumentOwner(DocumentOwnerKind.site, 'site-1');
    await repo.linkOwner(dive, [doc.id]);

    await repo.linkOwner(site, [doc.id]);
    expect((await repo.getById(doc.id))!.owners, [dive, site]);
    expect((await repo.getForOwner(dive)).map((d) => d.id), [doc.id]);
    expect((await repo.getForOwner(site)).map((d) => d.id), [doc.id]);

    await repo.unlinkOwner(site, [doc.id]);
    expect((await repo.getById(doc.id))!.owners, [dive]);
  });

  test('deleting one owner keeps a document that has another link', () async {
    await db.customStatement(
      'INSERT INTO dive_sites (id, name, created_at, updated_at) '
      "VALUES ('site-1', 'Reef', 0, 0)",
    );
    final doc = await repo.save(personal(), const []);
    await repo.linkOwner(
      const DocumentOwner(DocumentOwnerKind.dive, 'dive-1'),
      [doc.id],
    );
    await repo.linkOwner(
      const DocumentOwner(DocumentOwnerKind.site, 'site-1'),
      [doc.id],
    );

    await repo.deleteForOwner(DocumentOwnerKind.dive, 'dive-1');

    expect((await repo.getById(doc.id))!.owners, [
      const DocumentOwner(DocumentOwnerKind.site, 'site-1'),
    ]);
  });

  test('deleting the only owner deletes the document as today', () async {
    final doc = await repo.save(personal(), const []);
    await repo.linkOwner(
      const DocumentOwner(DocumentOwnerKind.dive, 'dive-1'),
      [doc.id],
    );

    await repo.deleteForOwner(DocumentOwnerKind.dive, 'dive-1');

    expect(await repo.getById(doc.id), isNull);
  });

  test('a document with no links is Personal', () async {
    final doc = await repo.save(personal(), const []);

    expect(
      (await repo.getForOwner(const DocumentOwner.personal())).map((d) => d.id),
      [doc.id],
    );
  });

  test('no ids writes nothing', () async {
    await repo.linkOwner(
      const DocumentOwner(DocumentOwnerKind.dive, 'dive-1'),
      const [],
    );
  });
}
