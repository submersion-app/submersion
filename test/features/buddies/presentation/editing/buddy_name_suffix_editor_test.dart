import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_edit_fields.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_header_card_editor.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

Buddy _buddy({String name = 'John Doe', String? suffix, Uint8List? photo}) =>
    Buddy(
      id: 'b1',
      name: name,
      nameSuffix: suffix,
      photo: photo,
      createdAt: DateTime(2020),
      updatedAt: DateTime(2020),
    );

/// The header editor of [buddy] in a sitting.
Future<EditSession<Buddy>> _pumpEditor(WidgetTester tester, Buddy buddy) async {
  tester.view.physicalSize = const Size(700, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final session = EditSession(buddy);
  addTearDown(session.dispose);
  final overrides = await getBaseOverrides();
  await tester.pumpWidget(
    testApp(
      overrides: overrides,
      child: Scaffold(
        body: SingleChildScrollView(
          child: BuddyHeaderCardEditor(session: session),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return session;
}

/// The buddy header editor edits the name suffix and offers to move a
/// trailing bracketed hint out of the name into it (issue #5795).
void main() {
  final l = AppLocalizationsEn();
  final suffixField = find.byKey(const ValueKey('buddy-edit-name-suffix'));
  final moveButton = find.byKey(const ValueKey('buddy-edit-move-to-suffix'));

  testWidgets('typing a suffix sets it, blank sets none', (tester) async {
    final session = await _pumpEditor(tester, _buddy());

    await tester.enterText(suffixField, 'Egypt');
    await tester.pump();
    expect(session.working.nameSuffix, 'Egypt');

    await tester.enterText(suffixField, '   ');
    await tester.pump();
    expect(session.working.nameSuffix, isNull);
  });

  testWidgets('the suffix field shows the stored suffix and a hint', (
    tester,
  ) async {
    await _pumpEditor(tester, _buddy(suffix: 'Egypt'));

    expect(find.text('Egypt'), findsOneWidget);
    expect(find.text(l.buddies_field_nameSuffix), findsOneWidget);
    expect(find.text(l.buddies_field_nameSuffix_hint), findsOneWidget);
  });

  testWidgets('a bracketed name with no suffix offers to move the hint', (
    tester,
  ) async {
    final session = await _pumpEditor(
      tester,
      _buddy(name: 'Test Buddy (Egypt)'),
    );

    expect(find.text(l.buddies_edit_moveToSuffix('Egypt')), findsOneWidget);
    await tester.tap(moveButton);
    await tester.pump();

    expect(session.working.name, 'Test Buddy');
    expect(session.working.nameSuffix, 'Egypt');
    expect(session.working.initials, 'TB');
    expect(moveButton, findsNothing);
  });

  testWidgets('no offer once a suffix exists, or without brackets', (
    tester,
  ) async {
    await _pumpEditor(tester, _buddy(name: 'Test Buddy (Egypt)', suffix: 'X'));
    expect(moveButton, findsNothing);

    await _pumpEditor(tester, _buddy(name: 'Test Buddy'));
    expect(moveButton, findsNothing);

    await _pumpEditor(tester, _buddy(name: '(Egypt)'));
    expect(moveButton, findsNothing);
  });

  testWidgets('the suffix field caps input at 60 characters', (tester) async {
    final session = await _pumpEditor(tester, _buddy());

    await tester.enterText(suffixField, 'x' * 80);
    await tester.pump();

    expect(session.working.nameSuffix, 'x' * 60);
  });
}
