import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/features/dive_day/presentation/debrief/debrief_store.dart';
import 'package:submersion/features/dive_day/presentation/debrief/dive_debrief_view.dart';
import 'package:submersion/features/dive_day/presentation/debrief/dive_owner_visibility_scales.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_choice_tile.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_tap_guard.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_details_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/services/trip_visibility_scale.dart';
import 'package:submersion/features/trips/presentation/providers/trip_visibility_scale_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../dive_day_test_support.dart';

/// Keeps one dive in memory and applies saves to it, as the real store
/// applies them to the database.
class _Store implements DebriefStore {
  _Store(this.dive);

  Dive? dive;
  final savedCards = <String>[];
  bool fail = false;

  /// Makes every read fail, as a database that cannot be reached would.
  bool failRead = false;

  /// Holds a save open until completed, to act while it runs.
  Completer<void>? gate;

  @override
  Future<Dive?> read(String diveId) async {
    if (failRead) throw StateError('read failed');
    return dive;
  }

  @override
  Future<bool> save(
    String diveId,
    Dive Function(Dive stored) apply,
    String cardId,
  ) async {
    await gate?.future;
    if (fail) throw StateError('write failed');
    final before = dive!;
    final after = apply(before);
    if (identical(after, before)) return false;
    dive = after;
    savedCards.add(cardId);
    return true;
  }
}

class _Debrief {
  _Debrief(this.store);

  final _Store store;
  int closed = 0;
  int rulesCaptured = 0;
  int rulesRun = 0;
}

Future<_Debrief> _pump(
  WidgetTester tester, {
  Dive? dive,
  bool gone = false,
  bool unreadable = false,
  Future<void>? rulesRead,
  Size size = const Size(390, 844),
  double textScale = 1,
  AppSettings? settings,
  String diverId = 'a',
  List<dynamic> overrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final debrief = _Debrief(
    _Store(gone ? null : dive ?? dayDive('d', entry: wall(9), exit: wall(10)))
      ..failRead = unreadable,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await getBaseOverrides(
          settingsNotifier: settings == null
              ? null
              : MockSettingsNotifier(settings),
        ),
        debriefStoreProvider.overrideWithValue(debrief.store),
        debriefRulesCaptureProvider.overrideWithValue((
          context,
          ref,
          diveId,
        ) async {
          debrief.rulesCaptured++;
          // The before check, as slow as the test makes it.
          await rulesRead;
          return () async => debrief.rulesRun++;
        }),
        ...overrides,
      ].cast(),
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DiveDebriefView(diveId: 'd', onClose: () => debrief.closed++),
        ),
      ),
    ),
  );
  // The diver whose settings the page holds; [dayDive] makes dives of 'a'.
  await ProviderScope.containerOf(
    tester.element(find.byType(DiveDebriefView)),
  ).read(currentDiverIdProvider.notifier).setCurrentDiver(diverId);
  await tester.pumpAndSettle();
  return debrief;
}

Finder _tile(String label) => find.widgetWithText(DiveDayChoiceTile, label);

bool _selected(WidgetTester tester, String label) =>
    tester.widget<DiveDayChoiceTile>(_tile(label)).selected;

/// The after-dive debrief (#6052).
void main() {
  testWidgets('tapping Good saves the tropical range and shows the next '
      'question', (tester) async {
    final debrief = await _pump(tester);

    expect(find.text('How was the visibility?'), findsOneWidget);
    expect(find.text('1 of 5'), findsOneWidget);
    for (final band in ['Poor', 'Moderate', 'Good', 'Excellent']) {
      expect(_tile(band), findsOneWidget);
    }

    await tester.tap(_tile('Good'));
    await tester.pumpAndSettle();

    expect(debrief.store.dive!.visibilityMinMeters, 15);
    expect(debrief.store.dive!.visibilityMaxMeters, 30);
    expect(debrief.store.savedCards, [diveVisibilityField.cardId]);
    expect(find.text('How strong was the current?'), findsOneWidget);
    expect(find.text('2 of 5'), findsOneWidget);
  });

  testWidgets('a dive on a trip with the cold water scale saves 6 to 12 m '
      'for Good', (tester) async {
    final debrief = await _pump(
      tester,
      dive: dayDive('d', entry: wall(9), exit: wall(10), tripId: 'trip1'),
      overrides: [
        tripScaleResolutionProvider('trip1').overrideWith(
          (ref) async => (
            scale: VisibilityScale.coldWater,
            preset: VisibilityScalePreset.coldWater,
            source: VisibilityScaleSource.trip,
            tripName: 'Puget Sound',
          ),
        ),
      ],
    );

    await tester.tap(_tile('Good'));
    await tester.pumpAndSettle();

    expect(debrief.store.dive!.visibilityMinMeters, 6);
    expect(debrief.store.dive!.visibilityMaxMeters, 12);
  });

  testWidgets('a dive of another diver saves Good on its owner\'s scale, '
      'not the active diver\'s', (tester) async {
    final debrief = await _pump(
      tester,
      dive: dayDive('d', entry: wall(9), exit: wall(10)).copyWith(diverId: 'b'),
      overrides: [
        diveOwnerVisibilityScalesProvider('b').overrideWith(
          (ref) async =>
              const VisibilityScales.uniform(VisibilityScale.coldWater),
        ),
      ],
    );

    await tester.tap(_tile('Good'));
    await tester.pumpAndSettle();

    expect(debrief.store.dive!.visibilityMinMeters, 6);
    expect(debrief.store.dive!.visibilityMaxMeters, 12);
  });

  testWidgets('a dive of another diver offers no answer until its owner\'s '
      'scale is read', (tester) async {
    final read = Completer<VisibilityScales>();
    addTearDown(() {
      if (!read.isCompleted) {
        read.complete(const VisibilityScales.uniform(VisibilityScale.tropical));
      }
    });
    final debrief = _Debrief(
      _Store(
        dayDive('d', entry: wall(9), exit: wall(10)).copyWith(diverId: 'b'),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(),
          debriefStoreProvider.overrideWithValue(debrief.store),
          debriefRulesCaptureProvider.overrideWithValue(
            (context, ref, diveId) async => () async {},
          ),
          diveOwnerVisibilityScalesProvider(
            'b',
          ).overrideWith((ref) => read.future),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DiveDebriefView(diveId: 'd', onClose: () {}),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('How was the visibility?'), findsOneWidget);
    expect(_tile('Good'), findsNothing);

    read.complete(const VisibilityScales.uniform(VisibilityScale.coldWater));
    await tester.pumpAndSettle();
    expect(_tile('Good'), findsOneWidget);
  });

  testWidgets('captions are in metres for a metric diver', (tester) async {
    await _pump(tester);

    expect(
      find.descendant(of: _tile('Poor'), matching: find.textContaining('5 m')),
      findsOneWidget,
    );
    expect(find.textContaining('ft'), findsNothing);
  });

  testWidgets('captions are in feet for an imperial diver', (tester) async {
    await _pump(tester, settings: const AppSettings(depthUnit: DepthUnit.feet));

    expect(
      find.descendant(of: _tile('Poor'), matching: find.textContaining('ft')),
      findsOneWidget,
    );
  });

  testWidgets('a stored answer shows selected, and tapping it moves on '
      'without a save', (tester) async {
    final stored = dayDive(
      'd',
      entry: wall(9),
      exit: wall(10),
    ).copyWith(visibilityMeters: 18);
    final debrief = await _pump(tester, dive: stored);

    expect(_selected(tester, 'Good'), isTrue);
    expect(_selected(tester, 'Moderate'), isFalse);

    await tester.tap(_tile('Good'));
    await tester.pumpAndSettle();

    expect(debrief.store.savedCards, isEmpty);
    expect(debrief.store.dive!.visibilityMeters, 18);
    expect(find.text('How strong was the current?'), findsOneWidget);
  });

  testWidgets('Skip moves on without a save, Back returns, and Back on the '
      'first question closes', (tester) async {
    final debrief = await _pump(tester);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('How strong was the current?'), findsOneWidget);
    expect(debrief.store.savedCards, isEmpty);

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('How was the visibility?'), findsOneWidget);
    expect(debrief.closed, 0);

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(debrief.closed, 1);
  });

  testWidgets('the questions come in order: current, swell, then rating', (
    tester,
  ) async {
    final debrief = await _pump(tester);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    await tester.tap(_tile('Light'));
    await tester.pumpAndSettle();
    expect(debrief.store.dive!.currentStrength, CurrentStrength.light);

    expect(find.text('How big was the swell?'), findsOneWidget);
    await tester.tap(_tile('Small'));
    await tester.pumpAndSettle();
    expect(debrief.store.dive!.swellMinMeters, 0.1);
    expect(debrief.store.dive!.swellMaxMeters, 0.5);

    expect(find.text('How was the dive?'), findsOneWidget);
    expect(find.text('4 of 5'), findsOneWidget);
  });

  testWidgets('four stars saves a rating of 4', (tester) async {
    final debrief = await _pump(tester);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.bySemanticsLabel('4 stars'));
    await tester.pumpAndSettle();

    expect(debrief.store.dive!.rating, 4);
    expect(debrief.store.savedCards, [diveRatingField.cardId]);
    expect(find.text('Anything to remember?'), findsOneWidget);
  });

  testWidgets('a screen reader can tap a star', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
    }

    expect(
      tester.getSemantics(find.bySemanticsLabel('4 stars')),
      isSemantics(label: '4 stars', isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('Done adds the note to the notes already there, and closes', (
    tester,
  ) async {
    final debrief = await _pump(
      tester,
      dive: dayDive(
        'd',
        entry: wall(9),
        exit: wall(10),
        notes: 'Plan: wall dive',
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
    }
    expect(
      find.text('Added to the notes this dive already has.'),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );

    await tester.enterText(find.byType(TextField), 'Saw a turtle');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(debrief.store.dive!.notes, 'Plan: wall dive\n\nSaw a turtle');
    expect(debrief.closed, 1);
  });

  testWidgets('the note keeps its text as the keyboard comes and goes', (
    tester,
  ) async {
    await _pump(tester);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
    }
    await tester.enterText(find.byType(TextField), 'Saw a turtle');

    // The keyboard takes the lower part of the page, then gives it back.
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await tester.pumpAndSettle();
    expect(find.text('Saw a turtle'), findsOneWidget);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();

    expect(find.text('Saw a turtle'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the note keeps its text when the diver goes Back to an earlier '
      'question and returns', (tester) async {
    final debrief = await _pump(tester);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
    }
    await tester.enterText(find.byType(TextField), 'Saw a turtle');

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('How was the dive?'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(find.text('Anything to remember?'), findsOneWidget);
    expect(find.text('Saw a turtle'), findsOneWidget);

    // Past the tap guard that follows a change of question.
    await tester.pump(kDiveDayTapGuard);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(debrief.store.dive!.notes, 'Saw a turtle');
    expect(debrief.closed, 1);
  });

  testWidgets('a second tap straight after an answer does not answer the '
      'next question, whose tile is in the same place', (tester) async {
    final debrief = await _pump(tester);
    final where = tester.getCenter(_tile('Good'));

    await tester.tapAt(where);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('How strong was the current?'), findsOneWidget);
    await tester.tapAt(where);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(debrief.store.savedCards, [diveVisibilityField.cardId]);
    expect(debrief.store.dive!.currentStrength, isNull);

    // A deliberate tap, once the question has settled, answers as usual.
    await tester.pump(kDiveDayTapGuard);
    await tester.tapAt(where);
    await tester.pumpAndSettle();
    expect(debrief.store.dive!.currentStrength, CurrentStrength.moderate);
  });

  testWidgets('an answer that was saved is not reported as lost when the '
      'dive cannot be read back afterwards', (tester) async {
    final debrief = await _pump(tester);
    // The debrief has opened; from here every read fails, the save does not.
    debrief.store.failRead = true;

    await tester.tap(_tile('Good'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(debrief.store.savedCards, [diveVisibilityField.cardId]);
    expect(find.text('That could not be saved. Try again.'), findsNothing);
    expect(find.text('How strong was the current?'), findsOneWidget);
    expect(debrief.closed, 0);
  });

  testWidgets('a second tap straight after Skip or Back does not move on '
      'twice: both stay in the same place from one question to the next', (
    tester,
  ) async {
    final debrief = await _pump(tester);
    final skip = tester.getCenter(find.text('Skip'));
    final back = tester.getCenter(find.text('Back'));

    await tester.tapAt(skip);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('2 of 5'), findsOneWidget);
    // The wet finger's second registration.
    await tester.tapAt(skip);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('2 of 5'), findsOneWidget);

    // A deliberate tap, once the question has settled, skips as usual.
    await tester.pump(kDiveDayTapGuard);
    await tester.tapAt(skip);
    await tester.pump();
    expect(find.text('3 of 5'), findsOneWidget);

    // Back the same way: from the second question a doubled Back would
    // close the debrief.
    await tester.pump(kDiveDayTapGuard);
    await tester.tapAt(back);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('2 of 5'), findsOneWidget);
    await tester.tapAt(back);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('2 of 5'), findsOneWidget);

    await tester.pump(kDiveDayTapGuard);
    await tester.tapAt(back);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('1 of 5'), findsOneWidget);
    await tester.tapAt(back);
    await tester.pumpAndSettle();
    expect(find.text('1 of 5'), findsOneWidget);
    expect(debrief.closed, 0);
  });

  testWidgets('Skip on the last question closes without a save', (
    tester,
  ) async {
    final debrief = await _pump(tester);
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
    }

    expect(debrief.closed, 1);
    expect(debrief.store.savedCards, isEmpty);
  });

  testWidgets('Close closes it', (tester) async {
    final debrief = await _pump(tester);

    await tester.tap(find.byTooltip('Close debrief'));
    await tester.pumpAndSettle();

    expect(debrief.closed, 1);
  });

  testWidgets('the system back gesture closes it and goes no further', (
    tester,
  ) async {
    final debrief = await _pump(tester);

    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(handled, isTrue);
    expect(debrief.closed, 1);
  });

  testWidgets('the rules run once on close after a save', (tester) async {
    final debrief = await _pump(tester);
    expect(debrief.rulesCaptured, 1);

    await tester.tap(_tile('Good'));
    await tester.pumpAndSettle();
    await tester.tap(_tile('Light'));
    await tester.pumpAndSettle();
    expect(debrief.rulesRun, 0);

    await tester.tap(find.byTooltip('Close debrief'));
    await tester.pumpAndSettle();
    expect(debrief.rulesRun, 1);
    expect(debrief.closed, 1);
  });

  testWidgets('the rules run once when the page takes the debrief down '
      'after a save', (tester) async {
    final debrief = await _pump(tester);

    await tester.tap(_tile('Good'));
    await tester.pumpAndSettle();
    expect(debrief.rulesRun, 0);

    // As a dive entered from the lock screen, or a tap on another page.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    expect(debrief.rulesRun, 1);
    expect(debrief.closed, 0);
  });

  testWidgets('a debrief taken down with nothing saved runs no rules', (
    tester,
  ) async {
    final debrief = await _pump(tester);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    expect(debrief.rulesRun, 0);
  });

  testWidgets('an answer still being saved when the debrief is closed gets '
      'its rules once it lands', (tester) async {
    final debrief = await _pump(tester);
    debrief.store.gate = Completer<void>();

    await tester.tap(_tile('Good'));
    await tester.pump();
    await tester.tap(find.byTooltip('Close debrief'));
    await tester.pump();
    expect(debrief.closed, 1);
    expect(debrief.rulesRun, 0);

    debrief.store.gate!.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(debrief.store.savedCards, hasLength(1));
    expect(debrief.rulesRun, 1);
    expect(debrief.closed, 1);
  });

  testWidgets('an answer is not saved until the rules have read the dive as '
      'it stood', (tester) async {
    final read = Completer<void>();
    final debrief = await _pump(tester, rulesRead: read.future);

    await tester.tap(_tile('Good'));
    await tester.pump();
    expect(debrief.store.savedCards, isEmpty);

    read.complete();
    await tester.pumpAndSettle();

    expect(debrief.store.savedCards, hasLength(1));
    expect(find.text('2 of 5'), findsOneWidget);
  });

  testWidgets('the rules do not run when nothing was saved', (tester) async {
    final debrief = await _pump(tester);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close debrief'));
    await tester.pumpAndSettle();

    expect(debrief.rulesRun, 0);
    expect(debrief.closed, 1);
  });

  testWidgets('a save that throws shows a message and closes', (tester) async {
    final debrief = await _pump(tester);
    debrief.store.fail = true;

    await tester.tap(_tile('Good'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('That could not be saved. Try again.'), findsOneWidget);
    expect(debrief.closed, 1);
  });

  testWidgets('a dive deleted meanwhile says so and closes', (tester) async {
    final debrief = await _pump(tester, gone: true);

    expect(find.text('This dive is no longer in your log.'), findsOneWidget);
    expect(debrief.closed, 1);
  });

  testWidgets('a dive that could not be read is not called gone', (
    tester,
  ) async {
    final debrief = await _pump(tester, unreadable: true);

    expect(tester.takeException(), isNull);
    expect(find.text('This dive is no longer in your log.'), findsNothing);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    expect(debrief.closed, 1);
  });

  testWidgets('Back, Skip and Close stay where they are from one question '
      'to the next, at the bottom and the top', (tester) async {
    await _pump(tester);
    final skip = tester.getCenter(find.text('Skip'));
    final back = tester.getCenter(find.text('Back'));
    final close = tester.getCenter(find.byTooltip('Close debrief'));
    expect(skip.dy, greaterThan(844 * 0.8));
    expect(close.dy, lessThan(844 * 0.2));

    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('Skip')), skip, reason: '${i + 2}');
      expect(tester.getCenter(find.text('Back')), back, reason: '${i + 2}');
      expect(
        tester.getCenter(find.byTooltip('Close debrief')),
        close,
        reason: '${i + 2}',
      );
    }
  });

  for (final (name, size, scale) in [
    ('a small phone', const Size(320, 568), 1.0),
    ('a small phone at text scale 2', const Size(320, 568), 2.0),
    ('a phone on its side', const Size(844, 390), 1.0),
  ]) {
    testWidgets('every question fits $name', (tester) async {
      await _pump(
        tester,
        size: size,
        textScale: scale,
        dive: dayDive(
          'd',
          entry: wall(9),
          exit: wall(10),
          notes: 'Plan: wall dive',
        ),
      );
      for (var i = 0; i < 4; i++) {
        expect(tester.takeException(), isNull, reason: 'question ${i + 1}');
        // On a page too short to hold the question, Back and Skip are
        // further down the same scroll view, built once scrolled to.
        await tester.scrollUntilVisible(
          find.text('Skip'),
          120,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.tap(find.text('Skip'));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull, reason: 'the note');
    });
  }
}
