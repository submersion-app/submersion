import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_avatar.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_logo_field.dart';

import '../../../../helpers/test_app.dart';

/// The edit page's logo control (#4460).
void main() {
  testWidgets('the logo can be reached and opened from the keyboard', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: DiveCenterLogoField(logo: null, onTap: () => taps++),
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(taps, 1);
  });

  testWidgets('a tap opens it too', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: DiveCenterLogoField(logo: null, onTap: () => taps++),
      ),
    );

    await tester.tap(find.bySemanticsLabel('Logo'));
    expect(taps, 1);
  });

  testWidgets('keyboard focus draws a visible ring around the logo', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: DiveCenterLogoField(logo: null, onTap: () {}),
      ),
    );
    Finder ring() => find.byKey(DiveCenterLogoField.focusRingKey);
    BoxDecoration ringDecoration() =>
        tester.widget<DecoratedBox>(ring()).decoration as BoxDecoration;

    expect(ringDecoration().border, isNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();

    expect(ringDecoration().border, isNotNull);
  });

  testWidgets('the crop mask has the proportions the field draws (#5813)', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: DiveCenterLogoField(logo: null, onTap: () {}),
      ),
    );

    final avatar = tester.widget<DiveCenterAvatar>(
      find.byType(DiveCenterAvatar),
    );
    expect(avatar.shape, DiveCenterAvatarShape.roundedSquare);
    // What the crop dialog hides is what the field hides, at any dialog size.
    expect(
      DiveCenterLogoField.cropMask.cornerFraction,
      avatar.cornerRadius / (avatar.radius * 2),
    );
  });
}
