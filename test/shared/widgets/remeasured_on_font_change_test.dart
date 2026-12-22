import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/shared/widgets/remeasured_on_font_change.dart';

import '../../helpers/material_fonts.dart';

/// What the engine sends when a font finishes loading.
Future<void> _fontsChanged(WidgetTester tester) => tester.binding
    .handleSystemMessage(const <String, dynamic>{'type': 'fontsChange'});

void main() {
  // A real font, registered mid-test to stand in for one that arrives after
  // the first frame. The engine cannot unload a font, so the family is named
  // for this file alone and no other test can render with it.
  late ByteData lateFont;
  setUpAll(() async {
    lateFont = await materialFont('Roboto-Regular');
  });

  testWidgets('a font change rebuilds the child from new render objects', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: RemeasuredOnFontChange(child: Text('Diluent')),
      ),
    );
    final before = tester.renderObject(find.text('Diluent'));

    await _fontsChanged(tester);
    await tester.pump();

    expect(tester.renderObject(find.text('Diluent')), isNot(same(before)));
  });

  testWidgets('stops listening once disposed', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: RemeasuredOnFontChange(child: Text('Diluent')),
      ),
    );
    await tester.pumpWidget(const SizedBox());

    // A listener left behind would call setState on a disposed State.
    await _fontsChanged(tester);
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('a two-line chip label fits its chip after a late font '
      '(#5473)', (tester) async {
    // No line heights, so Roboto's lines are taller than the test font's,
    // as a line mixing in a web fallback font is. Styles that do not
    // inherit keep the typography's line heights out.
    const family = 'RemeasuredOnFontChangeLateFont';
    const title = TextStyle(inherit: false, fontFamily: family, fontSize: 14);
    const detail = TextStyle(inherit: false, fontFamily: family, fontSize: 12);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData().copyWith(
          textTheme: const TextTheme(labelLarge: title),
        ),
        home: Scaffold(
          body: Center(
            child: ActionChip(
              avatar: const Icon(Icons.add, size: 16),
              label: const RemeasuredOnFontChange(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('O₂ 3 L'),
                    Text('O₂ • 3 L', style: detail),
                  ],
                ),
              ),
              onPressed: () {},
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);

    await tester.runAsync(
      () => (FontLoader(family)..addFont(Future.value(lateFont))).load(),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
