import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/features/media/presentation/widgets/immich_logo.dart';
import 'package:submersion/features/settings/presentation/widgets/accounts/account_group_tile.dart';

void main() {
  test("an Immich account shows Immich's logo", () {
    final mark = accountKindMark(AccountKind.immich);
    expect(mark, isA<ImmichLogo>());
    expect((mark as ImmichLogo).enabled, isTrue);
    expect(
      (accountKindMark(AccountKind.immich, enabled: false) as ImmichLogo)
          .enabled,
      isFalse,
    );
  });

  test('every other kind shows its Material icon', () {
    for (final kind in AccountKind.values) {
      if (kind == AccountKind.immich) continue;
      final mark = accountKindMark(kind);
      expect(mark, isA<Icon>(), reason: kind.name);
      expect((mark as Icon).icon, accountKindIcon(kind), reason: kind.name);
    }
  });

  testWidgets('a disabled logo fades as a disabled icon does', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [ImmichLogo(), ImmichLogo(enabled: false, size: 18)],
        ),
      ),
    );
    expect(find.byType(Opacity), findsOneWidget);
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0.38);
    expect(
      tester.getSize(
        find
            .descendant(
              of: find.byType(Opacity),
              matching: find.byType(SizedBox),
            )
            .first,
      ),
      const Size.square(18),
    );
  });
}
