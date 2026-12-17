import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_tissue_loading_card.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_area_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_color_schemes.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_heat_map.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import 'tissue_card_test_helpers.dart';

/// The visualization's height follows its compartment rows, never the
/// height of the card beside it (issue #5792).
void main() {
  final sixteen = sixteenCompartmentStatus();
  final timeline = List<DecoStatus>.filled(20, sixteen);
  final expected = TissueHeatMapStrip.heightFor(16);

  Future<void> pumpHost(
    WidgetTester tester, {
    required TissueVizMode mode,
    required bool stretched,
  }) async {
    // Taller than the default surface, so the stretched card gets all of
    // the column height it is given.
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_host(sixteen, timeline, mode, stretched));
    await tester.pumpAndSettle();
  }

  test('gives every compartment row the same fixed height', () {
    expect(TissueHeatMapStrip.heightFor(16), 16 * TissueHeatMapStrip.rowHeight);
    expect(TissueHeatMapStrip.heightFor(8), 8 * TissueHeatMapStrip.rowHeight);
  });

  for (final stretched in [true, false]) {
    final layout = stretched ? 'stretched' : 'natural-height';

    testWidgets('heat map is one fixed row height per compartment in a '
        '$layout card', (tester) async {
      await pumpHost(tester, mode: TissueVizMode.heatMap, stretched: stretched);

      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(TissueHeatMapStrip)).height,
        closeTo(expected, 0.5),
      );
    });

    testWidgets('area chart keeps the heat map\'s height in a $layout card', (
      tester,
    ) async {
      await pumpHost(
        tester,
        mode: TissueVizMode.stackedArea,
        stretched: stretched,
      );

      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(TissueAreaChart)).height,
        closeTo(expected, 0.5),
      );
    });
  }

  testWidgets('a stretched card still fills the height it is given', (
    tester,
  ) async {
    await pumpHost(tester, mode: TissueVizMode.heatMap, stretched: true);

    expect(
      tester.getSize(find.byType(Card)).height,
      greaterThan(900),
      reason: 'the pair keeps both columns the same height',
    );
  });
}

/// The card as the wide layout shows it when [stretched]: made as tall as a
/// long Deco / O2 / Gas switch column. Otherwise at its natural height, as
/// the narrow stacked layout shows it.
Widget _host(
  DecoStatus status,
  List<DecoStatus> timeline,
  TissueVizMode mode,
  bool stretched,
) {
  final card = CompactTissueLoadingCard(
    status: status,
    decoStatuses: timeline,
    fillHeight: stretched,
  );
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      tissueVizModeProvider.overrideWithValue(mode),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 520,
            height: stretched ? 1000 : null,
            child: card,
          ),
        ),
      ),
    ),
  );
}
