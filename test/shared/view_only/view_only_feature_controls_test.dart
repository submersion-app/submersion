import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/presentation/providers/document_library_providers.dart';
import 'package:submersion/features/documents/presentation/widgets/document_library_card.dart';
import 'package:submersion/features/insights/domain/logbook_dive_counts.dart';
import 'package:submersion/features/insights/domain/observations/observation_rule_id.dart';
import 'package:submersion/features/insights/presentation/widgets/insights_overview_empty_state.dart';
import 'package:submersion/features/insights/presentation/widgets/muted_observation_kinds_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/weight_planner/presentation/widgets/rig_composer.dart';

import '../../helpers/global_test_defaults.dart';
import '../../helpers/mock_providers.dart';
import '../../helpers/test_app.dart';

/// Controls of one feature each that a view-only browser leaves out (issue
/// #4165). Every one is shown first where the logbook can be changed, so a
/// control that moved away fails here rather than passing unseen.
void main() {
  tearDown(applyGlobalTestDefaults);

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    required bool viewOnly,
    List<dynamic> overrides = const [],
  }) async {
    ViewOnlyMode.instance.debugActive = viewOnly;
    await tester.pumpWidget(
      testApp(locale: const Locale('en'), overrides: overrides, child: child),
    );
    await tester.pumpAndSettle();
  }

  for (final viewOnly in [false, true]) {
    final mode = viewOnly ? 'view only' : 'editable';
    final shown = viewOnly ? findsNothing : findsOneWidget;

    testWidgets('Log your first dive, $mode', (tester) async {
      await pump(
        tester,
        const InsightsOverviewEmptyState(
          counts: LogbookDiveCounts(logged: 0, counted: 0),
          filtered: false,
        ),
        viewOnly: viewOnly,
      );
      expect(find.byIcon(Icons.waves), findsOneWidget);
      expect(find.byType(FilledButton), shown);
    });

    testWidgets('Unmute a kind of observation, $mode', (tester) async {
      final rule = ObservationRuleId.values.first;
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showMutedObservationKinds(context),
            child: const Text('open'),
          ),
        ),
        viewOnly: viewOnly,
        overrides: [
          settingsProvider.overrideWith(
            (ref) => MockSettingsNotifier(
              AppSettings(insightsMutedObservationRules: {rule.dbValue}),
            ),
          ),
        ],
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsOneWidget);
      expect(find.byIcon(Icons.visibility_outlined), shown);
    });

    testWidgets('Save weight to profile, $mode', (tester) async {
      final fields = List.generate(5, (_) => TextEditingController());
      addTearDown(() {
        for (final field in fields) {
          field.dispose();
        }
      });
      await pump(
        tester,
        SingleChildScrollView(
          child: RigComposer(
            gear: const [],
            tanks: const [],
            waterType: WaterType.salt,
            bodyWeightController: fields[0],
            heightCmController: fields[1],
            heightFeetController: fields[2],
            heightInchesController: fields[3],
            bodyFatController: fields[4],
            units: const UnitFormatter(AppSettings()),
            showSaveBodyWeight: true,
            onGearAdded: (_) {},
            onGearSetAdded: (_, _) {},
            onGearRemoved: (_) {},
            onTankAdded: (_) {},
            onTankRemoved: (_) {},
            onTankChanged: (_, _) {},
            onWaterChanged: (_) {},
            onSaveBodyWeight: () {},
            onChanged: () {},
          ),
        ),
        viewOnly: viewOnly,
      );
      expect(find.byType(RigComposer), findsOneWidget);
      expect(find.byIcon(Icons.save_outlined), shown);
    });

    testWidgets('Share a document with its library, $mode', (tester) async {
      await pump(
        tester,
        DocumentLibraryCard(
          document: Document(
            id: 'doc',
            diverId: null,
            sharedLibraryId: 'L',
            owner: const DocumentOwner(DocumentOwnerKind.site, 'site'),
            type: DocumentType.map,
            title: 'Map',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
          onUnshared: (_) {},
        ),
        viewOnly: viewOnly,
        overrides: [
          siteLibraryViewProvider('site').overrideWith(
            (ref) async => const DocumentLibraryView(
              libraryId: 'L',
              libraryName: 'Brest Dive Club',
              canEdit: true,
            ),
          ),
          documentLibraryStateProvider(
            'doc',
          ).overrideWith((ref) => Stream.value(null)),
        ],
      );
      expect(find.textContaining('Brest Dive Club'), findsOneWidget);
      expect(find.byType(SwitchListTile), shown);
    });
  }
}
