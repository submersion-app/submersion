import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/species_id/domain/entities/dive_species_run_state.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_batch_indicator.dart';

import '../../media/presentation/support/media_widget_harness.dart';

const _running = SpeciesBatchProgress(
  diveNumber: 3,
  diveCount: 40,
  itemsDone: 120,
  itemsTotal: 900,
);

/// A run over many dives seen from every page (issue #5127): the strip the
/// main scaffold shows above the content, or above a phone's navigation.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    SpeciesBatchProgress? progress = _running,
  }) async {
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [speciesBatchProgressProvider.overrideWithValue(progress)],
        home: const Scaffold(
          body: Column(
            children: [
              SpeciesBatchStrip(),
              Expanded(child: SizedBox()),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('draws nothing with no run going', (tester) async {
    await pump(tester, progress: null);
    expect(find.byKey(const ValueKey('species_batch_strip')), findsNothing);
  });

  testWidgets('says what runs, how far, and the percentage', (tester) async {
    await pump(tester);

    expect(
      find.text(
        'Finding species · Dive 3 of 40 · 120 of 900 photos and videos',
      ),
      findsOne,
    );
    expect(find.text('13%'), findsOne);
    expect(find.byType(LinearProgressIndicator), findsOne);
  });

  testWidgets('a pause says why', (tester) async {
    await pump(
      tester,
      progress: _running.copyWith(
        paused: true,
        pauseReason: () => DiveRunPause.background,
      ),
    );

    expect(
      find.textContaining('Paused while the app is in the background'),
      findsOne,
    );
  });

  testWidgets('a cancelled run says it is stopping', (tester) async {
    await pump(tester, progress: _running.copyWith(stopping: true));

    expect(
      find.textContaining('Stopping after the photo or video in progress'),
      findsOne,
    );
  });

  testWidgets('a tap opens the progress card', (tester) async {
    await pump(
      tester,
      progress: _running.copyWith(
        paused: true,
        pauseReason: () => DiveRunPause.tooHot,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('species_batch_strip')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('species_batch_progress')), findsOne);
  });

  testWidgets('fits a narrow phone with a long logbook', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pump(
      tester,
      progress: const SpeciesBatchProgress(
        diveNumber: 12345,
        diveCount: 15000,
        itemsDone: 48000,
        itemsTotal: 52000,
      ),
    );

    expect(tester.takeException(), isNull);
  });
}
