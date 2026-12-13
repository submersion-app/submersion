import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Every entity list draws its rows through EntityListItem (issue #5542), so
/// a card's margins, highlight fill, ink and semantics are written once. A
/// row file that builds its own Card, or its own divider row, has left the
/// shared frame and drifts from the others.
void main() {
  const rowFiles = [
    'buddies/presentation/widgets/buddy_list_tile.dart',
    'buddies/presentation/widgets/compact_buddy_list_tile.dart',
    'buddies/presentation/widgets/dense_buddy_list_tile.dart',
    'certifications/presentation/widgets/certification_list_content.dart',
    'courses/presentation/widgets/course_card.dart',
    'dive_centers/presentation/widgets/dive_center_list_tile.dart',
    'dive_centers/presentation/widgets/compact_dive_center_list_tile.dart',
    'dive_centers/presentation/widgets/dense_dive_center_list_tile.dart',
    'dive_log/presentation/pages/dive_list_page.dart',
    'dive_log/presentation/widgets/compact_dive_list_tile.dart',
    'dive_sites/presentation/widgets/site_list_tile.dart',
    'dive_sites/presentation/widgets/compact_site_list_tile.dart',
    'dive_sites/presentation/widgets/dense_site_list_tile.dart',
    'equipment/presentation/widgets/equipment_list_tile.dart',
    'equipment/presentation/widgets/compact_equipment_list_tile.dart',
    'equipment/presentation/widgets/equipment_set_tile.dart',
    'equipment/presentation/widgets/dense_equipment_list_tile.dart',
    'tracks/presentation/widgets/track_list_card.dart',
    'trips/presentation/widgets/trip_list_content.dart',
    'trips/presentation/widgets/compact_trip_list_tile.dart',
    'trips/presentation/widgets/dense_trip_list_tile.dart',
  ];

  // A Card constructed directly, or the dense row's hand-drawn divider.
  final ownCard = RegExp(r'(?<![A-Za-z_.])Card\(');
  final ownDivider = RegExp(
    r'outlineVariant\.withValues\(alpha: 0\.5\),\s*width: 0\.5',
  );

  for (final relative in rowFiles) {
    test('$relative frames its rows with EntityListItem', () {
      final file = File(p.join('lib', 'features', relative));
      expect(file.existsSync(), isTrue, reason: '$relative moved');
      final source = file.readAsStringSync();
      expect(source, contains('EntityListItem('));
      expect(
        ownCard.hasMatch(source),
        isFalse,
        reason: '$relative builds its own Card',
      );
      expect(
        ownDivider.hasMatch(source),
        isFalse,
        reason: '$relative draws its own dense divider',
      );
    });
  }
}
