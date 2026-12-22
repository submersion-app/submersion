import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_tags_section.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_link_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../pages/dive_center_detail_page_unlock_harness.dart';

void main() {
  final l = AppLocalizationsEn();
  final avoid = Tag(
    id: 't-avoid',
    name: 'Avoid',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  List<Object> tagsOverride(List<Tag> tags) => [
    tagsForItemProvider((
      scope: TagScope.centers,
      itemId: 'dc1',
    )).overrideWith((ref) async => tags),
  ];

  testWidgets('locked with no tags, the card is left out', (tester) async {
    await pumpDiveCenterPage(tester, extraOverrides: tagsOverride(const []));
    expect(find.byType(DiveCenterTagsSection), findsNothing);
  });

  testWidgets('a centre shows its tags as chips', (tester) async {
    await pumpDiveCenterPage(tester, extraOverrides: tagsOverride([avoid]));
    expect(find.byType(DiveCenterTagsSection), findsOneWidget);
    expect(find.text('Avoid'), findsOneWidget);
    expect(
      find.byTooltip(l.diveCenters_detail_showCentersWith('Avoid')),
      findsOneWidget,
    );
  });
}
