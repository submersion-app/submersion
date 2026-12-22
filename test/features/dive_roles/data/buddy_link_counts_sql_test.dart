import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_roles/data/buddy_link_counts_sql.dart';

void main() {
  test('a link counts as a buddy unless its primary role is Other Diver', () {
    expect(
      buddyLinkCountsSql('db'),
      "(db.role IS NULL OR db.role <> 'otherDiver')",
    );
  });
}
