import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/borrowed_from_field.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Where gear the diver does not own came from (issue #3326): plain text,
/// with their buddies and dive centers suggested.
void main() {
  final t = DateTime(2025);
  final field = find.byKey(const ValueKey('gear-borrowed-from'));

  Future<List<String>> pump(WidgetTester tester, {String value = ''}) async {
    final emitted = <String>[];
    var current = value;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          allBuddiesProvider.overrideWith(
            (ref) async => [
              Buddy(id: 'b1', name: 'Reed', createdAt: t, updatedAt: t),
              Buddy(id: 'b2', name: 'Lars', createdAt: t, updatedAt: t),
            ],
          ),
          allDiveCentersProvider.overrideWith(
            (ref) async => [
              DiveCenter(
                id: 'c1',
                name: 'Reef Divers',
                createdAt: t,
                updatedAt: t,
              ),
            ],
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => BorrowedFromField(
                value: current,
                onChanged: (v) {
                  emitted.add(v);
                  setState(() => current = v);
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return emitted;
  }

  testWidgets('typing suggests buddies and dive centers', (tester) async {
    await pump(tester);
    expect(find.text('From'), findsOneWidget);

    await tester.enterText(field, 'Ree');
    await tester.pumpAndSettle();

    expect(find.text('Reed'), findsOneWidget);
    expect(find.text('Buddy'), findsOneWidget);
    expect(find.text('Reef Divers'), findsOneWidget);
    expect(find.text('Dive center'), findsOneWidget);
    expect(find.text('Lars'), findsNothing);
  });

  testWidgets('picking one reports its name as text', (tester) async {
    final emitted = await pump(tester);

    await tester.enterText(field, 'Ree');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reef Divers'));
    await tester.pumpAndSettle();

    expect(emitted.last, 'Reef Divers');
    // Still a text field to correct, never a link shown as a chip.
    expect(tester.widget<TextField>(field).controller!.text, 'Reef Divers');
  });

  testWidgets('a name nobody has stays as typed', (tester) async {
    final emitted = await pump(tester);

    await tester.enterText(field, 'A stranger');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(emitted.last, 'A stranger');
  });

  testWidgets('Enter picks no suggestion', (tester) async {
    final emitted = await pump(tester);

    await tester.enterText(field, 'Ree');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(emitted.last, 'Ree');
    expect(find.text('Reef Divers'), findsNothing);
  });

  testWidgets('a stored value shows in the field', (tester) async {
    await pump(tester, value: 'Blue Hole Rentals');
    expect(find.text('Blue Hole Rentals'), findsOneWidget);
  });
}
