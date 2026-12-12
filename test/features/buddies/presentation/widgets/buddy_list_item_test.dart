import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/theme/feature_accent_colors.dart';
import 'package:submersion/features/buddies/domain/constants/buddy_field.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_favorite_button.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_list_item.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/models/entity_card_view_config.dart';
import 'package:submersion/shared/providers/entity_card_config_providers.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../helpers/fake_buddy_list_notifier.dart';

EntityCardConfigNotifier<BuddyField> _config(
  String subtitle,
  BuddyField subtitleField,
  BuddyField stat1,
) => EntityCardConfigNotifier<BuddyField>(
  defaultConfig: EntityCardViewConfig<BuddyField>(
    slots: [
      const EntityCardSlotConfig(slotId: 'title', field: BuddyField.buddyName),
      EntityCardSlotConfig(slotId: subtitle, field: subtitleField),
      EntityCardSlotConfig(slotId: 'stat1', field: stat1),
      const EntityCardSlotConfig(slotId: 'stat2', field: BuddyField.lastDive),
    ],
  ),
  fieldFromName: BuddyFieldAdapter.instance.fieldFromName,
);

final _entry = BuddyWithDiveCount(
  buddy: Buddy(
    id: 'b1',
    name: 'Anna Berg',
    email: 'anna@example.com',
    phone: '+46 70 555 0100',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  ),
  diveCount: 42,
);

Future<FakeBuddyListNotifier> _pump(
  WidgetTester tester,
  Widget child, {
  bool accents = false,
}) async {
  final fake = FakeBuddyListNotifier();
  await tester.pumpWidget(
    testApp(
      overrides: [
        ...await getBaseOverrides(),
        buddyListNotifierProvider.overrideWith((ref) => fake),
        accentListIconsProvider.overrideWithValue(accents),
        buddyDetailedCardConfigProvider.overrideWith(
          (ref) => _config('subtitle', BuddyField.email, BuddyField.diveCount),
        ),
        buddyCompactCardConfigProvider.overrideWith(
          (ref) => _config('subtitle', BuddyField.phone, BuddyField.diveCount),
        ),
      ],
      locale: const Locale('en'),
      child: Theme(
        data: ThemeData(extensions: const [FeatureAccentColors.light]),
        child: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  testWidgets('the favourite button toggles in selection mode while a row '
      'tap checks the row', (tester) async {
    var rowTaps = 0;
    final fake = await _pump(
      tester,
      BuddyListItem(
        entry: _entry,
        isSelectionMode: true,
        onTap: () => rowTaps++,
      ),
    );
    await tester.tap(find.byType(BuddyFavoriteButton));
    await tester.pumpAndSettle();
    expect(fake.favoriteWrites, [('b1', true)]);
    expect(rowTaps, 0);

    await tester.tap(find.text('Anna Berg'));
    await tester.pumpAndSettle();
    expect(rowTaps, 1);
  });

  testWidgets('the detailed config drives subtitle and stats', (tester) async {
    await _pump(tester, BuddyListItem(entry: _entry));
    expect(find.text('anna@example.com'), findsOneWidget);
    expect(find.text('42 dives'), findsOneWidget);
  });

  testWidgets('the compact config drives subtitle and stats', (tester) async {
    await _pump(
      tester,
      BuddyListItem(entry: _entry, mode: ListViewMode.compact),
    );
    expect(find.text('+46 70 555 0100'), findsOneWidget);
    expect(find.text('anna@example.com'), findsNothing);
    expect(find.text('42 dives'), findsOneWidget);
  });

  for (final mode in [ListViewMode.detailed, ListViewMode.compact]) {
    testWidgets('${mode.name} stats use the buddies accent', (tester) async {
      await _pump(
        tester,
        BuddyListItem(entry: _entry, mode: mode),
        accents: true,
      );
      final style = tester
          .renderObject<RenderParagraph>(find.text('42 dives'))
          .text
          .style!;
      expect(style.color, FeatureAccentColors.light.of('buddies'));
    });

    testWidgets('${mode.name} renders through EntityListItem', (tester) async {
      await _pump(tester, BuddyListItem(entry: _entry, mode: mode));
      final item = tester.widget<EntityListItem>(find.byType(EntityListItem));
      expect(item.mode, mode);
      expect(item.featureId, 'buddies');
    });
  }

  testWidgets('the compact row shows no chips or contact icons', (
    tester,
  ) async {
    await _pump(
      tester,
      BuddyListItem(entry: _entry, mode: ListViewMode.compact),
    );
    expect(find.byIcon(Icons.mail_outline), findsNothing);
  });
}
