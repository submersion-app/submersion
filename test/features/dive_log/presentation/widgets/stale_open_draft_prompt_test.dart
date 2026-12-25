import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_draft_repository.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_draft_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/stale_open_draft_prompt.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Holds one dive left open.
class _Drafts implements DiveDraftRepository {
  _Drafts(this.open);

  final Dive open;

  @override
  Future<Dive?> openDraftFor(String? diverId) async => open;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A draft left open six hours (issue #637): the app asks whether the diver
/// surfaced, and when, since it never invents an exit time.
void main() {
  final entry = DateTime.utc(2026, 7, 17, 10);
  final open = Dive(
    id: 'draft',
    dateTime: entry,
    entryTime: entry,
    isDraft: true,
  );

  group('isStaleOpenDraft', () {
    test('an open draft becomes stale at six hours', () {
      expect(
        isStaleOpenDraft(
          open,
          entry.add(const Duration(hours: 5, minutes: 59)),
        ),
        isFalse,
      );
      expect(
        isStaleOpenDraft(open, entry.add(const Duration(hours: 6))),
        isTrue,
      );
    });

    test('a closed draft is never stale', () {
      final closed = open.copyWith(
        exitTime: entry.add(const Duration(minutes: 50)),
      );
      expect(
        isStaleOpenDraft(closed, entry.add(const Duration(hours: 9))),
        isFalse,
      );
    });

    test('a logged dive is never stale', () {
      final logged = Dive(id: 'logged', dateTime: entry, entryTime: entry);
      expect(
        isStaleOpenDraft(logged, entry.add(const Duration(hours: 9))),
        isFalse,
      );
    });
  });

  test('each draft is asked about once a session', () {
    final prompter = StaleOpenDraftPrompter();

    expect(prompter.shouldAsk(open), isTrue);
    expect(prompter.shouldAsk(open), isFalse);
    expect(prompter.shouldAsk(open.copyWith(id: 'other')), isTrue);
  });

  testWidgets('the prompt closes the draft at the picked time, an hour after '
      'entry by default', (tester) async {
    DateTime? surfacedAt;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: await getBaseOverrides(),
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showStaleOpenDraftPrompt(
              context,
              open,
              onSurfaced: (at) async => surfacedAt = at,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Did you surface?'), findsOneWidget);

    await tester.tap(find.text('Set surfacing time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(surfacedAt, entry.add(const Duration(hours: 1)));
  });

  for (final viewOnly in [false, true]) {
    testWidgets(
      viewOnly
          ? 'a view-only browser, which could not keep the time, does not ask '
                '(#4165)'
          : 'a launch asks about the dive left open',
      (tester) async {
        ViewOnlyMode.instance.debugActive = viewOnly;
        addTearDown(applyGlobalTestDefaults);
        await tester.pumpWidget(
          testApp(
            locale: const Locale('en'),
            overrides: [
              ...await getBaseOverrides(),
              diveDraftRepositoryProvider.overrideWithValue(_Drafts(open)),
            ],
            child: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () async {
                  await ref
                      .read(currentDiverIdProvider.notifier)
                      .setCurrentDiver('me');
                  if (!context.mounted) return;
                  await StaleOpenDraftPrompter().check(ref, context);
                },
                child: const Text('launch'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('launch'));
        await tester.pumpAndSettle();

        expect(
          find.text('Did you surface?'),
          viewOnly ? findsNothing : findsOneWidget,
        );
      },
    );
  }

  testWidgets('Still in the water leaves the draft open', (tester) async {
    var called = false;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: await getBaseOverrides(),
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showStaleOpenDraftPrompt(
              context,
              open,
              onSurfaced: (_) async => called = true,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Still in the water'));
    await tester.pumpAndSettle();

    expect(called, isFalse);
    expect(find.text('Did you surface?'), findsNothing);
  });

  test('a picked time before the entry means the next day', () {
    expect(
      surfacingTimeFor(
        entry: DateTime.utc(2026, 7, 17, 23, 30),
        hour: 0,
        minute: 40,
      ),
      DateTime.utc(2026, 7, 18, 0, 40),
    );
    expect(
      surfacingTimeFor(entry: entry, hour: 11, minute: 5),
      DateTime.utc(2026, 7, 17, 11, 5),
    );
  });
}
