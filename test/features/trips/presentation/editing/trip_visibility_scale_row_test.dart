import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../pages/trip_detail_page_unlock_harness.dart';

/// A trip's own visibility scale, picked on its header card (issue #5543).
void main() {
  final l = AppLocalizationsEn();
  final header = l.settings_conflict_ref_trip;
  const rowKey = Key('trip-edit-visibility-scale');

  Future<void> openHeader(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l.recordEdit_editCardTooltip(header)));
    await tester.pumpAndSettle();
  }

  Future<void> openPicker(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(rowKey));
    await tester.tap(find.byKey(rowKey));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(l.forms_save));
    await tester.pumpAndSettle();
  }

  Finder inDialog(Finder f) =>
      find.descendant(of: find.byType(AlertDialog), matching: f);

  testWidgets('a preset picked on the header saves on the trip', (
    tester,
  ) async {
    final harness = await pumpTripPage(tester);
    await openHeader(tester);
    expect(
      find.descendant(
        of: find.byKey(rowKey),
        matching: find.text(l.trips_visibilityScale_useDefault),
      ),
      findsOne,
    );

    await openPicker(tester);
    // The trip's own intro: saving there can offer to re-rate dives.
    expect(inDialog(find.text(l.trips_visibilityScale_intro)), findsOne);
    expect(
      inDialog(find.textContaining('rated with a visibility range')),
      findsOne,
    );
    expect(inDialog(find.text(l.settings_visibilityScale_intro)), findsNothing);
    await tester.tap(
      inDialog(find.text(l.settings_visibilityScale_preset_tropical)),
    );
    await tester.pumpAndSettle();
    await save(tester);

    final saved = harness.save.calls.single.after;
    expect(saved.visibilityScalePreset, VisibilityScalePreset.tropical);
  });

  testWidgets('Custom thresholds are typed on the trip', (tester) async {
    final harness = await pumpTripPage(tester);
    await openHeader(tester);
    await openPicker(tester);
    await tester.tap(
      inDialog(find.text(l.settings_visibilityScale_preset_custom)),
    );
    await tester.pumpAndSettle();

    Finder field(String label) => inDialog(
      find.ancestor(of: find.text(label), matching: find.byType(TextField)),
    );
    await tester.enterText(
      field(l.settings_visibilityScale_customExcellent),
      '8',
    );
    await tester.enterText(field(l.settings_visibilityScale_customGood), '4');
    await tester.enterText(
      field(l.settings_visibilityScale_customModerate),
      '1.5',
    );
    await tester.tap(inDialog(find.text(l.common_action_save)));
    await tester.pumpAndSettle();
    await save(tester);

    final saved = harness.save.calls.single.after;
    expect(saved.visibilityScalePreset, VisibilityScalePreset.custom);
    expect(
      saved.visibilityScale,
      const VisibilityScale(
        excellentAtOrAboveM: 8,
        goodAtOrAboveM: 4,
        moderateAtOrAboveM: 1.5,
      ),
    );
  });

  testWidgets('Use my default clears the preset and keeps custom values', (
    tester,
  ) async {
    final harness = await pumpTripPage(
      tester,
      trip: redSea.copyWith(
        visibilityScalePreset: VisibilityScalePreset.custom,
        visibilityExcellentM: 8,
        visibilityGoodM: 4,
        visibilityModerateM: 1.5,
      ),
    );
    await openHeader(tester);
    await openPicker(tester);
    await tester.tap(inDialog(find.text(l.trips_visibilityScale_useDefault)));
    await tester.pumpAndSettle();
    await save(tester);

    final saved = harness.save.calls.single.after;
    expect(saved.visibilityScalePreset, isNull);
    expect(saved.visibilityExcellentM, 8);
  });

  testWidgets('the locked header names the scale only when one is set', (
    tester,
  ) async {
    await pumpTripPage(
      tester,
      trip: redSea.copyWith(
        visibilityScalePreset: VisibilityScalePreset.tropical,
      ),
    );
    expect(
      find.bySemanticsLabel(
        RegExp(
          '${l.trips_edit_label_visibilityScale}: '
          '${l.settings_visibilityScale_preset_tropical}',
        ),
      ),
      findsOne,
    );
  });

  testWidgets('a trip with no scale shows none on the locked header', (
    tester,
  ) async {
    await pumpTripPage(tester);
    expect(
      find.bySemanticsLabel(RegExp(l.trips_edit_label_visibilityScale)),
      findsNothing,
    );
  });
}
