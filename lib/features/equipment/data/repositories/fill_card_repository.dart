import 'package:drift/drift.dart';
import 'package:equatable/equatable.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';

/// A dive with cylinders filled from a card, and how many fills they took.
class FillCardDive extends Equatable {
  const FillCardDive({
    required this.diveId,
    required this.diveNumber,
    required this.date,
    required this.siteName,
    required this.fills,
  });

  final String diveId;
  final int? diveNumber;

  /// The dive's wall-clock start, held as UTC like every dive time.
  final DateTime date;
  final String? siteName;
  final int fills;

  @override
  List<Object?> get props => [diveId, diveNumber, date, siteName, fills];
}

/// The dives on one card: those the viewer can open, and the fills taken on
/// other profiles' dives, which they cannot.
typedef FillCardDives = ({List<FillCardDive> dives, int otherProfileFills});

/// Reads what the dives' tanks say about fill cards (issue #6093). A card's
/// fills are counted here every time and never stored. Planned dives and
/// open drafts take none, as they take none of a trip package.
class FillCardRepository {
  AppDatabase get _db => DatabaseService.instance.database;

  static const _logged = 'd.is_planned = 0 AND d.is_draft = 0';

  /// Ticks when a dive's fills may have changed. A dive deleted takes its
  /// tanks by cascade, so the dives are watched too, and their sites for
  /// the names [divesOnCard] gives.
  Stream<void> watchFillChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([_db.diveTanks, _db.dives, _db.diveSites]),
  );

  /// The fills taken from each card on logged dives, every profile's. A card
  /// no dive names is absent.
  Future<Map<String, int>> fillsUsedByCard() async {
    final rows = await _db
        .customSelect(
          'SELECT t.fill_card_id AS card, '
          'SUM(COALESCE(t.fill_card_fills, 1)) AS fills '
          'FROM dive_tanks t JOIN dives d ON d.id = t.dive_id '
          'WHERE t.fill_card_id IS NOT NULL AND $_logged '
          'GROUP BY t.fill_card_id',
          readsFrom: {_db.diveTanks, _db.dives},
        )
        .get();
    return {
      for (final row in rows) row.read<String>('card'): row.read<int>('fills'),
    };
  }

  /// The logged dives filled from [cardId], newest first. With no
  /// [viewerDiverId] every dive is the viewer's.
  Future<FillCardDives> divesOnCard(
    String cardId, {
    required String? viewerDiverId,
  }) async {
    final rows = await _db
        .customSelect(
          'SELECT d.id, d.dive_number, d.diver_id, s.name AS site_name, '
          'COALESCE(d.entry_time, d.dive_date_time) AS started, '
          'SUM(COALESCE(t.fill_card_fills, 1)) AS fills '
          'FROM dive_tanks t JOIN dives d ON d.id = t.dive_id '
          'LEFT JOIN dive_sites s ON s.id = d.site_id '
          'WHERE t.fill_card_id = ?1 AND $_logged '
          'GROUP BY d.id ORDER BY started DESC, d.id',
          variables: [Variable.withString(cardId)],
          readsFrom: {_db.diveTanks, _db.dives, _db.diveSites},
        )
        .get();
    final dives = <FillCardDive>[];
    var otherProfileFills = 0;
    for (final row in rows) {
      final fills = row.read<int>('fills');
      if (viewerDiverId != null &&
          row.readNullable<String>('diver_id') != viewerDiverId) {
        otherProfileFills += fills;
        continue;
      }
      dives.add(
        FillCardDive(
          diveId: row.read<String>('id'),
          diveNumber: row.readNullable<int>('dive_number'),
          date: DateTime.fromMillisecondsSinceEpoch(
            row.read<int>('started'),
            isUtc: true,
          ),
          siteName: row.readNullable<String>('site_name'),
          fills: fills,
        ),
      );
    }
    return (dives: dives, otherProfileFills: otherProfileFills);
  }
}
