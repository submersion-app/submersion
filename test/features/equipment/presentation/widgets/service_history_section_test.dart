import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/export/excel/maintenance_excel_export_service.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/services/export/export_service.dart'
    hide ServiceRecord;
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/settings/presentation/providers/export_providers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_service_sitting.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_history_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/detail_row_finders.dart';

void main() {
  final t0 = DateTime(2026, 1, 1);
  const equipmentId = 'e1';

  ServiceKind kind(String id, String name) =>
      ServiceKind(id: id, name: name, createdAt: t0, updatedAt: t0);

  ServiceRecord record({
    required String id,
    String? kindId,
    ServiceCategory type = ServiceCategory.cleaning,
    DateTime? date,
    double? cost,
    String currency = 'EUR',
    String? provider,
    DateTime? nextDue,
    String notes = '',
    int? timeMinutes,
  }) {
    final when = date ?? DateTime(2026, 3, 14);
    return ServiceRecord(
      id: id,
      equipmentId: equipmentId,
      serviceCategory: type,
      serviceKindId: kindId,
      serviceDate: when,
      serviceTimeMinutes: timeMinutes,
      provider: provider,
      cost: cost,
      currency: currency,
      nextServiceDue: nextDue,
      notes: notes,
      createdAt: when,
      updatedAt: when,
    );
  }

  Future<void> pumpSection(
    WidgetTester tester, {
    required List<ServiceRecord> records,
    required List<ServiceKind> kinds,
    Map<String, ServiceKind>? allKinds,
    Locale locale = const Locale('en'),
    Size surface = const Size(600, 1200),
    AsyncValue<List<ServiceRecord>>? recordsState,
    _MockServiceRecordNotifier? notifier,
    _FakeExportService? exportService,
    EditSession<EquipmentItem>? editing,
    EditSession<EquipmentItem>? shown,
    bool settle = true,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = surface;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          serviceKindsProvider.overrideWith((ref) async => kinds),
          allServiceKindsByIdProvider.overrideWith(
            (ref) async => allKinds ?? {for (final k in kinds) k.id: k},
          ),
          serviceRecordNotifierProvider(equipmentId).overrideWith(
            (ref) =>
                notifier ??
                _MockServiceRecordNotifier(records, state: recordsState),
          ),
          equipmentItemProvider(equipmentId).overrideWith(
            (ref) async => const EquipmentItem(
              id: equipmentId,
              name: 'JJ-CCR',
              type: EquipmentType.rebreather,
            ),
          ),
          exportServiceProvider.overrideWithValue(
            exportService ?? _FakeExportService(),
          ),
        ].cast(),
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: ServiceHistorySection(
                equipmentId: equipmentId,
                editing: editing,
                shown: shown,
              ),
            ),
          ),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  testWidgets('names a record on another profile custom kind', (tester) async {
    // Issue #2046: a shared item's record can use its owner's custom kind,
    // which the active diver's scoped kind list leaves out.
    await pumpSection(
      tester,
      records: [record(id: 'r1', kindId: 'owner-kind')],
      kinds: const [],
      allKinds: {'owner-kind': kind('owner-kind', 'Owner clean')},
    );

    expect(find.text('Owner clean'), findsOneWidget);
  });

  testWidgets('row titles with the maintenance task name', (tester) async {
    await pumpSection(
      tester,
      records: [record(id: 'r1', kindId: 'scrubber-repack')],
      kinds: [kind('scrubber-repack', 'Scrubber repack')],
    );

    expect(find.text('Scrubber repack'), findsOneWidget);
  });

  testWidgets('row falls back to the localized type when untagged', (
    tester,
  ) async {
    await pumpSection(
      tester,
      records: [record(id: 'r1', type: ServiceCategory.cleaning)],
      kinds: const [],
      locale: const Locale('de'),
    );

    expect(find.text('Reinigung'), findsOneWidget);
  });

  testWidgets('row renders notes and next due', (tester) async {
    await pumpSection(
      tester,
      records: [
        record(
          id: 'r1',
          kindId: 'scrubber-repack',
          notes: 'Packed 2.4kg',
          nextDue: DateTime(2026, 6, 14),
        ),
      ],
      kinds: [kind('scrubber-repack', 'Scrubber repack')],
    );

    expect(find.textContaining('Packed 2.4kg'), findsOneWidget);
    expect(find.textContaining('Next due'), findsOneWidget);
  });

  testWidgets('a row shows the time of day only when one was stated '
      '(issue #5851)', (tester) async {
    await pumpSection(
      tester,
      records: [
        record(id: 'r1', date: DateTime(2026, 3, 14), timeMinutes: 750),
        record(id: 'r2', date: DateTime(2026, 3, 10, 18, 42, 7, 123)),
      ],
      kinds: const [],
    );

    expect(find.textContaining('12:30'), findsOneWidget);
    expect(find.textContaining('6:42'), findsNothing);
  });

  testWidgets('a long German task name keeps its title width', (tester) async {
    // Regression for the issue #935 class: a text-bearing ListTile.trailing is
    // laid out against the full tile width first, starving the title to near
    // zero. Flutter's guard is assert-only, so a release build renders one
    // glyph per line instead of throwing. find.text + findsOneWidget passes
    // happily in that state, so the assertion must be on rendered width.
    // No cost on the record: this test is about the ListTile title, not the
    // total cost summary, and the summary row is a separate layout concern.
    const longName = 'Sauerstoffsensor ersetzen und kalibrieren';
    await pumpSection(
      tester,
      records: [record(id: 'r1', kindId: 'o2-cell')],
      kinds: [kind('o2-cell', longName)],
      locale: const Locale('de'),
      surface: const Size(360, 800),
    );

    expect(tester.getSize(find.text(longName)).width, greaterThan(150));
  });

  testWidgets('selecting a task narrows the list', (tester) async {
    await pumpSection(
      tester,
      records: [
        record(id: 'r1', kindId: 'disinfect'),
        record(id: 'r2', kindId: 'scrubber-repack'),
      ],
      kinds: [
        kind('disinfect', 'Disinfect'),
        kind('scrubber-repack', 'Scrubber repack'),
      ],
    );

    expect(find.text('Disinfect'), findsOneWidget);
    expect(find.text('Scrubber repack'), findsOneWidget);

    await tester.tap(find.text('All tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disinfect').last);
    await tester.pumpAndSettle();

    expect(find.text('Scrubber repack'), findsNothing);
  });

  testWidgets('a filter matching nothing shows its own empty state', (
    tester,
  ) async {
    await pumpSection(
      tester,
      records: [
        record(id: 'r1', kindId: 'disinfect', date: DateTime(2026, 3, 14)),
        record(
          id: 'r2',
          kindId: 'disinfect',
          type: ServiceCategory.repair,
          date: DateTime(2024, 3, 14),
        ),
      ],
      kinds: [kind('disinfect', 'Disinfect')],
    );

    // Both dimensions exist in the data, but this combination does not: the
    // only 2026 record is a Cleaning, and the only Repair is from 2024.
    await tester.tap(find.text('All years'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2026').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('All types'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Repair').last);
    await tester.pumpAndSettle();

    expect(find.text('No maintenance matches this filter'), findsOneWidget);
    // Distinct from the "nothing logged at all" state.
    expect(find.text('No service records yet'), findsNothing);
  });

  testWidgets('the filter bar is hidden when there is nothing to filter', (
    tester,
  ) async {
    await pumpSection(
      tester,
      records: [record(id: 'r1', kindId: 'disinfect')],
      kinds: [kind('disinfect', 'Disinfect')],
    );

    expect(find.text('All tasks'), findsNothing);
  });

  group('collapsed history', () {
    // Newest first, matching the order the repository already returns
    // records in (see service_record_repository.dart's `_newestFirst`);
    // this section does not re-sort what its provider hands it.
    List<ServiceRecord> sixRecords() => [
      for (var i = 5; i >= 0; i--)
        record(id: 'r$i', kindId: 'disinfect', date: DateTime(2026, 1, i + 1)),
    ];

    testWidgets('only the 5 most recent rows show by default', (tester) async {
      await pumpSection(
        tester,
        records: sixRecords(),
        kinds: [kind('disinfect', 'Disinfect')],
      );

      expect(find.byType(ListTile), findsNWidgets(5));
      // Newest first: the oldest (Jan 1) is the one left collapsed.
      expect(find.textContaining('Jan 1,'), findsNothing);
      expect(find.text('Show 1 more'), findsOneWidget);
    });

    testWidgets('"Show more" reveals every row and turns into "Show fewer"', (
      tester,
    ) async {
      await pumpSection(
        tester,
        records: sixRecords(),
        kinds: [kind('disinfect', 'Disinfect')],
      );

      await tester.tap(find.text('Show 1 more'));
      await tester.pumpAndSettle();

      expect(find.byType(ListTile), findsNWidgets(6));
      expect(find.text('Show fewer'), findsOneWidget);

      await tester.tap(find.text('Show fewer'));
      await tester.pumpAndSettle();

      expect(find.byType(ListTile), findsNWidgets(5));
      expect(find.text('Show 1 more'), findsOneWidget);
    });

    testWidgets('5 or fewer rows show no collapse control', (tester) async {
      await pumpSection(
        tester,
        records: [record(id: 'r1', kindId: 'disinfect')],
        kinds: [kind('disinfect', 'Disinfect')],
      );

      expect(find.textContaining('Show'), findsNothing);
    });

    testWidgets('the collapse applies to the filtered rows, not all of them', (
      tester,
    ) async {
      await pumpSection(
        tester,
        records: [
          ...sixRecords(),
          record(
            id: 'r-other',
            kindId: 'scrubber-repack',
            date: DateTime(2026, 2, 1),
          ),
        ],
        kinds: [
          kind('disinfect', 'Disinfect'),
          kind('scrubber-repack', 'Scrubber repack'),
        ],
      );

      await tester.tap(find.text('All tasks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disinfect').last);
      await tester.pumpAndSettle();

      // Filtered down to the 6 disinfect records: still collapses to 5, not
      // to the unfiltered total of 7.
      expect(find.byType(ListTile), findsNWidgets(5));
      expect(find.text('Show 1 more'), findsOneWidget);
    });
  });

  testWidgets('the item-level export offers share and save', (tester) async {
    await pumpSection(
      tester,
      records: [record(id: 'r1', kindId: 'disinfect')],
      kinds: [kind('disinfect', 'Disinfect')],
    );

    await tester.tap(find.byKey(const Key('service-history-overflow')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export maintenance log'));
    await tester.pumpAndSettle();

    // Both delivery paths are offered; they are a deliberate pair, not a
    // fallback chain.
    expect(find.text('Save to File'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
  });

  group('totals, states and icons', () {
    testWidgets('renders one total row per currency', (tester) async {
      await pumpSection(
        tester,
        records: [
          record(id: 'r1', kindId: 'disinfect', cost: 45, currency: 'EUR'),
          record(id: 'r2', kindId: 'disinfect', cost: 12, currency: 'USD'),
        ],
        kinds: [kind('disinfect', 'Disinfect')],
      );

      // Mixed currencies never sum into one figure, and each total keeps
      // its own currency in the label so two rows whose amounts render with
      // the same symbol (e.g. USD and CAD both show '$') stay distinguishable.
      expect(find.textContaining('45'), findsWidgets);
      expect(find.textContaining('12'), findsWidgets);
      expect(find.text('Total Service Cost (EUR)'), findsOneWidget);
      expect(find.text('Total Service Cost (USD)'), findsOneWidget);
    });

    testWidgets('totals sit beside their labels on one column (#3678)', (
      tester,
    ) async {
      await pumpSection(
        tester,
        records: [
          record(id: 'r1', kindId: 'disinfect', cost: 45, currency: 'EUR'),
          record(id: 'r2', kindId: 'disinfect', cost: 12, currency: 'USD'),
        ],
        kinds: [kind('disinfect', 'Disinfect')],
      );

      final eur = detailValueLeft(tester, 'Total Service Cost (EUR)');
      expect(detailValueLeft(tester, 'Total Service Cost (USD)'), eur);
      expect(
        eur,
        tester.getTopRight(find.text('Total Service Cost (EUR)')).dx + 16,
      );
    });

    testWidgets('a zero total is not shown at all', (tester) async {
      await pumpSection(
        tester,
        records: [record(id: 'r1', kindId: 'disinfect')],
        kinds: [kind('disinfect', 'Disinfect')],
      );

      expect(find.textContaining('Total Service Cost'), findsNothing);
    });

    testWidgets('the total reflects only the filtered rows (#1236)', (
      tester,
    ) async {
      await pumpSection(
        tester,
        records: [
          record(id: 'r1', kindId: 'disinfect', cost: 45, currency: 'EUR'),
          record(
            id: 'r2',
            kindId: 'scrubber-repack',
            cost: 30,
            currency: 'EUR',
          ),
        ],
        kinds: [
          kind('disinfect', 'Disinfect'),
          kind('scrubber-repack', 'Scrubber repack'),
        ],
      );

      // Unfiltered: both records count toward the total. The total row
      // shows a plain number (its currency is already stated in the label),
      // distinct from r1's own row, which still shows the full formatted
      // amount with its currency.
      expect(find.text(formatAmountOnly(75, 'EUR')), findsOneWidget);

      await tester.tap(find.text('All tasks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disinfect').last);
      await tester.pumpAndSettle();

      // Filtered down to r1: the total must shrink with the visible list,
      // not keep counting the hidden scrubber-repack record.
      expect(find.text(formatAmountOnly(45, 'EUR')), findsOneWidget);
      expect(find.text(formatAmountOnly(75, 'EUR')), findsNothing);
    });

    testWidgets('shows a spinner while records load', (tester) async {
      await pumpSection(
        tester,
        records: const [],
        kinds: const [],
        recordsState: const AsyncValue.loading(),
        settle: false,
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('shows the error message when records fail to load', (
      tester,
    ) async {
      await pumpSection(
        tester,
        records: const [],
        kinds: const [],
        recordsState: const AsyncValue.error('boom', StackTrace.empty),
      );

      expect(find.textContaining('boom'), findsOneWidget);
    });

    testWidgets('every service type renders its own avatar icon', (
      tester,
    ) async {
      await pumpSection(
        tester,
        records: [
          for (var i = 0; i < ServiceCategory.values.length; i++)
            record(
              id: 'r$i',
              type: ServiceCategory.values[i],
              date: DateTime(2026, 1, i + 1),
            ),
        ],
        kinds: const [],
      );
      // More records than the collapsed default of 5: expand first so every
      // category's row is actually rendered.
      await tester.tap(find.textContaining('Show'));
      await tester.pumpAndSettle();

      // One avatar per record, and the switch covers every enum value without
      // falling through to a shared default.
      expect(
        find.byType(CircleAvatar),
        findsNWidgets(ServiceCategory.values.length),
      );
    });
  });

  group('record actions', () {
    /// The open Service history card: a sitting holding [records].
    EditSession<EquipmentItem> openCard(List<ServiceRecord> records) {
      final session = EditSession(
        const EquipmentItem(
          id: equipmentId,
          name: 'JJ-CCR',
          type: EquipmentType.rebreather,
        ),
      );
      addTearDown(session.dispose);
      gearItemServiceRecordsList
        ..loadNone(session)
        ..set(session, records);
      return session;
    }

    testWidgets('locked, it offers no Add and a row opens nothing', (
      tester,
    ) async {
      await pumpSection(
        tester,
        records: [record(id: 'r1', kindId: 'disinfect')],
        kinds: [kind('disinfect', 'Disinfect')],
      );

      expect(find.text('Add'), findsNothing);
      await tester.tap(find.text('Disinfect'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Service Record'), findsNothing);
    });

    testWidgets('Add opens the record dialog', (tester) async {
      await pumpSection(
        tester,
        records: const [],
        kinds: [kind('disinfect', 'Disinfect')],
        editing: openCard([record(id: 'r1', kindId: 'disinfect')]),
      );

      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(find.text('Add Service Record'), findsOneWidget);
    });

    group('closed, in the unlocked page (issue #5381)', () {
      testWidgets('offers Add, whose record is held and the card stays '
          'closed', (tester) async {
        final session = openCard([record(id: 'r1', kindId: 'disinfect')]);
        await pumpSection(
          tester,
          records: const [],
          kinds: [kind('disinfect', 'Disinfect')],
          shown: session,
        );

        await tester.tap(find.text('Add'));
        await tester.pumpAndSettle();
        expect(find.text('Add Service Record'), findsOneWidget);
        // A new record needs its service kind.
        await tester.tap(find.byIcon(Icons.build));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Disinfect').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Add').last);
        await tester.tap(find.text('Add').last);
        await tester.pumpAndSettle();

        expect(find.text('Add Service Record'), findsNothing);
        expect(gearItemServiceRecordsList.current(session), hasLength(2));
        // Still the closed card: no row offers edit or delete.
        expect(find.byIcon(Icons.more_vert), findsOneWidget);
      });

      testWidgets('a row still opens nothing', (tester) async {
        await pumpSection(
          tester,
          records: const [],
          kinds: [kind('disinfect', 'Disinfect')],
          shown: openCard([record(id: 'r1', kindId: 'disinfect')]),
        );

        await tester.tap(find.text('Disinfect'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Service Record'), findsNothing);
      });

      testWidgets('offers no Add while the sitting is being saved', (
        tester,
      ) async {
        final session = openCard([record(id: 'r1', kindId: 'disinfect')])
          ..freeze();
        await pumpSection(
          tester,
          records: const [],
          kinds: [kind('disinfect', 'Disinfect')],
          shown: session,
        );

        expect(find.text('Add'), findsNothing);
      });

      testWidgets('offers no Add before the sitting has read the records', (
        tester,
      ) async {
        final session = EditSession(
          const EquipmentItem(
            id: equipmentId,
            name: 'JJ-CCR',
            type: EquipmentType.rebreather,
          ),
        );
        addTearDown(session.dispose);
        await pumpSection(
          tester,
          records: [record(id: 'r1', kindId: 'disinfect')],
          kinds: [kind('disinfect', 'Disinfect')],
          shown: session,
        );

        expect(find.text('Add'), findsNothing);
      });
    });

    testWidgets('tapping a row opens the dialog in edit mode', (tester) async {
      await pumpSection(
        tester,
        records: const [],
        kinds: [kind('disinfect', 'Disinfect')],
        editing: openCard([record(id: 'r1', kindId: 'disinfect')]),
      );

      await tester.tap(find.text('Disinfect'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Service Record'), findsOneWidget);
    });

    testWidgets('the row menu offers edit and delete', (tester) async {
      await pumpSection(
        tester,
        records: const [],
        kinds: [kind('disinfect', 'Disinfect')],
        editing: openCard([record(id: 'r1', kindId: 'disinfect')]),
      );

      await tester.tap(find.byIcon(Icons.more_vert).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Service Record'), findsOneWidget);
    });
  });

  group('filter summary', () {
    testWidgets('an active filter reports the count and can be cleared', (
      tester,
    ) async {
      await pumpSection(
        tester,
        records: [
          record(id: 'r1', kindId: 'disinfect'),
          record(id: 'r2', kindId: 'scrubber-repack'),
        ],
        kinds: [
          kind('disinfect', 'Disinfect'),
          kind('scrubber-repack', 'Scrubber repack'),
        ],
      );

      await tester.tap(find.text('All tasks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disinfect').last);
      await tester.pumpAndSettle();

      expect(find.text('1 of 2 shown'), findsOneWidget);

      await tester.tap(find.text('Clear filter'));
      await tester.pumpAndSettle();

      expect(find.text('Scrubber repack'), findsOneWidget);
      expect(find.text('1 of 2 shown'), findsNothing);
    });

    testWidgets('task options are ordered by name, not by id', (tester) async {
      // Custom kind ids are uuids, so sorting by id puts the dropdown in an
      // order that looks random next to the task names it displays.
      await pumpSection(
        tester,
        records: [
          record(id: 'r1', kindId: 'f4c2-zzz'),
          record(id: 'r2', kindId: '0a11-aaa'),
          record(id: 'r3', kindId: '7b93-mmm'),
        ],
        kinds: [
          kind('f4c2-zzz', 'Anode check'),
          kind('0a11-aaa', 'Scrubber repack'),
          kind('7b93-mmm', 'Disinfect'),
        ],
      );

      await tester.tap(find.text('All tasks'));
      await tester.pumpAndSettle();

      final items = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(Material).last,
              matching: find.byType(Text),
            ),
          )
          .map((t) => t.data)
          .whereType<String>()
          .where((t) => t != 'All tasks')
          .toList();

      expect(
        items,
        containsAllInOrder(['Anode check', 'Disinfect', 'Scrubber repack']),
      );
    });

    testWidgets('untagged records get their own bucket', (tester) async {
      await pumpSection(
        tester,
        records: [
          record(id: 'r1', kindId: 'disinfect'),
          record(id: 'r2'),
          record(id: 'r3', kindId: 'scrubber-repack'),
        ],
        kinds: [
          kind('disinfect', 'Disinfect'),
          kind('scrubber-repack', 'Scrubber repack'),
        ],
      );

      await tester.tap(find.text('All tasks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not tied to a clock').last);
      await tester.pumpAndSettle();

      expect(find.text('1 of 3 shown'), findsOneWidget);
      expect(find.text('Disinfect'), findsNothing);
    });
  });

  group('item-level export', () {
    testWidgets('sharing exports the filtered rows with resolved names', (
      tester,
    ) async {
      final fake = _FakeExportService();
      await pumpSection(
        tester,
        records: [
          record(id: 'r1', kindId: 'disinfect'),
          record(id: 'r2', kindId: 'scrubber-repack'),
        ],
        kinds: [
          kind('disinfect', 'Disinfect'),
          kind('scrubber-repack', 'Scrubber repack'),
        ],
        exportService: fake,
      );

      // Narrow first: the export must follow what is on screen.
      await tester.tap(find.text('All tasks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disinfect').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('service-history-overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export maintenance log'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();

      expect(fake.sharedRows, hasLength(1));
      expect(fake.sharedRows.single.serviceTypeName, 'Disinfect');
      expect(fake.sharedRows.single.equipmentName, 'JJ-CCR');
      expect(fake.savedRows, isEmpty);
    });

    testWidgets('choosing Save to File takes the save path', (tester) async {
      final fake = _FakeExportService();
      await pumpSection(
        tester,
        records: [record(id: 'r1', kindId: 'disinfect')],
        kinds: [kind('disinfect', 'Disinfect')],
        exportService: fake,
      );

      await tester.tap(find.byKey(const Key('service-history-overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export maintenance log'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save to File'));
      await tester.pumpAndSettle();

      expect(fake.savedRows, hasLength(1));
      expect(fake.sharedRows, isEmpty);
    });

    testWidgets('dismissing the destination sheet exports nothing', (
      tester,
    ) async {
      final fake = _FakeExportService();
      await pumpSection(
        tester,
        records: [record(id: 'r1', kindId: 'disinfect')],
        kinds: [kind('disinfect', 'Disinfect')],
        exportService: fake,
      );

      await tester.tap(find.byKey(const Key('service-history-overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export maintenance log'));
      await tester.pumpAndSettle();
      // Tap the barrier to dismiss without choosing.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(fake.sharedRows, isEmpty);
      expect(fake.savedRows, isEmpty);
    });
  });
}

class _MockServiceRecordNotifier
    extends StateNotifier<AsyncValue<List<ServiceRecord>>>
    implements ServiceRecordNotifier {
  _MockServiceRecordNotifier(
    List<ServiceRecord> records, {
    AsyncValue<List<ServiceRecord>>? state,
  }) : super(state ?? AsyncValue.data(records));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Captures the rows handed to the export facade, so the item-level export can
/// be asserted without touching the filesystem or a share sheet.
class _FakeExportService implements ExportService {
  List<MaintenanceLogRow> sharedRows = const [];
  List<MaintenanceLogRow> savedRows = const [];

  @override
  Future<String> exportMaintenanceLog({
    required List<MaintenanceLogRow> rows,
    required DateFormatPreference dateFormat,
  }) async {
    sharedRows = rows;
    return '/tmp/shared.xlsx';
  }

  @override
  Future<String?> saveMaintenanceLogToFile({
    required List<MaintenanceLogRow> rows,
    required DateFormatPreference dateFormat,
  }) async {
    savedRows = rows;
    return '/tmp/saved.xlsx';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
