import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/core/services/database_service.dart';

/// Finds a document the diver already has with the same pages, so one made
/// again from another record is filed under it too instead of being saved
/// twice (issue #5272).
///
/// Pages match byte for byte and in order, compared by SHA-256 as they are
/// read; nothing is stored. Only the diver's own documents are candidates,
/// never a shared library's, and of several copies the oldest is the one
/// every device picks.
class ExistingDocumentMatcher {
  /// Reads [db] when given, else the database open at each call: a
  /// restore, a storage move or demo mode swaps it while the app runs.
  ExistingDocumentMatcher([AppDatabase? db]) : _dbOverride = db;

  final AppDatabase? _dbOverride;

  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  /// The id of the oldest of [diverId]'s documents whose pages are [pages],
  /// or null. No pages, no match.
  Future<String?> matchPages(
    List<Uint8List> pages, {
    required String diverId,
  }) async {
    if (pages.isEmpty) return null;
    final sizes = [for (final p in pages) p.length];
    // Sizes first, so only a document that could match has its bytes read.
    final rows = await _db
        .customSelect(
          'SELECT p.document_id AS id, p.size_bytes AS size '
          'FROM document_pages p JOIN documents d ON d.id = p.document_id '
          // A certification card stays with its certification: never
          // filed under another record this way.
          'WHERE d.diver_id = ? AND d.shared_library_id IS NULL '
          'AND d.type != ? '
          'ORDER BY d.created_at, d.id, p.page_index',
          variables: [
            Variable.withString(diverId),
            Variable.withString(DocumentType.certificationCard.storage),
          ],
        )
        .get();
    final candidates = <String, List<int>>{};
    for (final row in rows) {
      candidates
          .putIfAbsent(row.read<String>('id'), () => [])
          .add(row.read<int>('size'));
    }
    final wanted = [for (final p in pages) sha256.convert(p)];
    for (final MapEntry(key: id, value: stored) in candidates.entries) {
      if (!_sameList(stored, sizes)) continue;
      if (await _samePages(id, wanted)) return id;
    }
    return null;
  }

  Future<bool> _samePages(String documentId, List<Digest> wanted) async {
    final rows = await _db
        .customSelect(
          'SELECT bytes FROM document_pages WHERE document_id = ? '
          'ORDER BY page_index',
          variables: [Variable.withString(documentId)],
        )
        .get();
    if (rows.length != wanted.length) return false;
    for (var i = 0; i < rows.length; i++) {
      if (sha256.convert(rows[i].read<Uint8List>('bytes')) != wanted[i]) {
        return false;
      }
    }
    return true;
  }

  static bool _sameList(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
