import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_list_item.dart';
import 'package:submersion/features/dive_sites/domain/constants/site_field.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_with_dive_count.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/shared/models/entity_card_view_config.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/providers/entity_card_config_providers.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/record_chevron_expectations.dart';

const _config = EntityCardViewConfig<SiteField>(
  slots: [
    EntityCardSlotConfig(slotId: 'title', field: SiteField.siteName),
    EntityCardSlotConfig(slotId: 'subtitle', field: SiteField.location),
    EntityCardSlotConfig(slotId: 'stat1', field: SiteField.diveCount),
    EntityCardSlotConfig(slotId: 'stat2', field: SiteField.depthRange),
  ],
);

Future<List<dynamic>> _overrides() async => [
  ...await getBaseOverrides(),
  siteCompactCardConfigProvider.overrideWith(
    (ref) => EntityCardConfigNotifier<SiteField>(
      defaultConfig: _config,
      fieldFromName: SiteFieldAdapter.instance.fieldFromName,
    ),
  ),
];

const _entry = SiteWithDiveCount(
  site: DiveSite(
    id: 'site-1',
    name: 'Blue Corner Wall',
    country: 'Micronesia',
    region: 'Palau',
    minDepth: 10,
    maxDepth: 30,
    rating: 4.0,
  ),
  diveCount: 12,
);

void main() {
  group('SiteListItem', () {
    testWidgets('renders title, subtitle, both stats and the rating', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          overrides: await _overrides(),
          locale: const Locale('en'),
          child: SiteListItem(
            mode: ListViewMode.compact,
            entry: _entry,
            onTap: () {},
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Blue Corner Wall'), findsOneWidget);
      expect(find.text('Palau, Micronesia'), findsOneWidget);
      expect(find.text('12 dives'), findsOneWidget);
      expect(find.text('10-30m'), findsOneWidget);
      // A whole-star rating reads like a dive's, not "4.0" (#4573).
      expect(find.text('4'), findsOneWidget);
      expect(find.text('4.0'), findsNothing);
    });

    testWidgets('shows checkbox in selection mode', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: await _overrides(),
          child: SiteListItem(
            mode: ListViewMode.compact,
            entry: _entry,
            isSelectionMode: true,
            isSelected: true,
            onTap: () {},
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(Checkbox), findsOneWidget);
    });

    testWidgets('handles a bare site gracefully', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: await _overrides(),
          locale: const Locale('en'),
          child: SiteListItem(
            mode: ListViewMode.compact,
            entry: const SiteWithDiveCount(
              site: DiveSite(id: 's', name: 'Unknown Site'),
              diveCount: 0,
            ),
            onTap: () {},
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Unknown Site'), findsOneWidget);
      expect(find.textContaining('dives'), findsNothing);
      expect(find.textContaining('--'), findsNothing);
    });
  });

  group('country flag (issue #4426)', () {
    testWidgets('a stored code shows its flag for unread text', (tester) async {
      final korea = SiteWithDiveCount(
        site: _entry.site.copyWith(country: 'Korea', countryCode: 'KR'),
        diveCount: 1,
      );
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...await _overrides(),
            showCountryFlagsProvider.overrideWithValue(true),
          ],
          child: SiteListItem(
            mode: ListViewMode.compact,
            entry: korea,
            onTap: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<CountryFlag>(find.byType(CountryFlag)).code, 'KR');
    });

    Future<void> pumpTile(WidgetTester tester, {bool flags = true}) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...await _overrides(),
            showCountryFlagsProvider.overrideWithValue(flags),
          ],
          child: SiteListItem(
            mode: ListViewMode.compact,
            entry: _entry,
            onTap: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the location line carries the country flag', (tester) async {
      await pumpTile(tester);
      expect(tester.widget<CountryFlag>(find.byType(CountryFlag)).code, 'FM');
    });

    testWidgets('no flag when flags are off', (tester) async {
      await pumpTile(tester, flags: false);
      expect(find.byType(CountryFlag), findsNothing);
    });
  });

  testWidgets('chevron ends one card padding from the edge (#4639)', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        overrides: await _overrides(),
        child: SiteListItem(
          mode: ListViewMode.compact,
          entry: _entry,
          onTap: () {},
        ),
      ),
    );
    await tester.pump();

    expectChevronAtEndPadding(
      tester,
      bounds: tester.getRect(find.byType(EntityListItem)),
      padding: Spacing.s16,
    );
  });
}
