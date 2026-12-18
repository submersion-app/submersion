import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/features/maps/presentation/widgets/basemap_radio_list.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  late MockSettingsNotifier notifier;

  Future<void> pumpList(
    WidgetTester tester,
    MapStyle initial, {
    BasemapRadioList list = const BasemapRadioList(),
  }) async {
    notifier = MockSettingsNotifier(
      const AppSettings().copyWith(mapStyle: initial),
    );
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [settingsProvider.overrideWith((ref) => notifier)],
        child: SingleChildScrollView(child: list),
      ),
    );
    await tester.pump();
  }

  ListTile tile(WidgetTester tester, MapStyle style) => tester.widget<ListTile>(
    find.byKey(ValueKey('map_layers_basemap_${style.name}')),
  );

  testWidgets('shows one row per basemap with the current one selected', (
    tester,
  ) async {
    await pumpList(tester, MapStyle.esriSatellite);

    for (final style in MapStyle.values) {
      expect(
        find.byKey(ValueKey('map_layers_basemap_${style.name}')),
        findsOneWidget,
      );
      expect(tile(tester, style).selected, style == MapStyle.esriSatellite);
    }
  });

  testWidgets('choosing a row saves that basemap', (tester) async {
    await pumpList(tester, MapStyle.openStreetMap);

    await tester.tap(find.text('Topographic'));
    await tester.pump();

    expect(notifier.state.mapStyle, MapStyle.openTopoMap);
    expect(tile(tester, MapStyle.openTopoMap).selected, isTrue);
  });

  testWidgets('rows are dense unless a caller asks for full-size rows', (
    tester,
  ) async {
    await pumpList(tester, MapStyle.openStreetMap);
    expect(tile(tester, MapStyle.openTopoMap).dense, isTrue);

    await pumpList(
      tester,
      MapStyle.openStreetMap,
      list: const BasemapRadioList(dense: false),
    );
    expect(tile(tester, MapStyle.openTopoMap).dense, isFalse);
  });
}
