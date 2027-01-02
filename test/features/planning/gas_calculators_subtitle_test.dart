import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/gas_calculators/presentation/gas_calculator_tools.dart';
import 'package:submersion/features/planning/presentation/planning_tools.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../helpers/test_app.dart';

/// The Gas Calculators row on the Planning hub once listed four calculators
/// by name and went stale as MND/END, Gas Density and the Trimix blender
/// joined them (#3092). A hub's subtitle may describe it in general terms or
/// name every calculator in it, but never a subset of them.
void main() {
  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('gas hub subtitles name none or all calculators '
        '(${locale.toLanguageTag()})', (tester) async {
      late Map<String, List<String>> titlesBySubtitle;

      await tester.pumpWidget(
        testApp(
          locale: locale,
          child: Builder(
            builder: (context) {
              String subtitleOf(String id) => planningToolsOf(
                context,
              ).firstWhere((t) => t.id == id).subtitle;
              titlesBySubtitle = {
                subtitleOf(kGasCalculatorsToolId): [
                  for (final tool in gasCalculatorToolsOf(context)) tool.title,
                ],
                subtitleOf(kGasBlenderToolId): [
                  for (final tool in gasBlenderToolsOf(context)) tool.title,
                ],
              };
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(titlesBySubtitle, hasLength(2));
      for (final MapEntry(key: subtitle, value: titles)
          in titlesBySubtitle.entries) {
        final named = titles.where(subtitle.contains).toList();
        expect(
          named.isEmpty || named.length == titles.length,
          isTrue,
          reason:
              'Subtitle "$subtitle" names $named but not the rest of $titles',
        );
      }
    });
  }
}
