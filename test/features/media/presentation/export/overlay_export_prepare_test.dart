import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/presentation/export/overlay_export_prepare.dart';
import 'package:submersion/features/media/presentation/export/overlay_timeline_builder.dart';
import 'package:submersion/features/media/presentation/helpers/share_preparation.dart';
import 'package:submersion/features/media/presentation/providers/color_correction_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../media_store/mp4_recording_info_test.dart'
    show identityMatrix, movie, mvhd, trak;

MediaItem _item(
  String id, {
  MediaType type = MediaType.video,
  MediaSourceType source = MediaSourceType.platformGallery,
}) => MediaItem(
  id: id,
  diveId: 'd1',
  mediaType: type,
  sourceType: source,
  originalFilename: type == MediaType.video ? '$id.mov' : '$id.jpg',
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  durationSeconds: 2,
);

enum _Outcome { ok, fail, diverCancels }

class _FakeEncoder implements ColorEncoder {
  _FakeEncoder(this.outcomes);
  final List<_Outcome> outcomes;
  final calls = <({String source, OverlayTimeline? overlay, int? shortSide})>[];

  @override
  Future<void> encodeWithColor({
    required File source,
    required File output,
    required ColorTimeline timeline,
    ColorEncodeCancel? cancel,
    void Function(double fraction)? onProgress,
    OverlayTimeline? overlay,
    int? outputShortSide,
  }) async {
    calls.add((
      source: source.path,
      overlay: overlay,
      shortSide: outputShortSide,
    ));
    switch (outcomes[calls.length - 1]) {
      case _Outcome.ok:
        await output.writeAsString('mp4');
      case _Outcome.fail:
        throw const TranscodeException('encoder error');
      case _Outcome.diverCancels:
        // The diver taps Cancel while this one encodes.
        cancel!.cancel();
        throw const TranscodeCancelledException();
    }
  }
}

/// Issue #5143: a selection exported with overlays.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory temp;
  late File clip;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('overlay_prep_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          pathChannel,
          (call) async =>
              call.method == 'getTemporaryDirectory' ? temp.path : null,
        );
    // A 1920x1080, 2 s movie for the size and length reads.
    clip = File(p.join(temp.path, 'clip.mov'))
      ..writeAsBytesSync(
        movie([
          mvhd(DateTime.utc(2026)),
          trak(identityMatrix, width: 1920, height: 1080),
        ]),
      );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
    await temp.delete(recursive: true);
  });

  Future<OverlayExportPreparation> prepare(
    WidgetTester tester,
    List<MediaItem> items, {
    ColorEncoder? encoder,
    OverlayExportChoices choices = const OverlayExportChoices(),
    Set<String> photosThatFail = const {},
  }) async {
    late WidgetRef widgetRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          diverAutoColorCorrectionProvider.overrideWithValue(false),
          colorEncoderProvider.overrideWithValue(encoder),
          resolvedFilePathProvider.overrideWith((ref, item) async => clip.path),
          videoFileAccessProvider.overrideWithValue(
            <R>({path, bookmarkRef, required read}) async =>
                path == null ? null : read(path),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            widgetRef = ref;
            return const SizedBox();
          },
        ),
      ),
    );
    final stop = ColorEncodeCancel();
    return (await tester.runAsync(
      () => prepareOverlayExport(
        widgetRef,
        items,
        choices,
        l10n: lookupAppLocalizations(const Locale('en')),
        locale: const Locale('en'),
        theme: ThemeData(),
        onProgress: (_) {},
        cancel: stop,
        readSources: (ref, item, l10n) async =>
            const OverlaySources(units: AppSettings()),
        exportPhoto:
            (
              ref,
              item,
              choices, {
              required sources,
              required locale,
              required theme,
            }) async {
              if (photosThatFail.contains(item.id)) return null;
              final file = File(p.join(temp.path, '${item.id}-overlay.jpg'));
              await file.writeAsBytes(Uint8List(4));
              return XFile(file.path);
            },
      ),
    ))!;
  }

  testWidgets('a mixed selection exports what it can and counts the rest', (
    tester,
  ) async {
    final result = await prepare(
      tester,
      [
        _item('p1', type: MediaType.photo),
        _item('v1'),
        _item('p2', type: MediaType.photo),
        _item('c1', source: MediaSourceType.serviceConnector),
        _item('d1', type: MediaType.document),
      ],
      encoder: _FakeEncoder([_Outcome.ok]),
      photosThatFail: {'p2'},
    );
    final ready = result as OverlayExportReady;
    expect(ready.files.map((f) => p.basename(f.path)), [
      'p1-overlay.jpg',
      'v1-overlay.mp4',
    ]);
    expect(ready.failed, 1);
    expect(ready.skipped, 2);
  });

  testWidgets('the encoder gets the overlay and the chosen short side', (
    tester,
  ) async {
    final encoder = _FakeEncoder([_Outcome.ok]);
    await prepare(
      tester,
      [_item('v1')],
      encoder: encoder,
      choices: const OverlayExportChoices(resolution: ExportResolution.p720),
    );
    expect(encoder.calls.single.source, clip.path);
    expect(encoder.calls.single.overlay, isNotNull);
    expect(encoder.calls.single.shortSide, 720);
  });

  testWidgets('a failed video is counted and the rest carry on', (
    tester,
  ) async {
    final result = await prepare(tester, [
      _item('v1'),
      _item('v2'),
    ], encoder: _FakeEncoder([_Outcome.fail, _Outcome.ok]));
    final ready = result as OverlayExportReady;
    expect(ready.failed, 1);
    expect(ready.files.map((f) => p.basename(f.path)), ['v2-overlay.mp4']);
  });

  testWidgets('cancelling deletes every copy written', (tester) async {
    final result = await prepare(tester, [
      _item('v1'),
      _item('v2'),
    ], encoder: _FakeEncoder([_Outcome.ok, _Outcome.diverCancels]));
    expect(result, isA<OverlayExportCancelled>());
    final left = await tester.runAsync(
      () => temp
          .list(recursive: true)
          .where((e) => e.path.endsWith('-overlay.mp4'))
          .toList(),
    );
    expect(left, isEmpty);
  });

  testWidgets('with no encoder here, videos are skipped and photos go', (
    tester,
  ) async {
    final result = await prepare(tester, [
      _item('v1'),
      _item('p1', type: MediaType.photo),
    ]);
    final ready = result as OverlayExportReady;
    expect(ready.skipped, 1);
    expect(ready.files, hasLength(1));
  });

  testWidgets('a video whose length cannot be read fails, not half-drawn', (
    tester,
  ) async {
    // No movie header and no stored length.
    clip.writeAsBytesSync(
      movie([trak(identityMatrix, width: 1920, height: 1080)]),
    );
    final encoder = _FakeEncoder([_Outcome.ok]);
    final unknown = MediaItem(
      id: 'v1',
      diveId: 'd1',
      mediaType: MediaType.video,
      sourceType: MediaSourceType.platformGallery,
      takenAt: DateTime.utc(2026),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final result = await prepare(tester, [unknown], encoder: encoder);
    final ready = result as OverlayExportReady;
    expect(ready.failed, 1);
    expect(encoder.calls, isEmpty);
  });
}
