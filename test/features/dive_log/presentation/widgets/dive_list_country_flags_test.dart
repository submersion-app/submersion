import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/view_config_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_item.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Dive cards show the site's country flag, as site rows do (issue #5001):
/// the detailed card beside its location line, the compact card before a
/// title that names the site. The Dives switch governs both.
class _Detailed extends CardViewConfigNotifier {
  _Detailed() : super.withMode(ListViewMode.detailed);
}

class _Compact extends CardViewConfigNotifier {
  _Compact(DiveField title, {DiveField date = DiveField.dateTime})
    : super.withMode(ListViewMode.compact) {
    state = CardViewConfig(
      mode: ListViewMode.compact,
      slots: [
        CardSlotConfig(slotId: 'title', field: title),
        CardSlotConfig(slotId: 'date', field: date),
        const CardSlotConfig(slotId: 'stat1', field: DiveField.maxDepth),
        const CardSlotConfig(slotId: 'stat2', field: DiveField.runtime),
      ],
    );
  }
}

DiveSummary _summary({
  String siteName = 'Blue Hole',
  String? country = 'Belize',
  String? code = 'BZ',
}) => DiveSummary(
  id: 'd1',
  diveNumber: 142,
  dateTime: DateTime(2026, 3, 12, 9, 40),
  maxDepth: 38,
  runtime: const Duration(minutes: 42),
  siteName: siteName,
  siteRegion: 'Lighthouse Reef',
  siteCountry: country,
  siteCountryCode: code,
  sortTimestamp: 0,
);

Future<void> _pump(
  WidgetTester tester,
  ListViewMode mode, {
  DiveSummary? summary,
  DiveField title = DiveField.siteName,
  DiveField date = DiveField.dateTime,
  bool flags = true,
}) async {
  await tester.pumpWidget(
    testApp(
      overrides: [
        ...await getBaseOverrides(),
        detailedCardConfigProvider.overrideWith((ref) => _Detailed()),
        compactCardConfigProvider.overrideWith(
          (ref) => _Compact(title, date: date),
        ),
        showDiveCountryFlagsProvider.overrideWithValue(flags),
      ],
      locale: const Locale('en'),
      child: DiveListItem(
        summary: summary ?? _summary(),
        diveNumber: 142,
        viewMode: mode,
        diveTypeLabelResolver: (id) => id,
        diveTypeShortLabelResolver: (id) => id,
        diveTypeListVisibilityPredicate: (_) => false,
        diveTypeIdOrder: (ids) => ids.toList(),
        onTap: () {},
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('detailed card draws the flag beside the location', (
    tester,
  ) async {
    await _pump(tester, ListViewMode.detailed);
    expect(find.text('Lighthouse Reef, Belize'), findsOneWidget);
    expect(tester.widget<CountryFlag>(find.byType(CountryFlag)).code, 'BZ');
  });

  // The compact row shows the location line with its flag, as the detailed
  // row and every other list do (#5542), so the place is read aloud from
  // that line rather than added to the label.
  testWidgets('compact card draws the flag beside its location line', (
    tester,
  ) async {
    await _pump(tester, ListViewMode.compact);
    expect(tester.widget<CountryFlag>(find.byType(CountryFlag)).code, 'BZ');
    final flag = tester.getRect(find.byType(CountryFlag));
    final location = tester.getRect(find.text('Lighthouse Reef, Belize'));
    expect(flag.right, lessThanOrEqualTo(location.left));
    expect(flag.center.dy, closeTo(location.center.dy, 4));
  });

  testWidgets('compact card draws no flag for a code with no country text', (
    tester,
  ) async {
    await _pump(
      tester,
      ListViewMode.compact,
      summary: _summary(country: null, code: 'BZ'),
    );
    expect(find.byType(CountryFlag), findsNothing);
  });

  for (final mode in [ListViewMode.detailed, ListViewMode.compact]) {
    testWidgets('the Dives switch off hides the ${mode.name} card flag', (
      tester,
    ) async {
      await _pump(tester, mode, flags: false);
      expect(find.byType(CountryFlag), findsNothing);
    });

    testWidgets('a screen reader hears the ${mode.name} card location once', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, mode);
      expect(find.bySemanticsLabel(RegExp('Belize')), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(r'Belize[\s\S]*Belize')),
        findsNothing,
      );
      handle.dispose();
    });
  }
}
