import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/app/app_exit_guard.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/pop_out/domain/pop_out_frame.dart';
import 'package:submersion/features/pop_out/domain/pop_out_messages.dart';
import 'package:submersion/features/pop_out/presentation/providers/pop_out_host.dart';
import 'package:submersion/features/pop_out/presentation/providers/pop_out_providers.dart';
import 'package:submersion/features/pop_out/presentation/widgets/pop_out_media_reporter.dart';
import 'package:submersion/features/pop_out/presentation/widgets/shown_dive_reporter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/fake_pop_out_windows.dart';

/// The media viewer's reporter with the real host, beside the other pages
/// that tell the pop-out what the main window shows (issue #5339).
void main() {
  late FakePopOutWindows windows;
  late ProviderContainer container;
  final navigator = GlobalKey<NavigatorState>();

  Widget viewer(String diveId, int moment, {Key? key}) => PopOutMediaReporter(
    key: key,
    diveId: diveId,
    momentSeconds: moment,
    child: const SizedBox(),
  );

  Route<void> page(Widget child) =>
      MaterialPageRoute<void>(builder: (_) => child);

  String? shownDive() => container.read(mainWindowDiveIdProvider);

  /// Opens the pop-out with the main window on dive `x`.
  Future<void> start(
    WidgetTester tester, {
    Widget home = const SizedBox(),
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    windows = FakePopOutWindows();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          popOutAvailableProvider.overrideWithValue(true),
          appExitGuardProvider.overrideWithValue(
            AppExitGuard(
              retryExit: () async {},
              preventWindowClose: (_) async {},
              holdForOtherWindows: (_) async {},
            ),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
          popOutWindowsProvider.overrideWithValue(windows),
          mainWindowFrameProvider.overrideWithValue(
            () async => const PopOutFrame(x: 0, y: 0, width: 1, height: 1),
          ),
          popOutAppLockedProvider.overrideWithValue(false),
          popOutPrefsTriggerProvider.overrideWithValue(null),
          popOutLivePrefsProvider.overrideWithValue(const {}),
        ],
        child: MaterialApp(navigatorKey: navigator, home: home),
      ),
    );
    container = ProviderScope.containerOf(navigator.currentContext!);
    container.listen(popOutHostNotifierProvider, (_, _) {});
    container.read(mainWindowDiveIdProvider.notifier).state = 'x';
    await container.read(popOutHostNotifierProvider.notifier).openOrFocus();
    await tester.pumpAndSettle();
    windows.channel.sent.clear();
  }

  CursorMessage? lastCursor() {
    final cursors = windows.channel.sentOf<CursorMessage>();
    return cursors.isEmpty ? null : cursors.last;
  }

  testWidgets('closing the viewer puts the earlier dive back', (tester) async {
    await start(tester);
    navigator.currentState!.push(page(viewer('y', 600)));
    await tester.pumpAndSettle();
    expect(shownDive(), 'y');
    expect(lastCursor(), const CursorMessage('y', 600));

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(shownDive(), 'x');
    expect(lastCursor(), const CursorMessage('y', null));
  });

  testWidgets("going to the item's dive keeps the pop-out on that dive", (
    tester,
  ) async {
    await start(tester);
    navigator.currentState!.push(page(viewer('y', 600)));
    await tester.pumpAndSettle();
    navigator.currentState!.push(
      page(const ShownDiveReporter(diveId: 'y', child: SizedBox())),
    );
    await tester.pumpAndSettle();
    expect(shownDive(), 'y');
    expect(windows.channel.sentOf<ShowDiveMessage>().last.diveId, 'y');

    // Back to the viewer, then closed: the earlier dive comes back.
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(shownDive(), 'x');
  });

  testWidgets(
    'a viewer removed from under a dive page leaves that dive shown',
    (tester) async {
      await start(tester);
      final viewerRoute = page(viewer('y', 600));
      navigator.currentState!.push(viewerRoute);
      await tester.pumpAndSettle();
      navigator.currentState!.push(
        page(const ShownDiveReporter(diveId: 'z', child: SizedBox())),
      );
      await tester.pumpAndSettle();
      navigator.currentState!.removeRoute(viewerRoute);
      await tester.pumpAndSettle();
      expect(shownDive(), 'z');
    },
  );

  testWidgets('a viewer opened over a viewer, and closed again', (
    tester,
  ) async {
    await start(tester);
    navigator.currentState!.push(page(viewer('y', 600)));
    await tester.pumpAndSettle();
    navigator.currentState!.push(page(viewer('z', 60)));
    await tester.pumpAndSettle();
    expect(shownDive(), 'z');
    expect(lastCursor(), const CursorMessage('z', 60));

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(shownDive(), 'y');
    expect(lastCursor(), const CursorMessage('y', 600));

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(shownDive(), 'x');
  });

  testWidgets('a sheet over the viewer leaves the pop-out where it is', (
    tester,
  ) async {
    await start(tester);
    navigator.currentState!.push(page(viewer('y', 600)));
    await tester.pumpAndSettle();
    windows.channel.sent.clear();

    showModalBottomSheet<void>(
      context: navigator.currentContext!,
      builder: (_) => const SizedBox(height: 40),
    );
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(shownDive(), 'y');
    expect(windows.channel.sentOf<ShowDiveMessage>(), isEmpty);
    expect(windows.channel.sentOf<CursorMessage>(), isEmpty);
  });

  testWidgets('a reporter rebuilt in its place keeps the moment', (
    tester,
  ) async {
    final wrapped = ValueNotifier(false);
    addTearDown(wrapped.dispose);
    await start(tester);
    navigator.currentState!.push(
      page(
        ValueListenableBuilder<bool>(
          valueListenable: wrapped,
          builder: (_, wrap, _) => wrap
              ? Padding(padding: EdgeInsets.zero, child: viewer('y', 600))
              : viewer('y', 600),
        ),
      ),
    );
    await tester.pumpAndSettle();
    wrapped.value = true;
    await tester.pumpAndSettle();
    expect(shownDive(), 'y');
    expect(lastCursor(), const CursorMessage('y', 600));
  });

  testWidgets('a scope torn down under an open viewer ends quietly', (
    tester,
  ) async {
    await start(tester);
    navigator.currentState!.push(page(viewer('y', 600)));
    await tester.pumpAndSettle();
    expect(shownDive(), 'y');

    // A soft restart drops the whole scope, host and viewer together; the
    // viewer's deferred end then finds the host gone.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
