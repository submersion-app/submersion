import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_signature_section.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/features/signatures/presentation/providers/signature_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/fill_last_column.dart';

const _diveId = 'sig-dive';

final _alice = BuddyWithRole(
  buddy: Buddy(
    id: 'b1',
    name: 'Alice',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  ),
  roles: [DiveRole.builtInBuddy()],
);

final _selfSignature = Signature(
  id: 'self',
  diveId: _diveId,
  signerName: 'Marco',
  signedAt: DateTime(2026, 3, 15),
  type: SignatureType.self,
);

/// Bumped to make the buddies read reload, as a dependency changing does.
class _Trigger extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}

final _trigger = NotifierProvider<_Trigger, int>(_Trigger.new);

Future<void> _pump(
  WidgetTester tester, {
  required bool buddies,
  required bool course,
  bool signaturesFail = false,
  bool selfSigned = false,
  bool selfFails = false,
  double? height,
  Future<void> Function()? reloadGate,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800, 2000);
  addTearDown(tester.view.reset);

  final dive = Dive(
    id: _diveId,
    dateTime: DateTime(2026, 3, 15, 10),
    courseIds: course ? const ['c1'] : const [],
  );
  final section = DiveSignaturesSection(dive: dive);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        buddiesForDiveProvider(_diveId).overrideWith((ref) async {
          if (ref.watch(_trigger) > 0) await reloadGate?.call();
          return buddies ? [_alice] : <BuddyWithRole>[];
        }),
        buddySignaturesForDiveProvider(_diveId).overrideWith(
          (ref) async =>
              signaturesFail ? throw StateError('read failed') : <Signature>[],
        ),
        selfSignaturesForDiveProvider(_diveId).overrideWith(
          (ref) async => selfFails
              ? throw StateError('read failed')
              : [if (selfSigned) _selfSignature],
        ),
        currentDiverProvider.overrideWith((ref) async => null),
        signatureForDiveProvider(_diveId).overrideWith((ref) async => null),
        coursesForDiveProvider(_diveId).overrideWith((ref) async => <Course>[]),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                key: const ValueKey('host'),
                width: 400,
                height: height,
                child: section,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Rect _host(WidgetTester tester) =>
    tester.getRect(find.byKey(const ValueKey('host')));

/// The outermost cards the section draws, top to bottom.
List<Rect> _cards(WidgetTester tester) {
  final rects = {
    for (final element in find.byType(Card).evaluate())
      (element.renderObject! as RenderBox).paintBounds.shift(
        (element.renderObject! as RenderBox).localToGlobal(Offset.zero),
      ),
  };
  bool inside(Rect inner, Rect outer) =>
      inner != outer && outer.intersect(inner) == inner;
  return [
    for (final rect in rects)
      if (!rects.any((other) => inside(rect, other))) rect,
  ]..sort((a, b) => a.top.compareTo(b.top));
}

void main() {
  testWidgets('with buddies and no course, one card grows to the height', (
    tester,
  ) async {
    await _pump(tester, buddies: true, course: false, height: 500);

    final cards = _cards(tester);
    expect(cards, hasLength(1));
    expect(cards.single.top, _host(tester).top);
    expect(cards.single.bottom, _host(tester).bottom);
  });

  // The diver can sign a training dive without buddies too (issue #6303).
  testWidgets('with a course and no buddies, the diver shows above the '
      'training signature', (tester) async {
    await _pump(tester, buddies: false, course: true);

    final cards = _cards(tester);
    expect(cards, hasLength(2));
    expect(cards.first.top, _host(tester).top);
    expect(
      cards.last.top - cards.first.bottom,
      greaterThanOrEqualTo(CardSpacing.gap),
    );
    expect(find.text('You'), findsOneWidget);
  });

  testWidgets('a solo dive shows the card once the diver signed it', (
    tester,
  ) async {
    await _pump(tester, buddies: false, course: false, selfSigned: true);
    expect(_cards(tester), hasLength(1));
    expect(find.text('1/1'), findsOneWidget);
  });

  testWidgets('a solo dive the diver has not signed shows none', (
    tester,
  ) async {
    await _pump(tester, buddies: false, course: false);
    expect(_cards(tester), isEmpty);
  });

  testWidgets('when the diver\'s signature fails to load, the training card '
      'stands alone', (tester) async {
    await _pump(tester, buddies: false, course: true, selfFails: true);

    final cards = _cards(tester);
    expect(cards, hasLength(1));
    expect(cards.single.top, _host(tester).top);
  });

  testWidgets('when the buddy signatures fail to load, no gap is left', (
    tester,
  ) async {
    await _pump(tester, buddies: true, course: true, signaturesFail: true);

    final cards = _cards(tester);
    expect(cards, hasLength(1));
    expect(cards.single.top, _host(tester).top);
  });

  // A reload driven by a dependency keeps the last answer: no buddies. Read
  // as "still loading", it would swap the diver's row for the placeholder
  // and back, moving the instructor's card each time.
  testWidgets('a training dive without buddies holds still while they reload', (
    tester,
  ) async {
    final reload = Completer<void>();
    await _pump(
      tester,
      buddies: false,
      course: true,
      reloadGate: () => reload.future,
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DiveSignaturesSection)),
    );

    final before = _cards(tester);
    expect(before, hasLength(2));

    container.read(_trigger.notifier).bump();
    await tester.pump();

    expect(_cards(tester), before);
    expect(find.text('You'), findsOneWidget);

    reload.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('with both, the last card takes the extra height', (
    tester,
  ) async {
    await _pump(tester, buddies: true, course: true, height: 900);

    expect(find.byType(FillLastColumn), findsOneWidget);
    final cards = _cards(tester);
    expect(cards, hasLength(2));
    expect(cards.first.top, _host(tester).top);
    expect(cards.last.bottom, _host(tester).bottom);
  });

  // The card gap every two cards on the page keep (issue #5539).
  testWidgets('at its natural height, both cards stack a card gap apart', (
    tester,
  ) async {
    await _pump(tester, buddies: true, course: true);

    final cards = _cards(tester);
    expect(cards, hasLength(2));
    expect(
      cards.last.top - cards.first.bottom,
      greaterThanOrEqualTo(CardSpacing.gap),
    );
  });
}
