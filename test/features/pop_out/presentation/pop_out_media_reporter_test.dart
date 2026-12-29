import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/pop_out/presentation/providers/pop_out_host.dart';
import 'package:submersion/features/pop_out/presentation/providers/pop_out_providers.dart';
import 'package:submersion/features/pop_out/presentation/widgets/pop_out_media_reporter.dart';

import '../../../helpers/fake_pop_out_windows.dart';

void main() {
  late RecordingPopOutHost host;
  late ValueNotifier<Duration> playback;
  final navigator = GlobalKey<NavigatorState>();

  setUp(() {
    host = RecordingPopOutHost();
    playback = ValueNotifier(Duration.zero);
  });

  tearDown(() => playback.dispose());

  Widget reporter({
    String? diveId = 'd1',
    int? moment = 600,
    int? maxSeconds = 3000,
    bool video = false,
  }) => PopOutMediaReporter(
    diveId: diveId,
    momentSeconds: moment,
    maxSeconds: maxSeconds,
    playback: video ? playback : null,
    position: video ? () => playback.value : null,
    child: const SizedBox(),
  );

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    bool available = true,
  }) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        popOutAvailableProvider.overrideWithValue(available),
        popOutHostNotifierProvider.overrideWith(() => host),
      ],
      child: MaterialApp(navigatorKey: navigator, home: child),
    ),
  );

  testWidgets('a synced photo reports its dive and moment', (tester) async {
    await pump(tester, reporter());
    expect(host.calls, ['show:d1:600']);
  });

  testWidgets('an unsynced item reports its dive with no moment', (
    tester,
  ) async {
    await pump(tester, reporter(moment: null));
    expect(host.calls, ['show:d1:null']);
  });

  testWidgets('a playing video follows the playback second, once per second', (
    tester,
  ) async {
    await pump(tester, reporter(video: true));
    for (final ms in [400, 900, 1200, 5000]) {
      playback.value = Duration(milliseconds: ms);
    }
    expect(host.calls, ['show:d1:600', 'show:d1:601', 'show:d1:605']);
  });

  testWidgets('scrubbing back while paused moves it back', (tester) async {
    await pump(tester, reporter(video: true));
    playback.value = const Duration(seconds: 5);
    playback.value = const Duration(seconds: 2);
    expect(host.calls.last, 'show:d1:602');
  });

  testWidgets('a clip past the end of the dive stops at the last second', (
    tester,
  ) async {
    await pump(tester, reporter(moment: 2990, video: true));
    playback.value = const Duration(seconds: 30);
    expect(host.calls.last, 'show:d1:3000');
  });

  testWidgets('a moment before the dive began sits at its start', (
    tester,
  ) async {
    // A photo taken on the surface, just before descending.
    await pump(tester, reporter(moment: -30));
    expect(host.calls, ['show:d1:0']);
  });

  testWidgets('the controller arriving later starts following', (tester) async {
    await pump(tester, reporter());
    playback.value = const Duration(seconds: 3);
    await pump(tester, reporter(video: true));
    expect(host.calls, ['show:d1:600', 'show:d1:603']);
  });

  testWidgets('paging to another item reports the new item', (tester) async {
    await pump(tester, reporter());
    await pump(tester, reporter(diveId: 'd2', moment: 60));
    expect(host.calls.last, 'show:d2:60');
  });

  testWidgets('an item with no dive is reported as such', (tester) async {
    await pump(tester, reporter());
    await pump(tester, reporter(diveId: null, moment: null));
    expect(host.calls.last, 'show:null:null');
  });

  testWidgets('removal ends the moment', (tester) async {
    await pump(tester, reporter());
    await pump(tester, const SizedBox());
    expect(host.calls, ['show:d1:600', 'end']);
  });

  testWidgets('a covered viewer pauses, then reports again when uncovered', (
    tester,
  ) async {
    await pump(tester, reporter(video: true));
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const SizedBox()),
    );
    await tester.pumpAndSettle();
    playback.value = const Duration(seconds: 4);
    expect(host.calls, ['show:d1:600']);

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(host.calls, ['show:d1:600', 'show:d1:604']);
  });

  testWidgets('removed from under another page, it ends without restoring', (
    tester,
  ) async {
    await pump(tester, reporter());
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const SizedBox()),
    );
    await tester.pumpAndSettle();
    await pump(tester, const SizedBox());
    await tester.pumpAndSettle();
    expect(host.calls.last, 'end:norestore');
  });

  testWidgets('nothing is reported where pop-outs are unavailable', (
    tester,
  ) async {
    await pump(tester, reporter(video: true), available: false);
    playback.value = const Duration(seconds: 4);
    await pump(tester, const SizedBox(), available: false);
    expect(host.calls, isEmpty);
  });
}
