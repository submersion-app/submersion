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
