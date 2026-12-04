import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/services/background_holds.dart';
import 'package:submersion/features/species_id/presentation/providers/carry_on_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/video_playhead_reporter.dart';

import '../../media/presentation/support/media_widget_harness.dart';
import 'species_id_fakes.dart';

/// A video playing in the viewer holds scans carried on in the background,
/// so two videos are never decoded at once (issue #5334).
void main() {
  late ValueNotifier<VideoPlayerValue> playback;
  late BackgroundHolds holds;
  late bool flagBefore;

  setUp(() {
    flagBefore = marineLifeIdEnabled;
    marineLifeIdEnabled = true;
    holds = BackgroundHolds();
    playback = ValueNotifier(
      const VideoPlayerValue(
        duration: Duration(minutes: 3),
        isInitialized: true,
      ),
    );
  });
  tearDown(() {
    marineLifeIdEnabled = flagBefore;
    playback.dispose();
    holds.dispose();
  });

  Future<void> pump(WidgetTester tester, {bool show = true}) =>
      tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaIdentificationServiceProvider.overrideWithValue(
              RecordingIdentificationService(),
            ),
            backgroundHoldsProvider.overrideWithValue(holds),
          ],
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: show
                ? VideoPlayheadReporter(
                    playback: playback,
                    item: testMediaItem(id: 'v1', mediaType: MediaType.video),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      );

  void playing(bool on) =>
      playback.value = playback.value.copyWith(isPlaying: on);

  testWidgets('holds while the video plays, not while paused', (tester) async {
    await pump(tester);
    expect(holds.held, isFalse);
    playing(true);
    expect(holds.held, isTrue);
    playing(false);
    expect(holds.held, isFalse);
  });

  testWidgets('a video already playing holds from the start', (tester) async {
    playing(true);
    await pump(tester);
    expect(holds.held, isTrue);
  });

  testWidgets('leaving the video lets go', (tester) async {
    await pump(tester);
    playing(true);
    await pump(tester, show: false);
    expect(holds.held, isFalse);
  });
}
