import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_environment_section.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_section_gates.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/mock_providers.dart';
import '../../../../../helpers/test_database.dart';

/// The dive page's Environment card shows swell with its band (#5197).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  final bare = Dive(id: 'dive', dateTime: DateTime(2024, 6, 1, 10));

  Future<void> pump(WidgetTester tester, Dive dive) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: await getBaseOverrides(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: DiveEnvironmentSection(dive: dive),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a height shows with its band', (tester) async {
    await pump(tester, bare.copyWith(swellHeight: 0.8));
    expect(find.text('0.8m · Medium'), findsOneWidget);
  });

  testWidgets('a band pick shows as its range and band', (tester) async {
    await pump(
      tester,
      bare.copyWith(swellMinMeters: 0.5, swellMaxMeters: 1.25),
    );
    expect(find.text('0.5-1.25 m · Medium'), findsOneWidget);
  });

  test('a band pick alone counts as conditions', () {
    final banded = bare.copyWith(swellMaxMeters: 0.1);
    expect(hasLoggedEnvironmentData(banded), isTrue);
  });
}
