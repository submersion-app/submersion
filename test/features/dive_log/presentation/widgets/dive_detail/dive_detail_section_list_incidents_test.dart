import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_layout.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/safety/presentation/providers/incident_providers.dart';
import 'package:submersion/features/safety/presentation/widgets/dive_incidents_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/private_content_scope.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../../../../helpers/mock_providers.dart';
import '../../../../../helpers/test_database.dart';
import 'dive_detail_section_list_harness.dart';

class _Settings extends StateNotifier<AppSettings> implements SettingsNotifier {
  _Settings(super.initial);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The dive page draws the Near-misses card once the section is on, but not
/// for a dive that is still being created.
void main() {
  final dive = createTestDiveWithBottomTime();

  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  Widget harness({
    RecordEditController<Dive>? controller,
    bool capturing = false,
    DiveDetailLayout layout = DiveDetailLayout.detailed,
  }) {
    final list = PrivateContentScope(
      hidden: capturing,
      child: sectionListFor(dive),
    );
    return ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => _Settings(
            AppSettings(
              diveDetailLayout: layout,
              diveDetailSections: [
                for (final id in DiveDetailSectionId.values)
                  DiveDetailSectionConfig(
                    id: id,
                    visible: id == DiveDetailSectionId.incidents,
                  ),
              ],
            ),
          ),
        ),
        incidentsForDiveProvider(
          dive.id,
        ).overrideWith((ref) => Future.value(const [])),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: controller == null
                ? list
                : RecordEditScope<Dive>(controller: controller, child: list),
          ),
        ),
      ),
    );
  }

  testWidgets('a stored dive shows the card once the section is on', (
    tester,
  ) async {
    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    expect(find.byType(DiveIncidentsSection), findsOneWidget);
    expect(find.text('No near-misses linked to this dive.'), findsOneWidget);
  });

  testWidgets('a stored dive unlocked for editing keeps the card and its '
      'add button', (tester) async {
    final controller = RecordEditController<Dive>(onSave: (_) async {});
    addTearDown(controller.dispose);
    controller.unlock(dive);

    await tester.pumpWidget(harness(controller: controller));
    await tester.pumpAndSettle();

    expect(find.byType(DiveIncidentsSection), findsOneWidget);
    expect(find.byKey(const ValueKey('diveIncidents_add')), findsOneWidget);
  });

  testWidgets('a dive being created has no card to log a report against', (
    tester,
  ) async {
    final controller = RecordEditController<Dive>(
      onSave: (_) async {},
      creating: true,
    );
    addTearDown(controller.dispose);
    controller.unlock(dive);

    await tester.pumpWidget(harness(controller: controller));
    await tester.pumpAndSettle();

    expect(find.byType(DiveIncidentsSection), findsNothing);
    expect(find.byKey(const ValueKey('diveIncidents_add')), findsNothing);
  });

  // Reports never leave the device, so a page saved or shared as an image
  // has no Near-misses card, nor a folded row naming it.
  for (final layout in DiveDetailLayout.values) {
    testWidgets('a page being captured leaves the section out '
        '(${layout.name} layout)', (tester) async {
      await tester.pumpWidget(harness(capturing: true, layout: layout));
      await tester.pumpAndSettle();

      expect(find.byType(DiveIncidentsSection), findsNothing);
      expect(find.text('Near-misses'), findsNothing);
    });
  }
}
