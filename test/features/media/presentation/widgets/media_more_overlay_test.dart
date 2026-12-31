import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/presentation/widgets/media_more_overlay.dart';

/// The "+N" drawn over the last tile a capped justified preview shows
/// (species photos, the trip Photos card).
void main() {
  Widget host(Widget child, {double width = 120, double height = 90}) =>
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(width: width, height: height, child: child),
          ),
        ),
      );

  testWidgets('shows +count and fires onTap', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      host(
        MediaMoreOverlay(
          count: 7,
          semanticsLabel: '7 more photos',
          onTap: () => taps++,
        ),
      ),
    );

    expect(find.text('+7'), findsOneWidget);
    await tester.tap(find.byType(MediaMoreOverlay));
    expect(taps, 1);
  });

  testWidgets('is one button node with the given label', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        MediaMoreOverlay(
          count: 7,
          semanticsLabel: '7 more photos',
          onTap: () {},
        ),
      ),
    );

    expect(
      tester.getSemantics(find.byType(MediaMoreOverlay)),
      matchesSemantics(
        label: '7 more photos',
        isButton: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('a narrow tile scales the count down rather than wrapping', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const MediaMoreOverlay(count: 123, semanticsLabel: '123 more'),
        width: 24,
        height: 60,
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('+123'), findsOneWidget);
  });
}
