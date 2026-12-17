import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/shared/widgets/private_capture_boundary.dart';
import 'package:submersion/shared/widgets/private_content_scope.dart';

/// Stands in for content that never leaves the device.
class _Private extends StatelessWidget {
  const _Private();

  @override
  Widget build(BuildContext context) => PrivateContentScope.hides(context)
      ? const SizedBox.shrink()
      : const SizedBox(height: 400, child: Text('secret'));
}

void main() {
  final boundary = GlobalKey<PrivateCaptureBoundaryState>();

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PrivateCaptureBoundary(
            key: boundary,
            child: const Column(
              children: [
                SizedBox(height: 1000, child: Text('public')),
                _Private(),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  /// Runs a capture that notes whether the private content was on screen
  /// when the snapshot was taken, pumping the frames it waits for.
  Future<bool?> capture(WidgetTester tester) async {
    bool? secretShown;
    final done = boundary.currentState!.capture((_) async {
      secretShown = find.text('secret').evaluate().isNotEmpty;
      return true;
    });
    await tester.pumpAndSettle();
    expect(await done, isTrue);
    return secretShown;
  }

  testWidgets('the snapshot is taken with private content drawn out', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('secret'), findsOneWidget);

    expect(await capture(tester), isFalse);
  });

  testWidgets('private content is back once the snapshot is taken', (
    tester,
  ) async {
    await pump(tester);

    await capture(tester);

    expect(find.text('secret'), findsOneWidget);
  });

  testWidgets('a capture overlapping another is drawn without the private '
      'content too', (tester) async {
    await pump(tester);
    final state = boundary.currentState!;
    final releaseFirst = Completer<void>();
    bool? secondSawSecret;

    final first = state.capture((_) async {
      await releaseFirst.future;
      return true;
    });
    // The first holds its hidden frame while its snapshot is out.
    await tester.pump();
    final second = state.capture((_) async {
      secondSawSecret = find.text('secret').evaluate().isNotEmpty;
      return true;
    });
    releaseFirst.complete();
    await tester.pumpAndSettle();

    expect(await first, isTrue);
    expect(await second, isTrue);
    expect(secondSawSecret, isFalse);
    // And back once the last of them is done.
    expect(find.text('secret'), findsOneWidget);
  });

  testWidgets('overlapping captures leave the page where it was scrolled', (
    tester,
  ) async {
    await pump(tester);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    final before = position.pixels;
    final state = boundary.currentState!;
    final releaseFirst = Completer<void>();

    final first = state.capture((_) async {
      await releaseFirst.future;
      return true;
    });
    // The page is drawn short now, so the second reads a clamped offset.
    await tester.pump();
    final second = state.capture((_) async => true);
    releaseFirst.complete();
    await tester.pumpAndSettle();
    await first;
    await second;

    expect(position.pixels, before);
  });

  testWidgets('the page is left where the diver had scrolled it', (
    tester,
  ) async {
    await pump(tester);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    final before = position.pixels;

    // Drawn without the private content, the page is shorter than the
    // offset it was scrolled to.
    await capture(tester);

    expect(position.pixels, before);
  });
}
