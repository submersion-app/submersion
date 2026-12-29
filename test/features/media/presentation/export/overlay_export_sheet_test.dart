import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/overlay_export/exported_divers.dart';
import 'package:submersion/features/media/domain/overlay_export/layer_availability.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/presentation/export/overlay_export_flow.dart';
import 'package:submersion/features/media/presentation/export/overlay_export_preview.dart';
import 'package:submersion/features/media/presentation/export/overlay_export_sheet.dart';
import 'package:submersion/features/media/presentation/export/overlay_timeline_builder.dart';
import 'package:submersion/features/media/presentation/helpers/share_preparation.dart';
import 'package:submersion/features/media/presentation/providers/overlay_export_choices_provider.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/core/providers/provider.dart';

import '../../../../helpers/global_test_defaults.dart';

class _NoEncoder implements ColorEncoder {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaItem _item(String id, {MediaType type = MediaType.photo}) => MediaItem(
  id: id,
  diveId: 'd1',
  mediaType: type,
  sourceType: MediaSourceType.platformGallery,
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  width: 1600,
  height: 900,
  durationSeconds: type == MediaType.video ? 30 : null,
);

const _needsFfmpeg =
    'Exporting videos needs ffmpeg with x264. '
    'Install it, then try again.';

const _units = AppSettings();
const _ready = OverlaySources(units: _units);

PerdixFaceData _face(int s) =>
    PerdixFaceData(diveTimeSeconds: s, depthMeters: 10);

/// The Export with overlays sheet (issue #5143).
void main() {
  late List<(OverlayExportChoices, OverlayExportDestination)> exports;

  Future<ProviderContainer> pump(
    WidgetTester tester,
    List<MediaItem> items, {
    Map<String, OverlaySources> sources = const {},
    bool encoder = true,
    Override? encoderOverride,
    Size size = const Size(420, 1000),
  }) async {
    exports = [];
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          encoderOverride ??
              colorEncoderProvider.overrideWithValue(
                encoder ? _NoEncoder() : null,
              ),
          transcodeEngineProvider.overrideWithValue(null),
          resolvedFullResolutionProvider.overrideWith(
            (ref, item) async =>
                const ResolvedAssetResult(status: ResolutionStatus.unavailable),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: OverlayExportSheet(
                  items: items,
                  readSources: (ref, item, l10n, {withFace = true}) async =>
                      sources[item.id] ?? _ready,
                  onExport: (choices, destination) async {
                    exports.add((choices, destination));
                    return true;
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  SwitchListTile layer(WidgetTester tester, String title) =>
      tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, title));

  testWidgets('a layer with nothing to draw is off and says why', (
    tester,
  ) async {
    await pump(
      tester,
      [_item('p1')],
      sources: {
        'p1': const OverlaySources(
          units: _units,
          diveReason: LayerUnavailable.noDive,
          speciesReason: LayerUnavailable.notAnalysed,
        ),
      },
    );
    expect(layer(tester, 'Dive computer').onChanged, isNull);
    expect(layer(tester, 'Dive profile').onChanged, isNull);
    expect(find.text('No dive linked'), findsNWidgets(2));
  });

  testWidgets('a selection has a layer when any item has it', (tester) async {
    await pump(
      tester,
      [_item('p1'), _item('p2')],
      sources: {
        'p1': const OverlaySources(
          units: _units,
          diveReason: LayerUnavailable.noDive,
        ),
        'p2': const OverlaySources(units: _units, faceAt: _face, profile: []),
      },
    );
    expect(layer(tester, 'Dive computer').onChanged, isNotNull);
  });

  testWidgets('the resolution row shows only with a video', (tester) async {
    await pump(tester, [_item('p1')]);
    expect(find.text('Resolution'), findsNothing);
    await pump(tester, [_item('v1', type: MediaType.video)]);
    expect(find.text('Resolution'), findsOneWidget);
    expect(find.text('720p'), findsOneWidget);
  });

  testWidgets('Save and Share export with the choices', (tester) async {
    await pump(tester, [_item('v1', type: MediaType.video)]);
    await tester.tap(find.text('720p'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(exports.single.$2, OverlayExportDestination.save);
    expect(exports.single.$1.resolution, ExportResolution.p720);
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(exports.last.$2, OverlayExportDestination.share);
  });

  testWidgets('only Save is offered where the share sheet takes no files', (
    tester,
  ) async {
    debugCanShareFiles = false;
    addTearDown(applyGlobalTestDefaults);
    await pump(tester, [_item('p1')]);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Share'), findsNothing);
  });

  testWidgets('with no video encoder, a video-only selection cannot export', (
    tester,
  ) async {
    await pump(tester, [_item('v1', type: MediaType.video)], encoder: false);
    expect(find.text(_needsFfmpeg), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    expect(find.text('Share'), findsNothing);
  });

  testWidgets('an encoder installed while the sheet is open is taken up', (
    tester,
  ) async {
    final installed = StateProvider((ref) => false);
    final container = await pump(
      tester,
      [_item('v1', type: MediaType.video)],
      sources: {
        'v1': const OverlaySources(units: _units, faceAt: _face, profile: []),
      },
      encoderOverride: colorEncoderProvider.overrideWith(
        (ref) => ref.watch(installed) ? _NoEncoder() : null,
      ),
    );
    expect(find.text(_needsFfmpeg), findsOneWidget);
    container.read(installed.notifier).state = true;
    await tester.pumpAndSettle();
    expect(find.text(_needsFfmpeg), findsNothing);
    expect(find.text('Resolution'), findsOneWidget);
    // Its layers were read too: their switches are on offer.
    expect(layer(tester, 'Dive computer').onChanged, isNotNull);
  });

  testWidgets('a partly scanned video says how much was scanned', (
    tester,
  ) async {
    await pump(
      tester,
      [_item('v1', type: MediaType.video)],
      sources: {
        'v1': const OverlaySources(
          units: _units,
          scannedMs: 130000,
          videoMs: 300000,
        ),
      },
    );
    expect(find.text('Scanned 2:10 of 5:00'), findsOneWidget);
  });

  testWidgets('dragging the face moves it and the place is remembered', (
    tester,
  ) async {
    final container = await pump(
      tester,
      [_item('p1')],
      sources: {
        'p1': const OverlaySources(units: _units, faceAt: _face, profile: []),
      },
    );
    final before = container.read(overlayExportChoicesProvider).faceFraction;
    await tester.drag(
      find.byKey(OverlayExportSheet.faceKey),
      const Offset(-60, 40),
    );
    await tester.pumpAndSettle();
    final after = container.read(overlayExportChoicesProvider).faceFraction;
    expect(after.dx, lessThan(before.dx));
    expect(after.dy, greaterThan(before.dy));
  });

  testWidgets('scrubbing moves the preview when the thumb is let go', (
    tester,
  ) async {
    await pump(tester, [_item('v1', type: MediaType.video)]);
    int shownAt() => tester
        .widget<OverlayExportPreview>(find.byType(OverlayExportPreview))
        .positionMs;
    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(5000);
    await tester.pump();
    // Each position on the way would be a frame decoded for nothing.
    expect(shownAt(), 0);
    tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(5000);
    await tester.pump();
    expect(shownAt(), 5000);
  });

  testWidgets('the scrubber has a name for screen readers', (tester) async {
    await pump(tester, [_item('v1', type: MediaType.video)]);
    expect(find.bySemanticsLabel(RegExp('Preview position')), findsOneWidget);
  });

  testWidgets('a Lightroom-only video selection does not blame ffmpeg', (
    tester,
  ) async {
    await pump(tester, [
      MediaItem(
        id: 'c1',
        diveId: 'd1',
        mediaType: MediaType.video,
        sourceType: MediaSourceType.serviceConnector,
        takenAt: DateTime.utc(2026),
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    ]);
    expect(find.text(_needsFfmpeg), findsNothing);
    expect(find.text('Nothing here can be exported'), findsOneWidget);
  });

  group('reading the selection', () {
    Widget host(
      List<MediaItem> items,
      OverlaySourcesProbe read, {
      bool shown = true,
    }) => ProviderScope(
      overrides: [
        colorEncoderProvider.overrideWithValue(_NoEncoder()),
        transcodeEngineProvider.overrideWithValue(null),
        resolvedFullResolutionProvider.overrideWith(
          (ref, item) async =>
              const ResolvedAssetResult(status: ResolutionStatus.unavailable),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: shown
              ? OverlayExportSheet(
                  items: items,
                  readSources: read,
                  onExport: (choices, destination) async => true,
                )
              : const SizedBox(),
        ),
      ),
    );

    testWidgets('closing the sheet mid-read raises nothing', (tester) async {
      final gate = Completer<OverlaySources>();
      Future<OverlaySources> read(
        WidgetRef ref,
        MediaItem item,
        AppLocalizations l10n, {
        bool withFace = true,
      }) => gate.future;
      await tester.pumpWidget(host([_item('p1')], read));
      await tester.pump();
      await tester.pumpWidget(host([_item('p1')], read, shown: false));
      // A read that outlives the sheet fails touching its disposed ref.
      gate.completeError(StateError('ref used after dispose'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('items that cannot be exported are not read', (tester) async {
      final read = <String>[];
      Future<OverlaySources> probe(
        WidgetRef ref,
        MediaItem item,
        AppLocalizations l10n, {
        bool withFace = true,
      }) async {
        read.add(item.id);
        return _ready;
      }

      await tester.pumpWidget(
        host([
          _item('p1'),
          MediaItem(
            id: 'doc',
            diveId: 'd1',
            mediaType: MediaType.document,
            sourceType: MediaSourceType.platformGallery,
            takenAt: DateTime.utc(2026),
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
        ], probe),
      );
      await tester.pumpAndSettle();
      expect(read, ['p1']);
      // Loaded: the switches are on.
      expect(layer(tester, 'Dive computer').onChanged, isNotNull);
    });

    testWidgets('a superseded read stops', (tester) async {
      final read = <String>[];
      final gate = Completer<void>();
      Future<OverlaySources> probe(
        WidgetRef ref,
        MediaItem item,
        AppLocalizations l10n, {
        bool withFace = true,
      }) async {
        read.add(item.id);
        if (item.id.startsWith('old')) await gate.future;
        return _ready;
      }

      final old = [for (var i = 0; i < 12; i++) _item('old$i')];
      await tester.pumpWidget(host(old, probe));
      await tester.pump();
      await tester.pumpWidget(host([_item('new')], probe));
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      // The old load's first batch was under way; the rest never start.
      expect(read.where((id) => id.startsWith('old')).length, lessThan(12));
      expect(read, contains('new'));
    });
  });

  group('Diver names (issue #5887)', () {
    const box = IdentificationBox(x: 0.1, y: 0.2, width: 0.2, height: 0.5);
    OverlaySources named(int count) => OverlaySources(
      units: _units,
      diverMarks: [
        for (var k = 0; k < count; k++)
          const ExportedDiverMark(box: box, name: 'Sam'),
      ],
      diverReason: diverLayerReason(namedDivers: count),
    );

    setUp(() => diverDetectionEnabled = true);
    tearDown(resetDiverDetectionEnabled);

    testWidgets('off at first, counting the named divers', (tester) async {
      await pump(tester, [_item('p1')], sources: {'p1': named(2)});
      final divers = layer(tester, 'Diver names');
      expect(divers.value, isFalse);
      expect(divers.onChanged, isNotNull);
      expect(find.text('2 named divers'), findsOneWidget);
    });

    testWidgets('a selection counts only the items with named divers', (
      tester,
    ) async {
      await pump(
        tester,
        [_item('p1'), _item('p2')],
        sources: {'p1': named(1), 'p2': named(0)},
      );
      expect(layer(tester, 'Diver names').onChanged, isNotNull);
      expect(find.text('1 named diver'), findsOneWidget);
    });

    testWidgets('none named: off, says why, and never exported', (
      tester,
    ) async {
      final container = await pump(
        tester,
        [_item('p1')],
        sources: {'p1': named(0)},
      );
      expect(layer(tester, 'Diver names').onChanged, isNull);
      expect(find.text('No divers named'), findsOneWidget);
      await container
          .read(overlayExportChoicesProvider.notifier)
          .set(const OverlayExportChoices(divers: true), persist: false);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(exports.single.$1.divers, isFalse);
    });

    testWidgets('turned on, the export carries them', (tester) async {
      await pump(tester, [_item('p1')], sources: {'p1': named(1)});
      await tester.ensureVisible(find.text('Diver names'));
      await tester.tap(find.text('Diver names'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(exports.single.$1.divers, isTrue);
    });

    testWidgets('no switch with diver finding off', (tester) async {
      diverDetectionEnabled = false;
      await pump(tester, [_item('p1')], sources: {'p1': named(1)});
      expect(find.text('Diver names'), findsNothing);
    });

    testWidgets('a remembered opt-in holds Save and Share until its switch '
        'can be turned off', (tester) async {
      tester.view.physicalSize = const Size(420, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reading = Completer<OverlaySources>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            colorEncoderProvider.overrideWithValue(_NoEncoder()),
            transcodeEngineProvider.overrideWithValue(null),
            resolvedFullResolutionProvider.overrideWith(
              (ref, item) async => const ResolvedAssetResult(
                status: ResolutionStatus.unavailable,
              ),
            ),
            overlayExportChoicesProvider.overrideWith(
              (ref) => OverlayExportChoicesNotifier.unstored()
                ..set(const OverlayExportChoices(divers: true), persist: false),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: OverlayExportSheet(
                items: [_item('p1')],
                readSources: (ref, item, l10n, {withFace = true}) =>
                    reading.future,
                onExport: (choices, destination) async => true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      OutlinedButton save() => tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Save'),
      );
      expect(save().onPressed, isNull);
      reading.complete(named(1));
      await tester.pump();
      await tester.pump();
      expect(save().onPressed, isNotNull);
    });

    testWidgets('with diver names off, Save is ready while items load', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reading = Completer<OverlaySources>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            colorEncoderProvider.overrideWithValue(_NoEncoder()),
            transcodeEngineProvider.overrideWithValue(null),
            resolvedFullResolutionProvider.overrideWith(
              (ref, item) async => const ResolvedAssetResult(
                status: ResolutionStatus.unavailable,
              ),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: OverlayExportSheet(
                items: [_item('p1')],
                readSources: (ref, item, l10n, {withFace = true}) =>
                    reading.future,
                onExport: (choices, destination) async => true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Save'))
            .onPressed,
        isNotNull,
      );
      reading.complete(named(0));
      await tester.pump();
    });

    testWidgets('an item whose read fails has no named divers', (tester) async {
      exports = [];
      tester.view.physicalSize = const Size(420, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            colorEncoderProvider.overrideWithValue(_NoEncoder()),
            transcodeEngineProvider.overrideWithValue(null),
            resolvedFullResolutionProvider.overrideWith(
              (ref, item) async => const ResolvedAssetResult(
                status: ResolutionStatus.unavailable,
              ),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: OverlayExportSheet(
                items: [_item('p1')],
                readSources: (ref, item, l10n, {withFace = true}) async =>
                    throw StateError('read failed'),
                onExport: (choices, destination) async => true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(layer(tester, 'Diver names').onChanged, isNull);
      expect(find.text('No divers named'), findsOneWidget);
    });
  });
}
