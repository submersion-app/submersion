import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/change_log/data/services/change_log_reverted_reviews.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());

  tearDown(tearDownTestDatabase);

  test('every graded dive column is a column of dives', () {
    final columns = {for (final c in db.dives.$columns) c.name};
    expect(columns, containsAll(changeLogGradedDiveColumns));
  });
}
