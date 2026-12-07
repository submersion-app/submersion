import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/plan_tank_chip.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The SDK's bundled Roboto fonts: under FLUTTER_ROOT when it is set,
/// otherwise found by walking up from the test binary to the SDK root.
String _materialFontsDir() {
  String fontsUnder(String root) =>
      p.join(root, 'bin', 'cache', 'artifacts', 'material_fonts');
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) return fontsUnder(root);
  var dir = p.dirname(Platform.resolvedExecutable);
  while (p.dirname(dir) != dir) {
    if (Directory(fontsUnder(dir)).existsSync()) return fontsUnder(dir);
    dir = p.dirname(dir);
  }
  throw StateError('No Flutter SDK above ${Platform.resolvedExecutable}');
}

const _oxygen = DiveTank(
  id: 'o2',
  volume: 3,
  startPressure: 200,
  gasMix: GasMix(o2: 100),
  role: TankRole.oxygenSupply,
);

const _diluent = DiveTank(
  id: 'dil',
  volume: 3,
  startPressure: 200,
  gasMix: GasMix(),
  role: TankRole.diluent,
);

/// The loop chips of a CCR plan in a [width]-wide editor pane, with both
/// lines of each chip set in [fontFamily].
///
/// The styles carry no line height, so each line is as tall as its font
/// makes it: a font that arrives later changes the label's height, as a
/// fallback font for one glyph does on the web.
Widget _loopChips({required String fontFamily, double width = 320}) {
  const units = UnitFormatter(AppSettings());
  return MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    // Styles that do not inherit: Theme.of merges the typography's line
    // heights into any style that does, and those heights set every line
    // to the same height whichever font draws it.
    theme: ThemeData().copyWith(
      textTheme: TextTheme(
        labelLarge: TextStyle(
          inherit: false,
          fontFamily: fontFamily,
          fontSize: 14,
        ),
        bodySmall: TextStyle(
          inherit: false,
          fontFamily: fontFamily,
          fontSize: 12,
        ),
      ),
    ),
    home: Scaffold(
      body: Align(
        alignment: AlignmentDirectional.topStart,
        child: SizedBox(
          width: width,
          child: Builder(
            builder: (context) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final tank in [_diluent, _oxygen])
                  PlanTankChip(
                    tank: tank,
                    role: tank.role,
                    units: units,
                    roleBadge: tank.role.localizedName(context.l10n),
                    onEdit: () {},
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  // A real font, registered mid-test to stand in for a font that arrives
  // after the first frame, such as the fallback a web build fetches for the
  // subscript in "O₂ Supply".
  // Read here: file reads in a testWidgets body deadlock under its fake
  // clock. The engine cannot unload a font, so the family is named for this
  // file alone and no other test can render with it.
  late ByteData lateFont;
  setUpAll(() async {
    lateFont = ByteData.sublistView(
      await File(
        p.join(_materialFontsDir(), 'Roboto-Regular.ttf'),
      ).readAsBytes(),
    );
  });

  testWidgets('the loop chips fit a 320 px pane', (tester) async {
    await tester.pumpWidget(_loopChips(fontFamily: 'PlanTankChipTestFont'));

    expect(tester.takeException(), isNull);
    expect(find.textContaining('O₂ Supply'), findsOneWidget);
    expect(find.textContaining('Diluent'), findsOneWidget);
  });

  testWidgets('the loop chips re-measure, without overflowing, when their '
      'font loads after the first frame (#5473)', (tester) async {
    // Until the family loads, every line is set in the test font. Roboto's
    // lines are taller. The chip caps its label at a height it measures
    // without laying the label out, and a Text keeps that measurement from
    // before the font arrived, so the fresh, taller label overflowed the cap.
    const family = 'PlanTankChipLateFont';
    await tester.pumpWidget(_loopChips(fontFamily: family));
    expect(tester.takeException(), isNull);
    // The label, not the chip: the chip keeps a 48 px tap target either way.
    // Nearest first: the label's own Column, not any above it.
    final oxygenLabel = find
        .ancestor(
          of: find.textContaining('O₂ Supply'),
          matching: find.byType(Column),
        )
        .first;
    final heightBefore = tester.getSize(oxygenLabel).height;

    await tester.runAsync(
      () => (FontLoader(family)..addFont(Future.value(lateFont))).load(),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(tester.getSize(oxygenLabel).height, greaterThan(heightBefore));
  });
}
