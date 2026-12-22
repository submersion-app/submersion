import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
import 'package:submersion/features/pop_out/presentation/providers/pop_out_host.dart';
import 'package:submersion/features/pop_out/presentation/providers/pop_out_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:video_player/video_player.dart';

import '../../../../helpers/fake_pop_out_windows.dart';
import '../../../../helpers/test_database.dart';
import 'video_viewer_test_harness.dart';

/// The viewer tells the profile pop-out which dive and moment it shows
/// (issue #5339).
void main() {
  late SharedPreferences prefs;
  late RecordingPopOutHost host;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({'perdix_overlay_enabled': false});
    prefs = await SharedPreferences.getInstance();
    host = RecordingPopOutHost();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  final media = MediaItem(
    id: 'm1',
    diveId: 'd1',
    mediaType: MediaType.photo,
    sourceType: MediaSourceType.platformGallery,
    platformAssetId: 'g1',
    takenAt: DateTime.utc(2026, 7, 1, 10),
    createdAt: DateTime.utc(2026, 7, 1),
    updatedAt: DateTime.utc(2026, 7, 1),
    enrichment: MediaEnrichment(
      id: 'e1',
      mediaId: 'm1',
      diveId: 'd1',
      elapsedSeconds: 180,
      depthMeters: 15.0,
      matchConfidence: MatchConfidence.exact,
      createdAt: DateTime.utc(2026, 7, 1),
    ),
  );

  final dive = domain.Dive(
    id: 'd1',
    dateTime: DateTime.utc(2026, 7, 1, 9, 30),
    profile: const [
      domain.DiveProfilePoint(timestamp: 0, depth: 0.0),
      domain.DiveProfilePoint(timestamp: 120, depth: 20.0),
      domain.DiveProfilePoint(timestamp: 240, depth: 5.0),
    ],
  );

  Future<void> settle(WidgetTester tester) => tester.runAsync(() async {
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await tester.pump();
    }
  });

  testWidgets(
    "the viewer reports a synced photo's dive and moment, and ends on close",
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.runAsync(
        () => tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              diveProvider('d1').overrideWith((ref) async => dive),
              popOutAvailableProvider.overrideWithValue(true),
              popOutHostNotifierProvider.overrideWith(() => host),
            ],
            child: MaterialApp(
              navigatorKey: navigator,
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const SizedBox(),
            ),
          ),
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              MediaViewerPage(mediaList: [media], initialMediaId: 'm1'),
        ),
      );
      await settle(tester);
      expect(host.calls, contains('show:d1:180'));

      navigator.currentState!.pop();
      await settle(tester);
      expect(host.calls.last, 'end');
    },
  );

  testWidgets("a synced video's moment follows its playback position", (
    tester,
  ) async {
    final clip = video('v1').copyWith(
      diveId: 'd1',
      enrichment: MediaEnrichment(
        id: 'e2',
        mediaId: 'v1',
        diveId: 'd1',
        elapsedSeconds: 220,
        depthMeters: 20.0,
        matchConfidence: MatchConfidence.exact,
        createdAt: DateTime.utc(2026, 7, 1),
      ),
    );
    await pumpVideoViewer(
      tester,
      prefs,
      mediaList: [clip],
      overrides: [
        diveProvider('d1').overrideWith((ref) async => dive),
        popOutAvailableProvider.overrideWithValue(true),
        popOutHostNotifierProvider.overrideWith(() => host),
      ],
    );
    expect(host.calls, contains('show:d1:220'));

    final controller = tester
        .widget<VideoPlayer>(find.byType(VideoPlayer))
        .controller;
    await tester.runAsync(() => controller.seekTo(const Duration(seconds: 5)));
    await tester.pump();
    expect(host.calls.last, 'show:d1:225');

    // Past the end of the dive's profile (240 s): held at its last second.
    await tester.runAsync(() => controller.seekTo(const Duration(seconds: 29)));
    await tester.pump();
    expect(host.calls.last, 'show:d1:240');
  });
}
