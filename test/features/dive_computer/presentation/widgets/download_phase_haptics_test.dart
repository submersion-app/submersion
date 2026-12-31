import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/download_step_widget.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

import '../../../../support/haptics_recorder.dart';

void main() {
  Future<AppHaptics> haptics(WidgetTester tester) async {
    late AppHaptics result;
    await tester.pumpWidget(
      withHaptics(
        Builder(
          builder: (context) {
            result = AppHaptics.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return result;
  }

  testWidgets('a download ticks when dives arrive, taps on success', (
    tester,
  ) async {
    final recorded = recordHaptics();
    final h = await haptics(tester);

    downloadPhaseHaptics(h, null, DownloadPhase.connecting);
    downloadPhaseHaptics(
      h,
      DownloadPhase.connecting,
      DownloadPhase.downloading,
    );
    downloadPhaseHaptics(
      h,
      DownloadPhase.downloading,
      DownloadPhase.downloading,
    );
    downloadPhaseHaptics(
      h,
      DownloadPhase.downloading,
      DownloadPhase.processing,
    );
    downloadPhaseHaptics(h, DownloadPhase.processing, DownloadPhase.complete);
    await tester.pump(AppHaptics.successGap);

    expect(recorded, [Haptic.selection, Haptic.light, Haptic.light]);
  });

  testWidgets('a failed download warns, a cancelled one stays silent', (
    tester,
  ) async {
    final recorded = recordHaptics();
    final h = await haptics(tester);

    downloadPhaseHaptics(h, DownloadPhase.connecting, DownloadPhase.cancelled);
    downloadPhaseHaptics(h, DownloadPhase.connecting, DownloadPhase.error);
    downloadPhaseHaptics(h, DownloadPhase.error, DownloadPhase.error);
    await tester.pump();

    expect(recorded, [Haptic.heavy]);
  });
}
