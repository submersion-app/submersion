import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_profile_section.dart';

import '../../../../helpers/test_database.dart';
import 'dive_detail_page_unlock_harness.dart';

/// The dive detail profile chart shows fl_chart's own bubble, which rises
/// above the chart box and past the top of the card around it. A card paints
/// its outline over its child by default, so in a theme whose cards carry
/// one (Console, Deep, Minimalist) the card's top edge ran straight through
/// the bubble (issue #5263). The profile card paints its outline beneath its
/// content instead.
void main() {
  late Dive profiled;

  setUp(() async {
    await setUpTestDatabase();
    profiled = dive.copyWith(
      profile: List.generate(
        20,
        (i) => DiveProfilePoint(timestamp: i * 4, depth: 10.0),
      ),
      runtime: const Duration(seconds: 80),
      maxDepth: 10,
    );
    await DiveRepository().createDive(profiled);
  });
  tearDown(tearDownTestDatabase);

  Future<void> settleLong(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  testWidgets('the profile card draws its outline beneath the chart bubble', (
    tester,
  ) async {
    await pumpPage(
      tester,
      stored: profiled,
      visible: const {DiveDetailSectionId.profile},
      size: const Size(700, 1400),
    );
    await settleLong(tester);
    tester.takeException();

    final card = find
        .descendant(
          of: find.byType(DiveDetailProfileSection),
          matching: find.byType(Card),
        )
        .first;
    expect(card, findsOneWidget);
    expect(tester.widget<Card>(card).borderOnForeground, isFalse);
  });
}
