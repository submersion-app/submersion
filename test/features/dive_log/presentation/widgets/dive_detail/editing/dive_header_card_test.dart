import 'dart:async';

import 'package:flutter/material.dart' hide Visibility;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/location_service_provider.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_details_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_card_editor.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_time_rows.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_fields.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_mode_label.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_site_row.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_area_anchor_repository.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/models/site_area_anchor.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_picker/site_picker_sheet.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/services/photo_gps_point_selector.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../../../../../helpers/counting_location_service.dart';
import '../../../../../../helpers/fake_site_catalogue.dart';
import '../../../../../../helpers/mock_providers.dart';
import '../../../../../../helpers/test_database.dart';

/// The header block's editor: its rows, the number rows' rule that the
/// number on show stands for the stored value, the linked times, the
/// profile suggestions and the planned switch (issue #4527, plan 4).
void main() {
  const imperial = AppSettings(
    depthUnit: DepthUnit.feet,
    temperatureUnit: TemperatureUnit.fahrenheit,
  );
  final entry = DateTime.utc(2026, 3, 9, 9, 42, 27);
  final exit = DateTime.utc(2026, 3, 9, 10, 34, 51);
  const reef = DiveSite(id: 'reef', name: 'Blue Corner', country: 'Palau');
  final full = Dive(
    id: 'dive',
    dateTime: entry,
    entryTime: entry,
    exitTime: exit,
    runtime: const Duration(minutes: 52, seconds: 24),
    bottomTime: const Duration(minutes: 41, seconds: 10),
    diveNumber: 214,
    name: 'Morning drift',
    site: reef,
    maxDepth: 12.41,
    avgDepth: 8.37,
    waterTemp: 27.4,
    rating: 4,
  );

  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<RecordEditController<Dive>> pumpEditor(
    WidgetTester tester,
    Dive dive, {
    AppSettings settings = const AppSettings(),
    Future<List<DiveDataSource>> Function()? sources,
    SiteAreaAnchorRepository? anchors,
    List<Override> extra = const [],
  }) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = RecordEditController<Dive>(onSave: (_) async {})
      ..unlock(dive)
      ..openCard(diveHeaderCardId);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(
            settingsNotifier: MockSettingsNotifier(settings),
          ),
          if (sources != null)
            diveDataSourcesProvider(dive.id).overrideWith((ref) => sources()),
          if (anchors != null)
            siteAreaAnchorRepositoryProvider.overrideWithValue(anchors),
          ...extra,
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: RecordEditScope<Dive>(
                controller: controller,
                child: Column(
                  children: [
                    DiveHeaderCardEditor(session: controller.session!),
                    const TextField(key: ValueKey('elsewhere')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(Scaffold)));

  double top(WidgetTester tester, Finder finder) =>
      tester.getTopLeft(finder.first).dy;

  /// Opens the resting row showing [resting] and types [steps], one
  /// growing prefix at a time.
  Future<void> type(
    WidgetTester tester,
    String resting,
    List<String> steps,
  ) async {
    await tester.tap(find.text(resting));
    await tester.pump();
    for (final text in steps) {
      await tester.enterText(find.byType(TextFormField).first, text);
      await tester.pump();
    }
  }

  Future<void> tapAway(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('elsewhere')));
    await tester.pump();
  }

  Dive working(RecordEditController<Dive> c) => c.session!.working;

  testWidgets('the unlocked header offers the cover controls (issue #2023)', (
    tester,
  ) async {
    await pumpEditor(tester, Dive(id: 'd1', dateTime: DateTime.utc(2026, 5)));
    final l10n = l10nOf(tester);
    // No photos to choose from: nothing to offer.
    expect(find.text(l10n.media_cover_choose), findsNothing);
    expect(find.text(l10n.media_cover_remove), findsNothing);

    await pumpEditor(
      tester,
      Dive(id: 'd1', dateTime: DateTime.utc(2026, 5), coverMediaId: 'm1'),
    );
    // A cover held: it can be removed, or another chosen.
    expect(find.text(l10n.media_cover_remove), findsOneWidget);
    expect(find.text(l10n.media_cover_choose), findsOneWidget);
  });

  testWidgets('rows show in the order of the hero', (tester) async {
    await pumpEditor(tester, full);
    final l = l10nOf(tester);

    final order = [
      top(tester, find.text(l.diveLog_edit_label_diveNumber)),
      top(tester, find.text(l.diveLog_edit_label_diveName)),
      top(tester, find.byType(DiveSiteRow)),
      top(tester, find.text(l.diveLog_edit_row_entry)),
      top(tester, find.text(l.diveLog_edit_row_exit)),
      top(tester, find.text(l.diveLog_edit_section_rating)),
      top(tester, find.text(l.diveLog_diveMode_title)),
      top(tester, find.text(l.diveLog_edit_label_maxDepth)),
      top(tester, find.text(l.diveLog_edit_label_avgDepth)),
      top(tester, find.text(l.diveLog_edit_label_runtime)),
      top(tester, find.text(l.diveLog_edit_label_bottomTime)),
      top(tester, find.text(l.diveLog_edit_label_waterTemp)),
      top(tester, find.text(l.diveLog_bulkEdit_fieldFavorite)),
      top(tester, find.text(l.diveLog_edit_planned_switch)),
    ];
    expect(order, orderedEquals([...order]..sort()));
    expect(order.toSet(), hasLength(order.length));
  });

  // The open card stands in for the hero, so it keeps the dive mode, but
  // as a row that goes where the mode is changed rather than one that
  // looks editable and does nothing (issue #5577).
  group('dive mode', () {
    FormRow modeRow(WidgetTester tester, AppLocalizations l) =>
        tester.widget<FormRow>(
          find.ancestor(
            of: find.text(l.diveLog_diveMode_title),
            matching: find.byType(FormRow),
          ),
        );

    testWidgets('reads as a row that can be tapped', (tester) async {
      await pumpEditor(tester, full.copyWith(diveMode: DiveMode.ccr));
      final l = l10nOf(tester);

      expect(find.text(diveModeLabel(l, DiveMode.ccr)), findsOneWidget);
      expect(modeRow(tester, l).onTap, isNotNull);
      expect(
        find.descendant(
          of: find.byWidget(modeRow(tester, l)),
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsOneWidget,
      );
    });

    testWidgets('tapped, opens the cylinders card and asks for it to be '
        'shown', (tester) async {
      final controller = await pumpEditor(tester, full);
      final l = l10nOf(tester);
      expect(controller.openCardIds, isNot(contains(diveTanksCardId)));

      await tester.tap(find.text(l.diveLog_diveMode_title));
      await tester.pump();

      expect(controller.openCardIds, contains(diveTanksCardId));
      expect(controller.revealRequest?.cardId, diveTanksCardId);
      // Going there changes nothing.
      expect(controller.isDirty, isFalse);
    });

    // Brought in from the Add strip and still open: a second tap must still
    // scroll there (PR review).
    testWidgets('tapped with the cylinders card already added, asks again', (
      tester,
    ) async {
      final controller = await pumpEditor(tester, full);
      final l = l10nOf(tester);
      controller.addCard(diveTanksCardId);
      await tester.pump();
      final first = controller.revealRequest!.serial;

      await tester.tap(find.text(l.diveLog_diveMode_title));
      await tester.pump();

      expect(controller.revealRequest?.cardId, diveTanksCardId);
      expect(controller.revealRequest!.serial, greaterThan(first));
    });

    testWidgets('tapped with the cylinders card already open, still asks '
        'for it to be shown', (tester) async {
      final controller = await pumpEditor(tester, full);
      final l = l10nOf(tester);
      controller.openCard(diveTanksCardId);
      await tester.pump();
      expect(controller.revealRequest, isNull);

      await tester.tap(find.text(l.diveLog_diveMode_title));
      await tester.pump();

      expect(controller.revealRequest?.cardId, diveTanksCardId);
    });
  });

  // Edited on the Details card, a card of its own: a copy here was a row
  // that looked editable and did nothing (issue #5577).
  testWidgets('the dive types are not shown', (tester) async {
    await pumpEditor(tester, full.copyWith(diveTypeIds: const ['cave']));
    final l = l10nOf(tester);

    expect(find.text(l.diveLog_edit_label_diveTypes), findsNothing);
  });

  for (final (name, settings) in [
    ('metric', const AppSettings()),
    ('imperial', imperial),
  ]) {
    testWidgets('$name: opening it and touching nothing leaves the sitting '
        'clean', (tester) async {
      final controller = await pumpEditor(tester, full, settings: settings);
      final l = l10nOf(tester);

      for (final label in [
        l.diveLog_edit_label_diveName,
        l.diveLog_edit_label_maxDepth,
        l.diveLog_edit_label_avgDepth,
        l.diveLog_edit_label_runtime,
        l.diveLog_edit_label_bottomTime,
        l.diveLog_edit_label_waterTemp,
      ]) {
        await tester.tap(find.text(label));
        await tester.pump();
        await tapAway(tester);
      }

      expect(controller.isDirty, isFalse);
    });
  }

  testWidgets('imperial: depths that show alike are told apart', (
    tester,
  ) async {
    final controller = await pumpEditor(tester, full, settings: imperial);

    await type(tester, '40.7 ft', ['4', '40', '40.', '40.8']);
    expect(working(controller).maxDepth, closeTo(12.436, 1e-3));

    for (final text in ['40.', '40.7']) {
      await tester.enterText(find.byType(TextFormField).first, text);
      await tester.pump();
    }
    expect(working(controller).maxDepth, 12.41);
    expect(controller.isDirty, isFalse);
  });

  testWidgets('a runtime typed digit by digit moves the exit; typed back, '
      'the exit is back', (tester) async {
    final controller = await pumpEditor(tester, full);

    await type(tester, '52 min', ['6', '60']);
    expect(working(controller).exitTime, entry.add(const Duration(hours: 1)));

    for (final text in ['5', '52']) {
      await tester.enterText(find.byType(TextFormField).first, text);
      await tester.pump();
    }
    expect(working(controller).exitTime, exit);
    expect(controller.isDirty, isFalse);
  });

  // Code review: the open card reads whole minutes as the hero and the
  // form do, so 43 min 40 s is 43 there too, and typing 43 changes nothing.
  testWidgets('times read in whole minutes, as the hero shows them', (
    tester,
  ) async {
    const runtime = Duration(minutes: 43, seconds: 40);
    final controller = await pumpEditor(
      tester,
      full.copyWith(
        runtime: runtime,
        exitTime: entry.add(runtime),
        bottomTime: const Duration(minutes: 41, seconds: 50),
      ),
    );

    expect(find.text('43 min'), findsOneWidget);
    expect(find.text('41 min'), findsOneWidget);

    await type(tester, '43 min', ['4', '43']);
    expect(controller.isDirty, isFalse);
  });

  // Final review, Important 2.
  testWidgets('a runtime emptied with backspace leaves the exit where it was', (
    tester,
  ) async {
    final controller = await pumpEditor(tester, full);

    await type(tester, '52 min', ['5', '']);

    expect(working(controller).runtime, isNull);
    expect(working(controller).exitTime, exit);
  });

  // Final review, Important 3: a plan is usually in the future.
  testWidgets('the entry of a dive dated next month can keep its date', (
    tester,
  ) async {
    final later = DateTime.now().toUtc().add(const Duration(days: 40));
    await pumpEditor(
      tester,
      full.copyWith(
        dateTime: later,
        entryTime: later,
        clearExitTime: true,
        isPlanned: true,
      ),
    );

    final row = tester.widget<DiveTimeRow>(find.byType(DiveTimeRow).first);
    expect(
      row.lastDate.isBefore(DateTime(later.year, later.month, later.day)),
      isFalse,
    );
  });

  group('profile suggestions', () {
    final profiled = full.copyWith(
      clearBottomTime: true,
      profile: [
        for (var s = 0; s <= 3600; s += 60)
          DiveProfilePoint(timestamp: s, depth: s == 0 || s == 3600 ? 0 : 15),
      ],
    );

    testWidgets('bottom time from the profile is offered, not stored', (
      tester,
    ) async {
      final controller = await pumpEditor(tester, profiled);
      final l = l10nOf(tester);

      expect(
        find.byTooltip(l.diveLog_edit_tooltip_calculateFromProfile),
        findsWidgets,
      );
      expect(controller.isDirty, isFalse);
      expect(working(controller).bottomTime, isNull);
    });

    testWidgets('the runtime suggestion moves the exit', (tester) async {
      final controller = await pumpEditor(tester, profiled);
      final l = l10nOf(tester);
      final runtimeRow = find.ancestor(
        of: find.text(l.diveLog_edit_label_runtime),
        matching: find.byType(Row),
      );

      await tester.tap(
        find.descendant(
          of: runtimeRow.first,
          matching: find.byTooltip(l.diveLog_edit_tooltip_calculateFromProfile),
        ),
      );
      await tester.pump();

      expect(working(controller).runtime, const Duration(hours: 1));
      expect(working(controller).exitTime, entry.add(const Duration(hours: 1)));
    });

    testWidgets('a dive with no profile is offered none', (tester) async {
      await pumpEditor(tester, full);
      final l = l10nOf(tester);
      expect(
        find.byTooltip(l.diveLog_edit_tooltip_calculateFromProfile),
        findsNothing,
      );
    });
  });

  group('planned', () {
    testWidgets('the number is hidden while planned, and the switch gives '
        'the stored number back', (tester) async {
      final controller = await pumpEditor(tester, full);
      final l = l10nOf(tester);
      final switchRow = find.byKey(const Key('dive_edit_planned_switch'));

      await tester.tap(
        find.descendant(of: switchRow, matching: find.byType(Switch)),
      );
      await tester.pump();
      expect(find.text(l.diveLog_edit_label_diveNumber), findsNothing);
      expect(working(controller).diveNumber, isNull);

      await tester.tap(
        find.descendant(of: switchRow, matching: find.byType(Switch)),
      );
      await tester.pump();
      expect(working(controller).diveNumber, 214);
      expect(controller.isDirty, isFalse);
    });

    // Issue #5166: a plan dated today can be moved to the day it is for.
    testWidgets('a plan dated today can be dated a year ahead', (tester) async {
      final today = DateTime.now().toUtc();
      await pumpEditor(
        tester,
        full.copyWith(
          dateTime: today,
          entryTime: today,
          clearExitTime: true,
          isPlanned: true,
        ),
      );

      final row = tester.widget<DiveTimeRow>(find.byType(DiveTimeRow).first);
      expect(
        row.lastDate.isAfter(DateTime.now().add(const Duration(days: 365))),
        isTrue,
      );
    });

    testWidgets('a logged dive is still dated no later than tomorrow', (
      tester,
    ) async {
      await pumpEditor(tester, full);

      final row = tester.widget<DiveTimeRow>(find.byType(DiveTimeRow).first);
      expect(
        row.lastDate.isAfter(DateTime.now().add(const Duration(days: 2))),
        isFalse,
      );
    });

    testWidgets('turning the switch on lets the entry go further ahead', (
      tester,
    ) async {
      await pumpEditor(tester, full);
      final switchRow = find.byKey(const Key('dive_edit_planned_switch'));

      await tester.tap(
        find.descendant(of: switchRow, matching: find.byType(Switch)),
      );
      await tester.pump();

      final row = tester.widget<DiveTimeRow>(find.byType(DiveTimeRow).first);
      expect(
        row.lastDate.isAfter(DateTime.now().add(const Duration(days: 365))),
        isTrue,
      );
    });

    testWidgets('a plan dated next month cannot be switched to logged', (
      tester,
    ) async {
      final controller = await pumpEditor(tester, full);
      final l = l10nOf(tester);
      final switchRow = find.byKey(const Key('dive_edit_planned_switch'));
      await tester.tap(
        find.descendant(of: switchRow, matching: find.byType(Switch)),
      );
      await tester.pump();

      final ahead = DateTime.now().add(const Duration(days: 40));
      setEntryTime(
        controller.session!,
        DateTime.utc(ahead.year, ahead.month, ahead.day, 9),
      );
      await tester.pump();

      expect(tester.widget<FormRow>(switchRow).enabled, isFalse);
      expect(find.text(l.diveLog_planned_datedAhead), findsOneWidget);
      await tester.tap(
        find.descendant(of: switchRow, matching: find.byType(Switch)),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(working(controller).isPlanned, isTrue);
    });

    // Logged with "Mark as logged", not here. Drawn as a switch that is on
    // and cannot be moved, with the reason in full, not as a row that looks
    // editable and does nothing (issue #5577).
    testWidgets('a stored plan shows a switch that cannot be changed', (
      tester,
    ) async {
      await pumpEditor(tester, full.copyWith(isPlanned: true));
      final l = l10nOf(tester);
      expect(find.byKey(const Key('dive_edit_planned_switch')), findsNothing);

      final planned = tester.widget<Switch>(
        find.descendant(
          of: find.widgetWithText(FormRow, l.diveLog_edit_planned_switch),
          matching: find.byType(Switch),
        ),
      );
      expect(planned.value, isTrue);
      expect(planned.onChanged, isNull);
      expect(find.text(l.diveLog_edit_planned_switchSubtitle), findsOneWidget);
    });

    // PR review: the sources load after the card opens, and a dive whose
    // primary source is not yet known must not offer the switch meanwhile.
    testWidgets('while the dive\'s sources load there is no switch', (
      tester,
    ) async {
      final loading = Completer<List<DiveDataSource>>();
      await pumpEditor(tester, full, sources: () => loading.future);
      expect(find.byKey(const Key('dive_edit_planned_switch')), findsNothing);

      loading.complete(const []);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dive_edit_planned_switch')), findsOneWidget);
    });

    testWidgets('a dive with a primary source has no switch', (tester) async {
      final at = DateTime.utc(2026, 3, 9);
      await pumpEditor(
        tester,
        full,
        sources: () async => [
          DiveDataSource(
            id: 'src',
            diveId: full.id,
            isPrimary: true,
            importedAt: at,
            createdAt: at,
          ),
        ],
      );
      expect(find.byKey(const Key('dive_edit_planned_switch')), findsNothing);
    });

    testWidgets('a draft has no switch', (tester) async {
      await pumpEditor(tester, full.copyWith(isDraft: true));
      expect(find.byKey(const Key('dive_edit_planned_switch')), findsNothing);
    });
  });

  testWidgets('rating: tapping the current star clears it', (tester) async {
    final controller = await pumpEditor(tester, full);

    await tester.tap(find.byIcon(Icons.star).at(3));
    await tester.pump();

    expect(working(controller).rating, isNull);
  });

  testWidgets('favourite toggles', (tester) async {
    final controller = await pumpEditor(tester, full);
    final l = l10nOf(tester);
    final row = find.ancestor(
      of: find.text(l.diveLog_bulkEdit_fieldFavorite),
      matching: find.byType(Row),
    );

    await tester.tap(
      find.descendant(of: row.first, matching: find.byType(Switch)),
    );
    await tester.pump();

    expect(working(controller).isFavorite, isTrue);
  });

  testWidgets('clearing the site takes back what it set', (tester) async {
    final controller = await pumpEditor(tester, full.copyWith(clearSite: true));
    final session = controller.session!;
    readDiveSiteAssigner(tester.element(find.byType(DiveSiteRow)))(
      session,
      const DiveSite(id: 'salt', name: 'Reef', waterType: WaterType.salt),
    );
    await tester.pumpAndSettle();
    // Read through from the site, not set on the dive (issue #5040).
    expect(session.valueOf(diveWaterTypeField), isNull);
    expect(working(controller).effectiveWaterType, WaterType.salt);

    await tester.tap(
      find.descendant(
        of: find.byType(DiveSiteRow),
        matching: find.byTooltip(l10nOf(tester).common_action_remove),
      ),
    );
    await tester.pumpAndSettle();

    expect(working(controller).site, isNull);
    expect(session.valueOf(diveWaterTypeField), isNull);
    expect(working(controller).effectiveWaterType, isNull);
  });

  // PR review: the area lookup runs before the picker opens, so a sitting
  // ended while it answers must open no picker.
  testWidgets('a sitting ended while the area loads opens no picker', (
    tester,
  ) async {
    final area = Completer<SiteAreaAnchor?>();
    final controller = await pumpEditor(
      tester,
      full.copyWith(clearSite: true, diverId: 'diver'),
      anchors: _HeldAnchors(area),
    );

    await tester.tap(find.text(l10nOf(tester).diveLog_edit_row_addSite));
    await tester.pump();
    controller.session!.freeze();
    area.complete(null);
    await tester.pumpAndSettle();

    expect(find.byType(SitePickerSheet), findsNothing);
  });

  group('the picker opens where the dive was (issue #5627)', () {
    const photo = GeoPoint(20.5, -87.25);

    /// What the site picker needs, with the dive's photos placed by
    /// [photos] and a device GPS that counts its asks.
    List<Override> pickerOverrides(
      CountingLocationService gps,
      _PhotoFixes photos,
    ) => [
      mediaRepositoryProvider.overrideWithValue(photos),
      locationServiceProvider.overrideWithValue(gps),
      sitesProvider.overrideWith((ref) async => const []),
      siteCatalogueProvider.overrideWithValue(FakeSiteCatalogue()),
    ];

    SitePickerSheet sheetOf(WidgetTester tester) =>
        tester.widget<SitePickerSheet>(find.byType(SitePickerSheet));

    testWidgets('a dive with no GPS of its own opens at its photos\' '
        'location, not the device\'s', (tester) async {
      final gps = CountingLocationService();
      final photos = _PhotoFixes(() async => photo);
      final dive = full.copyWith(clearSite: true);
      await pumpEditor(tester, dive, extra: pickerOverrides(gps, photos));

      await tester.tap(find.text(l10nOf(tester).diveLog_edit_row_addSite));
      await tester.pumpAndSettle();

      expect(sheetOf(tester).diveLocation, photo);
      expect(gps.asked, 0);
    });

    // Review: the photos count whatever the dive's site suggestion says; a
    // dive with a located site (or a dismissed suggestion) has none.
    testWidgets('a dive with a located site still opens at its photos\' '
        'location', (tester) async {
      final gps = CountingLocationService();
      final photos = _PhotoFixes(() async => photo);
      final dive = full.copyWith(
        site: const DiveSite(
          id: 'wall',
          name: 'North Wall',
          location: GeoPoint(-8.27, 115.59),
        ),
      );
      await pumpEditor(tester, dive, extra: pickerOverrides(gps, photos));

      await tester.tap(find.text('North Wall'));
      await tester.pumpAndSettle();

      expect(sheetOf(tester).diveLocation, photo);
      expect(gps.asked, 0);
    });

    testWidgets('a tap while the photos are looked up waits for them', (
      tester,
    ) async {
      final found = Completer<GeoPoint?>();
      final gps = CountingLocationService();
      final dive = full.copyWith(clearSite: true);
      await pumpEditor(
        tester,
        dive,
        extra: pickerOverrides(gps, _PhotoFixes(() => found.future)),
      );

      await tester.tap(find.text(l10nOf(tester).diveLog_edit_row_addSite));
      await tester.pump();
      expect(find.byType(SitePickerSheet), findsNothing);
      found.complete(photo);
      await tester.pumpAndSettle();

      expect(sheetOf(tester).diveLocation, photo);
      expect(gps.asked, 0);
    });

    // Review: GPS that reaches the dive while the tap waits comes first.
    testWidgets('GPS arriving while the photos are looked up comes first', (
      tester,
    ) async {
      const own = GeoPoint(-8.27, 115.59);
      final found = Completer<GeoPoint?>();
      final gps = CountingLocationService();
      final dive = full.copyWith(clearSite: true);
      final controller = await pumpEditor(
        tester,
        dive,
        extra: pickerOverrides(gps, _PhotoFixes(() => found.future)),
      );

      await tester.tap(find.text(l10nOf(tester).diveLog_edit_row_addSite));
      await tester.pump();
      controller.storedChanged(dive.copyWith(entryLocation: own));
      found.complete(photo);
      await tester.pumpAndSettle();

      expect(sheetOf(tester).diveLocation, own);
    });

    // Review: the lookup runs under the one-sheet guard, so a second tap
    // while it runs does nothing, even once the first sheet has closed.
    testWidgets('a second tap while the photos are looked up does nothing', (
      tester,
    ) async {
      final answers = [Completer<GeoPoint?>(), Completer<GeoPoint?>()];
      var call = 0;
      final photos = _PhotoFixes(() => answers[call++].future);
      final gps = CountingLocationService();
      final dive = full.copyWith(clearSite: true);
      await pumpEditor(tester, dive, extra: pickerOverrides(gps, photos));

      final row = find.text(l10nOf(tester).diveLog_edit_row_addSite);
      await tester.tap(row);
      await tester.pump();
      await tester.tap(row);
      await tester.pump();
      expect(photos.asked, 1);

      answers[0].complete(photo);
      await tester.pumpAndSettle();
      expect(find.byType(SitePickerSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(SitePickerSheet))).pop();
      await tester.pumpAndSettle();
      if (!answers[1].isCompleted) answers[1].complete(photo);
      await tester.pumpAndSettle();

      expect(find.byType(SitePickerSheet), findsNothing);
    });

    testWidgets('a failed lookup still opens the picker', (tester) async {
      final gps = CountingLocationService();
      final photos = _PhotoFixes(() async => throw StateError('no media'));
      final dive = full.copyWith(clearSite: true);
      await pumpEditor(tester, dive, extra: pickerOverrides(gps, photos));

      await tester.tap(find.text(l10nOf(tester).diveLog_edit_row_addSite));
      await tester.pumpAndSettle();

      expect(sheetOf(tester).diveLocation, isNull);
    });

    testWidgets('the dive\'s own GPS comes before its photos\' location', (
      tester,
    ) async {
      const own = GeoPoint(-8.27, 115.59);
      final gps = CountingLocationService();
      final photos = _PhotoFixes(() async => photo);
      final dive = full.copyWith(clearSite: true, entryLocation: own);
      await pumpEditor(tester, dive, extra: pickerOverrides(gps, photos));

      await tester.tap(find.text(l10nOf(tester).diveLog_edit_row_addSite));
      await tester.pumpAndSettle();

      expect(sheetOf(tester).diveLocation, own);
      expect(photos.asked, 0);
      expect(gps.asked, 0);
    });
  });

  testWidgets('the exit row shows the estimate for a dive with no exit', (
    tester,
  ) async {
    final controller = await pumpEditor(
      tester,
      full.copyWith(clearExitTime: true),
    );
    final row = tester.widget<DiveTimeRow>(find.byType(DiveTimeRow).last);
    expect(row.value, isNull);
    expect(row.hint, entry.add(const Duration(minutes: 52, seconds: 24)));
    expect(controller.isDirty, isFalse);
  });

  testWidgets('unreadable text marks the card', (tester) async {
    final controller = await pumpEditor(tester, full);

    await type(tester, '12.4 m', ['1.2.3']);

    expect(controller.invalidCardIds, {diveHeaderCardId});
    expect(controller.isDirty, isFalse);
  });

  testWidgets('a name arriving underneath is followed, and the caret stays '
      'put', (tester) async {
    final controller = await pumpEditor(tester, full);

    await tester.tap(find.text('Morning drift'));
    await tester.pump();
    final field = find.byType(TextFormField).first;
    final editable = tester.widget<EditableText>(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );
    editable.controller.selection = const TextSelection.collapsed(offset: 2);
    controller.storedChanged(full.copyWith(name: 'Evening drift'));
    await tester.pump();

    expect(editable.controller.text, 'Evening drift');
    expect(editable.controller.selection.baseOffset, 2);
  });
}

/// An area lookup that answers when the test says.
class _HeldAnchors extends SiteAreaAnchorRepository {
  _HeldAnchors(this.answer);

  final Completer<SiteAreaAnchor?> answer;

  @override
  Future<SiteAreaAnchor?> forDive({
    required DateTime at,
    String? tripId,
    String? diverId,
    List<String> excludeDiveIds = const [],
  }) => answer.future;
}

/// Photo fixes from [answer], counting the lookups.
class _PhotoFixes extends MediaRepository {
  _PhotoFixes(this.answer);

  final Future<GeoPoint?> Function() answer;
  int asked = 0;

  @override
  Future<Map<String, PhotoGpsPoint>> getBestPhotoGpsForDives(
    List<String> diveIds,
  ) async {
    asked++;
    final point = await answer();
    if (point == null) return const {};
    return {
      for (final id in diveIds)
        id: (mediaId: 'photo', location: point, takenAt: DateTime.utc(2026)),
    };
  }
}
