import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/certification_agencies/data/repositories/custom_certification_repository.dart';

/// What merging a custom agency would move (issue #1648).
class AgencyMergePreview {
  const AgencyMergePreview({
    required this.certifications,
    required this.courses,
    required this.diverIds,
    this.levels = 0,
  });

  final int certifications;
  final int courses;

  /// The agency's custom certifications, which move under the built-in.
  final int levels;

  /// Every diver whose certifications or courses reference the agency.
  final Set<String> diverIds;

  /// The divers other than [ownerId] whose records would move, sorted.
  List<String> otherDiverIds({required String ownerId}) =>
      (diverIds.where((id) => id != ownerId).toList()..sort());
}

/// Folds a custom agency into the built-in that now carries its name (issue
/// #1648): every certification, additional credential and course that names
/// it moves to the built-in, for every diver, its custom certifications
/// become custom certifications of the built-in, and the custom agency is
/// deleted. One transaction; every write is recorded for sync.
class CustomAgencyMerger {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _sync = SyncRepository();
  final _log = LoggerService.forClass(CustomAgencyMerger);

  static const _certificationsType = 'certifications';
  static const _coursesType = 'courses';

  /// Rows that name [customId] as their agency or in their additional
  /// credentials. The LIKE narrows the scan; the JSON is checked exactly.
  /// `diver_id` is the owning diver: a buddy's card has none of its own, so
  /// it is the diver whose contact list holds the buddy.
  Future<List<QueryRow>> _certificationRows(String customId) => _db
      .customSelect(
        'SELECT c.id AS id, COALESCE(c.diver_id, b.diver_id) AS diver_id, '
        'c.agency AS agency, '
        'c.additional_credentials AS additional_credentials, '
        'c.credential_card_numbers AS credential_card_numbers, '
        'c.card_number AS card_number '
        'FROM certifications c LEFT JOIN buddies b ON b.id = c.buddy_id '
        'WHERE c.agency = ?1 OR c.additional_credentials LIKE ?2',
        variables: [
          Variable.withString(customId),
          Variable.withString('%"$customId"%'),
        ],
      )
      .get();

  Future<List<QueryRow>> _courseRows(String customId) => _db
      .customSelect(
        'SELECT id, diver_id FROM courses WHERE agency = ?1',
        variables: [Variable.withString(customId)],
      )
      .get();

  /// Whether the merge changes row [r]: its own agency is [customId], or
  /// its credentials name it. The same exact check [merge] applies after
  /// the LIKE, so the preview never counts a row the merge leaves alone.
  static bool _moves(QueryRow r, String customId) =>
      r.read<String>('agency') == customId ||
      _rewriteCredentials(
            r.readNullable<String>('additional_credentials'),
            customId,
            customId,
          ) !=
          null;

  Future<AgencyMergePreview> preview(String customId) async {
    final certs = [
      for (final r in await _certificationRows(customId))
        if (_moves(r, customId)) r,
    ];
    final courses = await _courseRows(customId);
    final levels = await (_db.select(
      _db.customCertificationLevels,
    )..where((t) => t.agencyId.equals(customId))).get();
    return AgencyMergePreview(
      certifications: certs.length,
      courses: courses.length,
      levels: levels.length,
      diverIds: {
        for (final r in [...certs, ...courses])
          ?r.readNullable<String>('diver_id'),
      },
    );
  }

  /// The credentials JSON with every [from] agency replaced by [to], or null
  /// when nothing in it changes. Undecodable text is left as it is: one bad
  /// row must not stop every merge.
  static String? _rewriteCredentials(String? raw, String from, String to) {
    if (raw == null || raw.isEmpty) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    bool names(Object? item) => item is Map && item['agency'] == from;
    if (decoded is! List || !decoded.any(names)) return null;
    return jsonEncode([
      for (final item in decoded)
        names(item) ? {...item as Map, 'agency': to} : item,
    ]);
  }

  /// The agencies the credentials JSON [raw] lists, or none when it is
  /// absent or unreadable.
  static Set<String> _listedAgencies(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      return {
        if (decoded is List)
          for (final item in decoded)
            if (item is Map && item['agency'] is String)
              item['agency'] as String,
      };
    } on FormatException {
      return const {};
    }
  }

  /// The extra credentials' card numbers [raw] (issue #5734) after [from]
  /// becomes [to], on a card whose primary agency is [primary] after the
  /// merge and whose own number is [cardNumber]; null when nothing changes.
  ///
  /// The number under [from] moves to [to], unless a credential the card
  /// already listed under [to] has a number of its own (a key for an agency
  /// the card did not list does not count). A number that ends up under the
  /// primary agency, which keeps no extra number, becomes the card's own
  /// number when that is empty, and otherwise stays where it was.
  static ({String? numbers, String? cardNumber})? _rewriteCardNumbers(
    String? raw,
    String from,
    String to, {
    required String primary,
    required Set<String> listedBefore,
    required String? cardNumber,
  }) {
    if (raw == null || raw.isEmpty) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    final numbers = {
      for (final MapEntry(:key, :value) in decoded.entries) '$key': value,
    };
    final cardIsEmpty = cardNumber == null || cardNumber.trim().isEmpty;
    String? folded;
    var changed = false;
    if (numbers.containsKey(from)) {
      if (to == primary) {
        if (cardIsEmpty && numbers[from] is String) {
          folded = numbers.remove(from) as String;
          changed = true;
        }
      } else if (!(listedBefore.contains(to) && numbers.containsKey(to))) {
        numbers[to] = numbers.remove(from);
        changed = true;
      } else {
        numbers.remove(from);
        changed = true;
      }
    }
    // A custom primary agency merged into an agency the card also lists as
    // an extra credential: that credential's number now sits under the
    // primary agency.
    if (folded == null &&
        to == primary &&
        listedBefore.contains(to) &&
        cardIsEmpty &&
        numbers[to] is String) {
      folded = numbers.remove(to) as String;
      changed = true;
    }
    if (!changed) return null;
    return (
      numbers: numbers.isEmpty ? null : jsonEncode(numbers),
      cardNumber: folded,
    );
  }

  Future<void> merge(
    String customId,
    CertificationAgency target, {
    required String actingDiverId,
  }) async {
    try {
      final repo = CustomCertificationRepository();
      final existing = await repo.getAgencyById(customId);
      if (existing == null) return;
      if (existing.diverId != actingDiverId) {
        throw CertificationNotOwnerException(customId);
      }
      final to = target.name;
      await _db.transaction(() async {
        final now = DateTime.now().millisecondsSinceEpoch;
        for (final r in await _certificationRows(customId)) {
          final id = r.read<String>('id');
          final agency = r.read<String>('agency');
          final credentials = _rewriteCredentials(
            r.readNullable<String>('additional_credentials'),
            customId,
            to,
          );
          if (agency != customId && credentials == null) continue;
          final numbers = _rewriteCardNumbers(
            r.readNullable<String>('credential_card_numbers'),
            customId,
            to,
            primary: agency == customId ? to : agency,
            listedBefore: _listedAgencies(
              r.readNullable<String>('additional_credentials'),
            ),
            cardNumber: r.readNullable<String>('card_number'),
          );
          await (_db.update(
            _db.certifications,
          )..where((t) => t.id.equals(id))).write(
            CertificationsCompanion(
              agency: agency == customId ? Value(to) : const Value.absent(),
              additionalCredentials: credentials == null
                  ? const Value.absent()
                  : Value(credentials),
              credentialCardNumbers: numbers == null
                  ? const Value.absent()
                  : Value(numbers.numbers),
              cardNumber: numbers?.cardNumber == null
                  ? const Value.absent()
                  : Value(numbers!.cardNumber),
              updatedAt: Value(now),
            ),
          );
          await _sync.markRecordPending(
            entityType: _certificationsType,
            recordId: id,
            localUpdatedAt: now,
          );
        }
        for (final r in await _courseRows(customId)) {
          final id = r.read<String>('id');
          await (_db.update(_db.courses)..where((t) => t.id.equals(id))).write(
            CoursesCompanion(agency: Value(to), updatedAt: Value(now)),
          );
          await _sync.markRecordPending(
            entityType: _coursesType,
            recordId: id,
            localUpdatedAt: now,
          );
        }
        final levels = await (_db.select(
          _db.customCertificationLevels,
        )..where((t) => t.agencyId.equals(customId))).get();
        for (final l in levels) {
          await (_db.update(
            _db.customCertificationLevels,
          )..where((t) => t.id.equals(l.id))).write(
            CustomCertificationLevelsCompanion(
              agencyId: Value(to),
              // Under a custom agency a level follows the agency's sharing;
              // under a built-in it follows its own flag, so a shared
              // agency's levels stay shared.
              isShared: Value(l.isShared || existing.isShared),
              updatedAt: Value(now),
            ),
          );
          await _sync.markRecordPending(
            entityType: CustomCertificationRepository.levelEntityType,
            recordId: l.id,
            localUpdatedAt: now,
          );
        }
        await (_db.delete(
          _db.customCertificationAgencies,
        )..where((t) => t.id.equals(customId))).go();
        await _sync.logDeletion(
          entityType: CustomCertificationRepository.agencyEntityType,
          recordId: customId,
        );
      });
      SyncEventBus.notifyLocalChange();
      _log.info('Merged custom agency $customId into ${target.name}');
    } catch (e, st) {
      _log.error(
        'Failed to merge agency $customId into ${target.name}',
        error: e,
        stackTrace: st,
      );
      rethrow;
    }
  }
}
