import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/wizard/wizard_step_indicator.dart';

import '../../../../helpers/material_fonts.dart';

void main() {
  const labels = ['Select', 'Review', 'Import', 'Done'];

  Widget buildTestWidget({
    List<String> stepLabels = labels,
    int currentStep = 0,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: WizardStepIndicator(labels: stepLabels, currentStep: currentStep),
      ),
    );
  }

  group('WizardStepIndicator', () {
    testWidgets('renders correct number of dots based on step count', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget());

      // Each step dot is a Container with a circle decoration.
      // We can find them by their label texts.
      expect(find.text('Select'), findsOneWidget);
      expect(find.text('Review'), findsOneWidget);
      expect(find.text('Import'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('renders correct number of dots for different step counts', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestWidget(stepLabels: ['Step A', 'Step B', 'Step C']),
      );

      expect(find.text('Step A'), findsOneWidget);
      expect(find.text('Step B'), findsOneWidget);
      expect(find.text('Step C'), findsOneWidget);
    });

    testWidgets('shows step numbers for active and future steps', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(currentStep: 1));

      // Step 1 (index 0) is completed -> shows checkmark, no "1" text
      // Step 2 (index 1) is active -> shows "2"
      // Step 3 (index 2) is future -> shows "3"
      // Step 4 (index 3) is future -> shows "4"
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('shows step number 1 for first active step', (tester) async {
      await tester.pumpWidget(buildTestWidget(currentStep: 0));

      // All steps 1-4 should show numbers when currentStep is 0
      // (none are completed)
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('shows checkmark icons for completed steps', (tester) async {
      await tester.pumpWidget(buildTestWidget(currentStep: 2));

      // Steps at index 0 and 1 are completed — they should show check icons
      expect(find.byIcon(Icons.check), findsNWidgets(2));
    });

    testWidgets('shows no checkmarks when on first step', (tester) async {
      await tester.pumpWidget(buildTestWidget(currentStep: 0));

      expect(find.byIcon(Icons.check), findsNothing);
    });

    testWidgets('shows checkmarks for all but last step when on last step', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(currentStep: 3));

      // Steps 0, 1, 2 are completed; step 3 is active
      expect(find.byIcon(Icons.check), findsNWidgets(3));
    });

    testWidgets('renders label text for each step', (tester) async {
      await tester.pumpWidget(buildTestWidget());

      for (final label in labels) {
        expect(find.text(label), findsOneWidget);
      }
    });

    testWidgets('active step label is rendered', (tester) async {
      await tester.pumpWidget(buildTestWidget(currentStep: 1));

      // The 'Review' label (index 1) should be visible
      expect(find.text('Review'), findsOneWidget);
    });

    testWidgets('connecting lines are rendered between dots', (tester) async {
      await tester.pumpWidget(buildTestWidget());

      // For 4 steps there should be 3 connecting line Containers.
      // We verify the widget builds without error and has the right structure.
      // The connecting lines use Expanded widgets between step dots.
      final expandedWidgets = tester.widgetList<Expanded>(
        find.byType(Expanded),
      );
      // There should be (stepCount - 1) = 3 Expanded connecting lines
      expect(expandedWidgets.length, equals(labels.length - 1));
    });

    testWidgets('works with two steps', (tester) async {
      await tester.pumpWidget(
        buildTestWidget(stepLabels: ['Start', 'End'], currentStep: 0),
      );

      expect(find.text('Start'), findsOneWidget);
      expect(find.text('End'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      final expandedWidgets = tester.widgetList<Expanded>(
        find.byType(Expanded),
      );
      expect(expandedWidgets.length, equals(1));
    });
  });

  group('WizardStepIndicator on a narrow screen (issue #5945)', () {
    // The file import's steps in German, as a phone shows them.
    const longLabels = [
      'Datei wählen',
      'Quelle bestätigen',
      'Felder zuordnen',
      'Überprüfen',
      'Importieren',
      'Fertig',
    ];

    Widget buildAtWidth(double width, {int currentStep = 1}) {
      return MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: WizardStepIndicator(
                labels: longLabels,
                currentStep: currentStep,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('does not overflow at phone width', (tester) async {
      await tester.pumpWidget(buildAtWidth(360));

      expect(tester.takeException(), isNull);
    });

    testWidgets('names only the current step when the labels do not fit', (
      tester,
    ) async {
      await tester.pumpWidget(buildAtWidth(360, currentStep: 1));

      expect(find.text('Quelle bestätigen'), findsOneWidget);
      expect(find.text('Datei wählen'), findsNothing);
      expect(find.text('Fertig'), findsNothing);
      // Every step still has its dot.
      expect(find.text('3'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
    });

    testWidgets('names every step when there is room', (tester) async {
      tester.view.physicalSize = const Size(2400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildAtWidth(2400));

      expect(tester.takeException(), isNull);

      for (final label in longLabels) {
        expect(find.text(label), findsOneWidget);
      }
    });

    testWidgets('still names every step to a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(buildAtWidth(360, currentStep: 1));

      // Only the current step is drawn, but VoiceOver and TalkBack must
      // still announce the others.
      expect(find.text('Datei wählen'), findsNothing);
      for (final label in longLabels) {
        expect(find.bySemanticsLabel(label), findsOneWidget);
      }
      semantics.dispose();
    });

    testWidgets('builds when narrower than a single dot', (tester) async {
      // A window shrunk this far cannot fit the dots and the row reports an
      // overflow, but building the indicator itself must not throw.
      await tester.pumpWidget(buildAtWidth(40));

      expect(tester.takeException(), isNot(isA<ArgumentError>()));
    });
  });

  group('WizardStepIndicator with the Bold Text setting (issue #5945)', () {
    // Real glyph widths: the test font draws every glyph a full em wide at
    // any weight, so bold would be no wider. Named for this file alone,
    // since the engine cannot unload a font and CI runs many test files in
    // one isolate.
    const family = 'WizardStepIndicatorTestFont';
    const base = TextStyle(fontFamily: family);
    const labels = [
      'Select File',
      'Confirm Source',
      'Map Fields',
      'Review',
      'Import',
      'Done',
    ];
    const current = 1;

    setUpAll(() async {
      await (FontLoader(family)
            ..addFont(materialFont('Roboto-Regular'))
            ..addFont(materialFont('Roboto-Bold')))
          .load();
    });

    /// The labels' total width side by side, each at least a dot wide.
    double labelsWidth({required bool bold}) {
      var total = 0.0;
      for (var i = 0; i < labels.length; i++) {
        final weight = bold
            ? FontWeight.bold
            : (i == current ? FontWeight.w600 : FontWeight.normal);
        final painter = TextPainter(
          text: TextSpan(
            text: labels[i],
            style: base.merge(TextStyle(fontSize: 12, fontWeight: weight)),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        total += painter.width < 32 ? 32 : painter.width;
        painter.dispose();
      }
      return total;
    }

    testWidgets('does not overflow when the labels fit only at normal weight', (
      tester,
    ) async {
      final plain = labelsWidth(bold: false);
      expect(labelsWidth(bold: true), greaterThan(plain + 1));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(boldText: true),
            child: child!,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                // The indicator's own padding is 16 on each side.
                width: plain + 32 + 1,
                child: const DefaultTextStyle(
                  style: base,
                  child: WizardStepIndicator(
                    labels: labels,
                    currentStep: current,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });
  });
}
