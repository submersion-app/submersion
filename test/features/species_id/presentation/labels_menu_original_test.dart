import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/media/data/services/network_video_cache.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/original_scan_state.dart';
import 'package:submersion/features/species_id/presentation/providers/label_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/original_scan_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/scan_video_download_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/identification_trigger.dart';
import 'package:submersion/features/species_id/presentation/widgets/labels_menu.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';
import '../../media/presentation/support/media_widget_harness.dart';
import 'original_scan_fakes.dart';
import 'species_id_fakes.dart';

final _link = SynologyShareLink.tryParseShareLink(
  Uri.parse('https://nas.example.com:5001/mo/sharing/code1'),
)!;

/// A download holder in which every download of a smaller copy failed.
class _FailedDownloads extends ScanVideoDownloads {
  _FailedDownloads() : super(root: () async => 'unused');

  @override
  bool failedLast(String key) => true;
}

/// A store with nothing in it, which answers once [gate] is complete.
class _EmptyRepository extends MediaIdentificationRepository {
  _EmptyRepository(this.gate);

  final Future<void> gate;

  @override
  Future<MediaIdentificationRun?> runFor(String mediaId) async {
    await gate;
    return null;
  }
}

/// A cache in which the player is downloading an original, or not.
class _PlayerCache extends NetworkVideoCache {
  _PlayerCache()
    : super(
        client: MockClient((_) => throw UnimplementedError()),
        directory: () async => Directory.systemTemp,
        headersFor: (_) async => null,
      );

  bool downloading = false;

  @override
  bool isDownloading(Uri url) => downloading;
}

/// Choosing which version of a server video to analyse (issue #6158).
void main() {
  late RecordingIdentificationService service;
  late RecordingScanLane lane;
  late _PlayerCache playerCache;

  /// The item the viewer shows, or null when it is closed.
  late ValueNotifier<MediaItem?> shown;

  /// Whether the viewer shows its toolbar, which playing a video hides.
  late ValueNotifier<bool> toolbar;

  final video = testMediaItem(id: 'v1', mediaType: MediaType.video).copyWith(
    sourceType: MediaSourceType.manifestEntry,
    url: _link.streamUri(id: 7, cacheKey: '7_1').toString(),
  );
  const sizes = VideoVersionSizes(smaller: 80000000, original: 3200000000);

  setUp(() {
    marineLifeIdEnabled = true;
    addTearDown(resetMarineLifeIdEnabled);
    service = RecordingIdentificationService();
    lane = RecordingScanLane();
    playerCache = _PlayerCache();
    shown = ValueNotifier(video);
    addTearDown(shown.dispose);
    toolbar = ValueNotifier(true);
    addTearDown(toolbar.dispose);
  });

  /// Shows the video with its toolbar action, as the viewer does.
  Future<void> show(
    WidgetTester tester, {
    MediaAnalysisState state = MediaAnalysisState.analysed,
    bool busy = false,
    bool originalByDefault = false,
    bool originalHere = false,
    VideoVersionSizes? versions = sizes,
    Future<VideoVersionSizes?>? answer,
    NetworkKind network = NetworkKind.cellular,
    Locale locale = const Locale('en'),
    List<Object> extra = const [],
  }) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: locale,
        overrides: [
          ...overrides,
          mediaIdentificationServiceProvider.overrideWithValue(service),
          originalScanLaneProvider.overrideWith((ref) => lane),
          originalHereProvider(video).overrideWith((ref) async => originalHere),
          videoVersionSizesProvider(
            video,
          ).overrideWith((ref) => answer ?? Future.value(versions)),
          networkVideoCacheProvider.overrideWithValue(playerCache),
          scanAtOriginalProvider.overrideWith(
            (ref) => ScanAtOriginalNotifier.unstored(originalByDefault),
          ),
          networkKindProvider.overrideWithValue(() async => network),
          smallerCopyReaderProvider.overrideWithValue((_) async => null),
          mediaAnalysisStatusProvider(AnalysisTarget(video, null)).overrideWith(
            (ref) async {
              // As the app's own does: it reads on after its first answer.
              await Future<void>.delayed(const Duration(milliseconds: 30));
              ref.read(scanAtOriginalProvider);
              return (state: state, found: 3);
            },
          ),
          mediaIdentificationBusyProvider(
            'v1',
          ).overrideWith((ref) => Stream.value(busy)),
          mediaIdentificationProgressProvider(
            'v1',
          ).overrideWith((ref) => Stream.value(busy ? 0.25 : null)),
          scanVideoDownloadProgressProvider(
            'v1',
          ).overrideWith((ref) => Stream.value(null)),
          mediaTagChipsProvider.overrideWith((ref, id) async => const []),
          ...extra,
        ],
        child: ValueListenableBuilder(
          valueListenable: shown,
          builder: (context, item, _) => item == null
              ? const SizedBox.shrink()
              : Column(
                  children: [
                    IdentificationTrigger(item: item),
                    ValueListenableBuilder(
                      valueListenable: toolbar,
                      builder: (context, visible, _) => visible
                          ? Consumer(
                              builder: (context, ref, _) {
                                final action = marineLifeLabelsAction(
                                  ref,
                                  item,
                                  null,
                                );
                                return Column(
                                  children: [
                                    Text('ring ${action.ring?.value}'),
                                    Text('status ${action.status?.name}'),
                                    Builder(
                                      builder: (anchor) => TextButton(
                                        onPressed: () =>
                                            action.onPressed!(anchor),
                                        child: const Text('labels'),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The scan of its own on opening is not what these are about.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    service.requested.clear();
    service.byHand.clear();
    service.fresh.clear();
    service.resolvers.clear();
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.text('labels'));
    await tester.pumpAndSettle();
  }

  Finder entry(String key) => find.byKey(ValueKey('labels_menu_$key'));
  bool enabled(WidgetTester tester, String key) =>
      tester.widget<PopupMenuItem<Object?>>(entry(key)).enabled;

  Future<void> pick(WidgetTester tester, String key) async {
    await tester.tap(entry(key));
    await tester.pumpAndSettle();
  }

  testWidgets('offers the original under Analyse, with its size', (
    tester,
  ) async {
    await show(tester);
    await openMenu(tester);
    expect(
      find.descendant(
        of: entry('analyse'),
        matching: find.text('Analyse again'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: entry('analyse_other'),
        matching: find.text('Analyse original'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: entry('analyse_other'),
        matching: find.textContaining('GB'),
      ),
      findsOneWidget,
    );
    expect(entry('stop_original'), findsNothing);
  });

  testWidgets('offers one item for a video with no choice', (tester) async {
    await show(tester, versions: null, originalByDefault: true);
    await openMenu(tester);
    expect(entry('analyse_other'), findsNothing);
    await pick(tester, 'analyse');
    expect(service.requested, ['v1']);
    expect(lane.asked, isEmpty);
  });

  testWidgets('Analyse original picked by name never asks, on mobile data '
      'too', (tester) async {
    await show(tester);
    await openMenu(tester);
    await pick(tester, 'analyse_other');
    expect(lane.asked, [('v1', true)]);
    expect(find.byType(AlertDialog), findsNothing);
    expect(service.requested, isEmpty);
  });

  testWidgets('Analyse at the default reads what it always did', (
    tester,
  ) async {
    await show(tester);
    await openMenu(tester);
    await pick(tester, 'analyse');
    expect(service.requested, ['v1']);
    expect(service.resolvers, [null]);
    expect(lane.asked, isEmpty);
  });

  testWidgets('Analyse reads the smaller copy while the player downloads '
      'the original', (tester) async {
    await show(tester);
    playerCache.downloading = true;
    await openMenu(tester);
    await pick(tester, 'analyse');
    expect(service.requested, ['v1']);
    expect(service.byHand, [true]);
    expect(service.resolvers.single, isNotNull);
  });

  testWidgets('opens at once while a slow server has not said the '
      'sizes', (tester) async {
    await show(tester, answer: Completer<VideoVersionSizes?>().future);
    await tester.tap(find.text('labels'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(entry('analyse'), findsOneWidget);
    expect(entry('analyse_other'), findsOneWidget);
    expect(find.textContaining('GB'), findsNothing);
  });

  group('with the original as default', () {
    testWidgets('Analyse downloads it at once on Wi-Fi', (tester) async {
      await show(
        tester,
        originalByDefault: true,
        network: NetworkKind.unmetered,
      );
      await openMenu(tester);
      expect(
        find.descendant(
          of: entry('analyse'),
          matching: find.textContaining('GB'),
        ),
        findsOneWidget,
      );
      await pick(tester, 'analyse');
      expect(find.byType(AlertDialog), findsNothing);
      expect(lane.asked, [('v1', true)]);
    });

    Future<void> askedOnMobileData(WidgetTester tester) async {
      await show(tester, originalByDefault: true);
      await openMenu(tester);
      await pick(tester, 'analyse');
      expect(find.text('Download the original?'), findsOneWidget);
      expect(find.textContaining('The original is'), findsOneWidget);
      expect(lane.asked, isEmpty);
    }

    testWidgets('asks first on mobile data, and downloads it on a yes', (
      tester,
    ) async {
      await askedOnMobileData(tester);
      await tester.tap(find.text('Analyse original'));
      await tester.pumpAndSettle();
      expect(lane.asked, [('v1', true)]);
      expect(service.requested, isEmpty);
    });

    testWidgets('asks on mobile data too when the size is not '
        'known', (tester) async {
      await show(
        tester,
        originalByDefault: true,
        versions: const VideoVersionSizes(smaller: 80000000),
      );
      await openMenu(tester);
      await pick(tester, 'analyse');
      expect(
        find.text(
          'You are not on Wi-Fi, and the size of the original is not known.',
        ),
        findsOneWidget,
      );
      expect(lane.asked, isEmpty);
      await tester.tap(find.text('Analyse original'));
      await tester.pumpAndSettle();
      expect(lane.asked, [('v1', true)]);
    });

    testWidgets('or reads the smaller copy', (tester) async {
      await askedOnMobileData(tester);
      await tester.tap(find.text('Analyse smaller copy'));
      await tester.pumpAndSettle();
      expect(lane.asked, isEmpty);
      expect(service.requested, ['v1']);
      expect(service.resolvers.single, isNotNull);
      expect(service.fresh, [true]);
    });

    testWidgets('or does nothing', (tester) async {
      await askedOnMobileData(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(lane.asked, isEmpty);
      expect(service.requested, isEmpty);
    });

    testWidgets('an original already here is not asked about', (tester) async {
      await show(tester, originalByDefault: true, originalHere: true);
      await openMenu(tester);
      expect(find.textContaining('GB'), findsNothing);
      await pick(tester, 'analyse');
      expect(find.byType(AlertDialog), findsNothing);
      expect(lane.asked, [('v1', true)]);
    });

    testWidgets('the smaller copy is the second item', (tester) async {
      await show(
        tester,
        originalByDefault: true,
        state: MediaAnalysisState.partial,
      );
      await openMenu(tester);
      await pick(tester, 'analyse_other');
      expect(service.requested, ['v1']);
      expect(service.byHand, [true]);
      expect(service.fresh, [false]);
      expect(service.resolvers.single, isNotNull);
    });
  });

  testWidgets('a scan of the smaller copy under way leaves the original to '
      'pick', (tester) async {
    await show(tester, busy: true, state: MediaAnalysisState.partial);
    await openMenu(tester);
    expect(enabled(tester, 'analyse'), isFalse);
    expect(enabled(tester, 'analyse_other'), isTrue);
    await pick(tester, 'analyse_other');
    expect(lane.asked, [('v1', false)]);
  });

  group('an original on its way', () {
    testWidgets('waiting: the ring and the menu say so, and it can be '
        'stopped', (tester) async {
      lane.show('v1', const OriginalScanQueued());
      await show(tester);
      expect(find.text('ring null'), findsOneWidget);
      expect(find.text('status analysing'), findsOneWidget);
      await tester.tap(find.text('labels'));
      await tester.pumpAndSettle();
      expect(find.text('Waiting to download original'), findsOneWidget);
      expect(enabled(tester, 'analyse'), isFalse);
      await pick(tester, 'stop_original');
      expect(lane.stopped, ['v1']);
      // What the original stopped goes on, as it began: on opening.
      expect(service.requested, ['v1']);
      expect(service.byHand, [false]);
    });

    testWidgets('downloading: how far it has got', (tester) async {
      lane.show('v1', const OriginalScanDownloading(0.4));
      await show(tester);
      expect(find.text('ring 0.4'), findsOneWidget);
      await openMenu(tester);
      expect(find.text('Downloading original, 40%'), findsOneWidget);
    });

    testWidgets('the size on the disabled item is as faint as its name', (
      tester,
    ) async {
      lane.show('v1', const OriginalScanDownloading(0.4));
      await show(tester);
      await openMenu(tester);
      Color? colourOf(Finder text) => tester
          .renderObject<RenderParagraph>(
            find.descendant(of: entry('analyse_other'), matching: text),
          )
          .text
          .style
          ?.color;
      expect(
        colourOf(find.textContaining('GB')),
        colourOf(find.text('Analyse original')),
      );
    });

    testWidgets('downloading, of a size not known', (tester) async {
      lane.show('v1', const OriginalScanDownloading());
      await show(tester);
      await openMenu(tester);
      expect(find.text('Downloading original'), findsOneWidget);
    });
  });

  group('an original that failed', () {
    testWidgets('is said while its video is on screen, and the smaller copy '
        'offered', (tester) async {
      lane.show('v1', const OriginalScanDownloading(0.4));
      await show(tester);
      lane.show('v1', const OriginalScanFailed());
      await tester.pumpAndSettle();
      expect(find.text('The original could not be downloaded'), findsOneWidget);
      await tester.tap(find.text('Analyse smaller copy'));
      await tester.pumpAndSettle();
      expect(service.requested, ['v1']);
      expect(service.resolvers.single, isNotNull);
      // Asked for something else: no longer the status.
      expect(lane.state, isEmpty);
    });

    testWidgets('has the smaller copy scanned again from its notice while '
        'the controls are hidden', (tester) async {
      lane.show('v1', const OriginalScanDownloading(0.4));
      await show(tester);
      toolbar.value = false;
      await tester.pumpAndSettle();
      lane.show('v1', const OriginalScanFailed());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Analyse smaller copy'));
      await tester.pumpAndSettle();
      expect(service.requested, ['v1']);
      // Analysed already: asked for without that, it would do nothing.
      expect(service.fresh, [true]);
    });

    group('whose smaller copy fails to download as well', () {
      /// Asks for it; it has failed once what this answers is complete.
      Future<Completer<void>> askForSmaller(WidgetTester tester) async {
        final stored = Completer<void>();
        lane.show('v1', const OriginalScanDownloading(0.4));
        await show(
          tester,
          extra: [
            scanVideoDownloadsProvider.overrideWithValue(_FailedDownloads()),
            mediaIdentificationRepositoryProvider.overrideWithValue(
              _EmptyRepository(stored.future),
            ),
          ],
        );
        lane.show('v1', const OriginalScanFailed());
        await tester.pumpAndSettle();
        await tester.tap(find.text('Analyse smaller copy'));
        return stored;
      }

      final failed = find.byKey(const ValueKey('labels_download_failed'));

      testWidgets('says that too', (tester) async {
        (await askForSmaller(tester)).complete();
        await tester.pumpAndSettle();
        expect(failed, findsOneWidget);
      });

      testWidgets('but not over another page', (tester) async {
        final stored = await askForSmaller(tester);
        shown.value = null;
        await tester.pumpAndSettle();
        stored.complete();
        await tester.pumpAndSettle();
        expect(failed, findsNothing);
      });
    });

    testWidgets('to decode is said as that, there and in the menu', (
      tester,
    ) async {
      await show(tester);
      lane.show('v1', const OriginalScanFailed(unreadable: true));
      await tester.pumpAndSettle();
      final said = find.text('The original could not be analysed');
      expect(said, findsOneWidget);
      expect(find.text('Analyse smaller copy'), findsOneWidget);
      await openMenu(tester);
      expect(
        find.descendant(of: find.byType(SnackBar), matching: said),
        findsOneWidget,
      );
      expect(said, findsNWidgets(2));
      expect(enabled(tester, 'analyse_other'), isTrue);
    });

    testWidgets('is not said over another page, and still in the menu when '
        'the diver is back', (tester) async {
      lane.show('v1', const OriginalScanDownloading(0.4));
      await show(tester);
      shown.value = null;
      await tester.pumpAndSettle();
      lane.show('v1', const OriginalScanFailed());
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      shown.value = video;
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await openMenu(tester);
      expect(find.text('The original could not be downloaded'), findsOneWidget);
      expect(enabled(tester, 'analyse_other'), isTrue);
    });
  });

  testWidgets('the lane is told while the video is on screen', (tester) async {
    await show(tester);
    expect(lane.onScreen, {'v1'});
    shown.value = null;
    await tester.pumpAndSettle();
    expect(lane.onScreen, isEmpty);
  });

  testWidgets('fits a narrow phone in German, at a large text size', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await show(tester, originalByDefault: true, locale: const Locale('de'));
    await openMenu(tester);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(entry('analyse'));
    await pick(tester, 'analyse');
    expect(find.text('Original laden?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
