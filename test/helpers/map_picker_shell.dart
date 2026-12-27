import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import 'main_scaffold_stubs.dart';

/// Low windows a map picker opens in, with the system bars each one has.
/// Inside the shell the bottom bar takes another 80 from their height.
const kLowMapWindows = {
  'small phone on its side': (Size(667, 375), EdgeInsets.zero),
  'phone on its side': (Size(780, 360), EdgeInsets.only(top: 24)),
  'phone on its side with a gesture bar': (
    Size(780, 360),
    EdgeInsets.only(top: 24, bottom: 24),
  ),
  'wide phone on its side': (Size(740, 412), EdgeInsets.only(top: 24)),
};

/// Opens [picker] the way the app does, pushed inside the real shell, so its
/// map has the height the bottom bar leaves.
Future<void> pumpMapPickerInShell(
  WidgetTester tester,
  Widget picker, {
  required Size size,
  EdgeInsets systemBars = EdgeInsets.zero,
  String language = 'en',
  double textScale = 1,
}) async {
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  tester.view.padding = FakeViewPadding(
    top: systemBars.top,
    bottom: systemBars.bottom,
  );
  late BuildContext page;
  await pumpMainScaffoldShell(
    tester,
    size: size,
    settings: const AppSettings(mapNoaaCharts: true, mapSeamarks: true),
    page: Builder(
      builder: (context) {
        page = context;
        return const SizedBox();
      },
    ),
  );
  Navigator.of(page).push(
    MaterialPageRoute<void>(
      builder: (_) => Localizations.override(
        context: page,
        locale: Locale(language),
        child: picker,
      ),
    ),
  );
  // Fixed pumps: the map's tile layer never settles.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Checks that no two of [controls] share any part of the screen.
void expectNoOverlap(WidgetTester tester, Map<String, Finder> controls) {
  final rects = [
    for (final MapEntry(key: name, value: finder) in controls.entries)
      (name, tester.getRect(finder)),
  ];
  for (final (i, (name, rect)) in rects.indexed) {
    for (final (other, otherRect) in rects.skip(i + 1)) {
      expect(
        rect.overlaps(otherRect),
        isFalse,
        reason: '$name at $rect meets $other at $otherRect',
      );
    }
  }
}
