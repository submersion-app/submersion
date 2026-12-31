import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_review_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_batch_app_notices.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// What the app root tells about a run over many dives (issue #5127),
/// whatever screen is up.
void main() {
  late GlobalKey<ScaffoldMessengerState> messenger;
  late SpeciesBatchAppNotices notices;
  late int reviewed;

  Future<void> pump(
    WidgetTester tester, {
    int? resumed,
    Object? resumeFailure,
    int toReview = 0,
  }) async {
    messenger = GlobalKey<ScaffoldMessengerState>();
    reviewed = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          speciesBatchResumerProvider.overrideWithValue(() async {
            if (resumeFailure != null) throw resumeFailure;
            return resumed;
          }),
          speciesReviewCountProvider.overrideWith((ref, _) async => toReview),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          scaffoldMessengerKey: messenger,
          home: Consumer(
            builder: (context, ref, _) {
              notices = SpeciesBatchAppNotices(
                ref: ref,
                messenger: messenger,
                openReview: () => reviewed++,
              );
              return const Scaffold();
            },
          ),
        ),
      ),
    );
  }

  const running = SpeciesBatchRunState(diveCount: 3, itemsPlanned: 9);

  testWidgets('a run carried on at the start says so', (tester) async {
    await pump(tester, resumed: 3);

    await notices.resume();
    await tester.pump();

    expect(find.textContaining('Carrying on the search'), findsOneWidget);
    expect(find.textContaining('3 dives'), findsOneWidget);
  });

  testWidgets('nothing carried on says nothing', (tester) async {
    await pump(tester);

    await notices.resume();
    await tester.pump();

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a resume that fails says nothing', (tester) async {
    await pump(tester, resumeFailure: StateError('no logbook'));

    await notices.resume();
    await tester.pump();

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('the end of a run is told, with Review to open', (tester) async {
    await pump(tester, toReview: 2);

    await notices.onChanged(
      running,
      running.copyWith(phase: SpeciesBatchPhase.finished),
    );
    await tester.pump();

    // Shown once it has slid in.
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.tap(find.byType(SnackBarAction));
    await tester.pump();
    expect(reviewed, 1);
  });

  testWidgets('a run still going tells nothing', (tester) async {
    await pump(tester);

    await notices.onChanged(null, running);
    await tester.pump();

    expect(find.byType(SnackBar), findsNothing);
  });
}
