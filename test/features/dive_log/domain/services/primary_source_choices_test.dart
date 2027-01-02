import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/services/primary_source_choices.dart';

DiveDataSource _source(
  String id,
  String diveId, {
  String? computerId,
  bool isPrimary = false,
}) => DiveDataSource(
  id: id,
  diveId: diveId,
  computerId: computerId,
  isPrimary: isPrimary,
  importedAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
);

void main() {
  test('counts the dives each computer switches and skips', () {
    final choices = primarySourceChoices(
      {'d1', 'd2', 'd3', 'd4'},
      {
        'd1': [
          _source('f1', 'd1', computerId: 'file', isPrimary: true),
          _source('c1', 'd1', computerId: 'dc'),
        ],
        'd2': [
          _source('f2', 'd2', computerId: 'file', isPrimary: true),
          _source('c2', 'd2', computerId: 'dc'),
        ],
        'd3': [
          _source('c3', 'd3', computerId: 'dc', isPrimary: true),
          _source('f3', 'd3', computerId: 'file'),
        ],
      },
    );

    expect([for (final c in choices) c.computerId], ['dc', 'file']);
    final dc = choices.first;
    expect(dc.switches, [
      (diveId: 'd1', sourceId: 'c1'),
      (diveId: 'd2', sourceId: 'c2'),
    ]);
    expect(dc.alreadyPrimary, 1);
    expect(dc.withoutData, 1, reason: 'd4 has no source at all');
    expect(choices.last.switches, [(diveId: 'd3', sourceId: 'f3')]);
    expect(choices.last.alreadyPrimary, 2);
  });

  test('a computer that is primary wherever it has data is not offered', () {
    expect(
      primarySourceChoices(
        {'d1'},
        {
          'd1': [_source('c1', 'd1', computerId: 'dc', isPrimary: true)],
        },
      ),
      isEmpty,
    );
  });

  test('a source without a computer is not offered', () {
    expect(
      primarySourceChoices(
        {'d1'},
        {
          'd1': [
            _source('c1', 'd1', computerId: 'dc', isPrimary: true),
            _source('f1', 'd1'),
          ],
        },
      ),
      isEmpty,
    );
  });

  test('two sources of one computer count the dive once, as primary when '
      'either is', () {
    final sources = [
      _source('a', 'd1', computerId: 'dc', isPrimary: true),
      _source('b', 'd1', computerId: 'dc'),
    ];
    expect(primarySourceChoices({'d1'}, {'d1': sources}), isEmpty);

    final choices = primarySourceChoices(
      {'d1'},
      {
        'd1': [
          _source('p', 'd1', computerId: 'other', isPrimary: true),
          ...[for (final s in sources) _source(s.id, 'd1', computerId: 'dc')],
        ],
      },
    );
    expect(choices.single.switches, [(diveId: 'd1', sourceId: 'a')]);
  });

  test('the computer a dive shows without a primary source counts as its '
      'primary', () {
    final choices = primarySourceChoices(
      {'d1'},
      {
        'd1': [
          _source('f1', 'd1', computerId: 'file'),
          _source('f2', 'd1', computerId: 'file'),
          _source('c1', 'd1', computerId: 'dc'),
        ],
      },
      shownByDive: const {'d1': 'file'},
    );

    expect(choices.single.computerId, 'dc');
  });
}
