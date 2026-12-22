import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_favorite_button.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/test_app.dart';
import '../../helpers/fake_buddy_list_notifier.dart';

void main() {
  final l = AppLocalizationsEn();

  Future<FakeBuddyListNotifier> pumpStar(
    WidgetTester tester, {
    required bool isFavorite,
    double iconSize = 24,
    Object? error,
  }) async {
    final notifier = FakeBuddyListNotifier()..favoriteError = error;
    await tester.pumpWidget(
      testApp(
        overrides: [buddyListNotifierProvider.overrideWith((ref) => notifier)],
        child: Scaffold(
          body: Center(
            child: BuddyFavoriteButton(
              buddyId: 'buddy-1',
              isFavorite: isFavorite,
              iconSize: iconSize,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return notifier;
  }

  testWidgets('a tap on an outlined star makes the buddy a favourite at once '
      '(issue #5298)', (tester) async {
    final notifier = await pumpStar(tester, isFavorite: false);

    expect(find.byTooltip(l.diveLog_detail_tooltip_addToFavorites), findsOne);
    await tester.tap(find.byIcon(Icons.star_border));
    await tester.pump();

    expect(notifier.favoriteWrites, [('buddy-1', true)]);
  });

  testWidgets('a tap on a filled star takes the favourite away', (
    tester,
  ) async {
    final notifier = await pumpStar(tester, isFavorite: true);

    expect(
      find.byTooltip(l.diveLog_detail_tooltip_removeFromFavorites),
      findsOne,
    );
    await tester.tap(find.byIcon(Icons.star));
    await tester.pump();

    expect(notifier.favoriteWrites, [('buddy-1', false)]);
  });

  testWidgets('a small star keeps a 32 by 32 tap target', (tester) async {
    await pumpStar(tester, isFavorite: false, iconSize: 16);

    final size = tester.getSize(find.byType(IconButton));
    expect(size.width, greaterThanOrEqualTo(32));
    expect(size.height, greaterThanOrEqualTo(32));
  });

  testWidgets('a favourite that fails to save says so', (tester) async {
    await pumpStar(tester, isFavorite: false, error: StateError('disk full'));

    await tester.tap(find.byIcon(Icons.star_border));
    await tester.pump();

    expect(find.text(l.recordEdit_saveFailed), findsOneWidget);
  });

  testWidgets('a second quick tap undoes the first while it is still '
      'saving', (tester) async {
    final gate = Completer<void>();
    final notifier = await pumpStar(tester, isFavorite: false);
    notifier.favoriteGate = gate;

    await tester.tap(find.byIcon(Icons.star_border));
    await tester.pump();
    // The star turns at once, before the write lands.
    expect(find.byIcon(Icons.star), findsOneWidget);
    await tester.tap(find.byIcon(Icons.star));
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    expect(notifier.favoriteWrites, [('buddy-1', true), ('buddy-1', false)]);
    expect(find.byIcon(Icons.star_border), findsOneWidget);
  });
}
