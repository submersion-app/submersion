import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/view_only_refusal_notice.dart';

void main() {
  const message = 'This browser is view only. Nothing was changed.';

  testWidgets('a refused change says so, once for a burst', (tester) async {
    final messenger = GlobalKey<ScaffoldMessengerState>();
    final refusals = StreamController<String>.broadcast();
    var now = DateTime(2026);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        scaffoldMessengerKey: messenger,
        home: const Scaffold(),
      ),
    );
    final notice = ViewOnlyRefusalNotice(
      messenger,
      refusals: refusals.stream,
      now: () => now,
    );
    addTearDown(notice.dispose);
    addTearDown(refusals.close);

    refusals
      ..add('dives')
      ..add('dive_tanks');
    await tester.pumpAndSettle();
    expect(find.text(message), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(message), findsNothing, reason: 'no second one queued');

    now = now.add(const Duration(seconds: 11));
    refusals.add('dives');
    await tester.pumpAndSettle();
    expect(find.text(message), findsOneWidget);
  });
}
