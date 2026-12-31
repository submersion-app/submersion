import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_presence.dart';
import 'package:submersion/features/species_id/presentation/providers/linux_ffmpeg_providers.dart';

import '../../../helpers/global_test_defaults.dart';

void main() {
  setUp(() => addTearDown(resetLinuxFfmpegFound));

  ProviderContainer container({
    required bool linux,
    required void Function() onProbe,
  }) => ProviderContainer(
    overrides: [
      isLinuxPlatformProvider.overrideWithValue(linux),
      ffmpegProbeProvider.overrideWithValue(() async {
        onProbe();
        linuxFfmpegFound = true;
        return true;
      }),
    ],
  );

  test('on Linux it looks for ffmpeg and reports what it found', () async {
    var probes = 0;
    final c = container(linux: true, onProbe: () => probes++);
    addTearDown(c.dispose);
    expect(await c.read(linuxFfmpegCheckProvider.future), isTrue);
    expect(probes, 1);
  });

  test(
    'an ffmpeg that cannot read camera video is not what it needs',
    () async {
      final c = container(
        linux: true,
        onProbe: () => linuxFfmpegLimited = true,
      );
      addTearDown(c.dispose);
      expect(await c.read(linuxFfmpegCheckProvider.future), isFalse);
      expect(linuxFfmpegFound, isTrue);
    },
  );

  test('it looks again each time a page opens, so a newly installed ffmpeg '
      'counts', () async {
    var probes = 0;
    final c = container(linux: true, onProbe: () => probes++);
    addTearDown(c.dispose);
    final first = c.listen(linuxFfmpegCheckProvider, (_, _) {});
    await c.read(linuxFfmpegCheckProvider.future);
    first.close();
    await Future<void>.delayed(Duration.zero);
    final second = c.listen(linuxFfmpegCheckProvider, (_, _) {});
    addTearDown(second.close);
    await c.read(linuxFfmpegCheckProvider.future);
    expect(probes, 2);
  });

  group('under the test harness', () {
    tearDown(applyGlobalTestDefaults);

    test('the real look is stood in for', () {
      expect(debugLinuxFfmpegProbeOverride, isNotNull);
    });

    test('the provider runs the stand-in, not ffmpeg', () async {
      var calls = 0;
      debugLinuxFfmpegProbeOverride = () async {
        calls++;
        return false;
      };
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(ffmpegProbeProvider)();
      expect(calls, 1);
    });
  });

  testWidgets('it looks again when the app comes back to the front, so '
      'ffmpeg installed meanwhile counts on a page that stayed open', (
    tester,
  ) async {
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    var probes = 0;
    final c = container(linux: true, onProbe: () => probes++);
    final page = c.listen(linuxFfmpegCheckProvider, (_, _) {});
    await tester.pump();
    expect(probes, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // A watching page reads it again as it rebuilds.
    c.read(linuxFfmpegCheckProvider);
    await tester.pump();
    expect(probes, 2);
    page.close();
    c.dispose();
    await tester.pump(const Duration(seconds: 1));
  });

  test('off Linux it never looks', () async {
    var probes = 0;
    final c = container(linux: false, onProbe: () => probes++);
    addTearDown(c.dispose);
    expect(await c.read(linuxFfmpegCheckProvider.future), isFalse);
    expect(probes, 0);
  });
}
