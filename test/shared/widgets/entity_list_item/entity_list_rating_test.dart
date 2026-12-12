import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_rating.dart';

void main() {
  testWidgets('shows a star in the rating colour and the formatted value', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: EntityListRating(rating: 4.5))),
    );
    expect(find.text('4.5'), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.star)).color,
      AppColors.rating,
    );
  });

  testWidgets('a whole rating drops the decimal', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: EntityListRating(rating: 4))),
    );
    expect(find.text('4'), findsOneWidget);
  });
}
