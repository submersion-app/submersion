import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/species_id/data/repositories/diver_mark_repository.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';

DetectedBox _box(double x, double score) => DetectedBox(
  box: IdentificationBox(x: x, y: 0.1, width: 0.2, height: 0.5),
  score: score,
);

void main() {
  late LocalCacheDatabase db;
  late DiverMarkRepository repository;

  setUp(() {
    db = LocalCacheDatabase(NativeDatabase.memory());
    repository = DiverMarkRepository(database: db);
  });
  tearDown(() => db.close());

  group('DiverMarkRepository (issue #5887)', () {
    test('a stored check reads back with its marks best first', () async {
      await repository.store('m1', 'p1', [_box(0.1, 0.4), _box(0.5, 0.9)]);

      final check = (await repository.checkFor('m1'))!;
      expect(check.peopleDetectorId, 'p1');
      expect(check.marks.map((m) => m.score), [0.9, 0.4]);
      expect(check.marks.first.box.x, closeTo(0.5, 1e-9));
    });

    test('an empty list stores a check with no marks', () async {
      await repository.store('m1', 'p1', const []);

      final check = await repository.checkFor('m1');
      expect(check, isNotNull);
      expect(check!.marks, isEmpty);
    });

    test('a photo never checked has no check', () async {
      expect(await repository.checkFor('m1'), isNull);
    });

    test('storing again replaces the check and its marks', () async {
      await repository.store('m1', 'p1', [_box(0.1, 0.4), _box(0.5, 0.9)]);
      await repository.store('m1', 'p2', [_box(0.3, 0.7)]);

      final check = (await repository.checkFor('m1'))!;
      expect(check.peopleDetectorId, 'p2');
      expect(check.marks.single.score, 0.7);
    });

    test('at most 12 marks are kept, the best ones', () async {
      await repository.store('m1', 'p1', [
        for (var i = 0; i < 13; i++) _box(i / 20, (i + 1) / 20),
      ]);

      final marks = (await repository.checkFor('m1'))!.marks;
      expect(marks, hasLength(12));
      expect(marks.last.score, closeTo(2 / 20, 1e-9));
    });

    test('deleteForMedia removes the check and its marks', () async {
      await repository.store('m1', 'p1', [_box(0.1, 0.4)]);
      await repository.store('m2', 'p1', [_box(0.1, 0.4)]);

      await repository.deleteForMedia(['m1']);

      expect(await repository.checkFor('m1'), isNull);
      expect(await repository.checkFor('m2'), isNotNull);
      expect(await db.select(db.diverMarks).get(), hasLength(1));
    });

    test('watchChanges ticks when a check is stored or removed', () async {
      var ticks = 0;
      final sub = repository.watchChanges().listen((_) => ticks++);
      addTearDown(sub.cancel);

      await repository.store('m1', 'p1', [_box(0.1, 0.4)]);
      await Future<void>.delayed(Duration.zero);
      expect(ticks, greaterThan(0));
      final afterStore = ticks;

      await repository.deleteForMedia(['m1']);
      await Future<void>.delayed(Duration.zero);
      expect(ticks, greaterThan(afterStore));
    });
    test('detectorIdsFor reads many photos\' checks at once', () async {
      await repository.store('m1', 'p1', [_box(0.1, 0.4)]);
      await repository.store('m2', 'p2', const []);

      expect(await repository.detectorIdsFor(['m1', 'm2', 'm3']), {
        'm1': 'p1',
        'm2': 'p2',
      });
      // Past SQLite's limit on query variables.
      final many = [for (var i = 0; i < 2100; i++) 'x$i', 'm2'];
      expect(await repository.detectorIdsFor(many), {'m2': 'p2'});
    });
  });
}
