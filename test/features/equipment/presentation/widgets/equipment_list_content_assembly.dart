part of 'equipment_list_content_test.dart';

/// The Equipment list's assembly view (issue #5071): parts fold under their
/// assembly, folded by default, remembered when opened.
void _assemblyViewTests() {
  group('assembly view (#5071)', () {
    EquipmentItem item(
      String id,
      String name,
      EquipmentType type, {
      String? host,
    }) =>
        EquipmentItem(id: id, name: name, type: type, parentEquipmentId: host);

    final sf2 = item('sf2', 'SF2', EquipmentType.rebreather);
    final cells = [
      for (var i = 1; i <= 3; i++)
        item('c$i', 'Cell $i', EquipmentType.o2Cell, host: 'sf2'),
    ];
    final fins = item('fins', 'Fins', EquipmentType.fins);
    final rig = [sf2, ...cells, fins];

    late MockSettingsNotifier settings;

    Future<void> pumpList(
      WidgetTester tester, {
      List<EquipmentItem>? items,
      List<EquipmentComponent> edges = const [],
      String? saved,
      String? selectedId,
      String? highlightedId,
      EquipmentFilterState? filter,
      EquipmentArrangement? arrangement,
      ListViewMode viewMode = ListViewMode.detailed,
      ValueNotifier<String?>? selected,
      EquipmentArrangement? storedArrangement,
      Future<ComponentsIndex>? index,
      List<Override> extra = const [],
      SelectionController? selection,
      ValueNotifier<String?>? selectedFrom,
    }) async {
      Widget list(String? id) => EquipmentListContent(
        showAppBar: false,
        selectedId: id,
        selectionController: selection,
        onItemSelected: selected == null
            ? null
            : (next) => selected.value = next,
      );
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      settings = MockSettingsNotifier(
        AppSettings(
          listArrangements: ListArrangements(
            equipmentCollapsedGroups: saved,
            equipmentArrangement: storedArrangement == null
                ? null
                : encodeEquipmentArrangement(storedArrangement),
          ),
        ),
      );
      final overrides = await _buildPhoneOverrides(
        items: items ?? rig,
        highlightedEquipmentId: highlightedId,
        arrangement: arrangement,
        filter: filter,
        settings: settings,
        viewMode: viewMode,
      );
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            ...overrides,
            equipmentGroupByLocationProvider.overrideWith((ref) async => false),
            currentEquipmentLocationsProvider.overrideWith(
              (ref) async => const <String, EquipmentLocation>{},
            ),
            equipmentComponentsIndexProvider.overrideWith(
              (ref) => index ?? Future.value(ComponentsIndex.fromRows(edges)),
            ),
            ...extra,
          ],
          // [selectedFrom] stands in for the page around the list, whose
          // selection can change from outside it (a deep link).
          child: selectedFrom == null
              ? list(selectedId)
              : ValueListenableBuilder<String?>(
                  valueListenable: selectedFrom,
                  builder: (_, id, _) => list(id),
                ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// Every item on screen in list order: the cards' own items and the
    /// part rows inside an assembly's card (issue #5869).
    List<String> rowNames(WidgetTester tester) => tester
        .widgetList(
          find.byWidgetPredicate(
            (w) =>
                w is EquipmentListTile ||
                w is CompactEquipmentListTile ||
                w is AssemblyPartRow,
          ),
        )
        .map(
          (w) => switch (w) {
            EquipmentListTile(:final item) ||
            CompactEquipmentListTile(:final item) ||
            AssemblyPartRow(:final item) => item.name,
            _ => throw StateError('unexpected row $w'),
          },
        )
        .toList();

    String? stored() =>
        settings.state.listArrangements.equipmentCollapsedGroups;

    ProviderContainer containerOf(WidgetTester tester) =>
        ProviderScope.containerOf(
          tester.element(find.byType(EquipmentListContent)),
        );

    Future<void> focusList(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        if (FocusManager.instance.primaryFocus?.debugLabel ==
            KeyboardListNavigator.focusDebugLabel) {
          return;
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
    }

    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
    }

    EquipmentComponent edge(String parent, String part) => EquipmentComponent(
      id: '$parent-$part',
      parentEquipmentId: parent,
      componentEquipmentId: part,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    testWidgets('a retired assembly holds no part still in service (#5745)', (
      tester,
    ) async {
      // Tanks taken out of a retired twin set and dived as sidemount.
      const twin = EquipmentItem(
        id: 'twin',
        name: 'Steel twin',
        type: EquipmentType.tank,
        status: EquipmentStatus.retired,
      );
      await pumpList(
        tester,
        items: [
          twin,
          item('left', 'Sidemount left', EquipmentType.tank),
          item('right', 'Sidemount right', EquipmentType.tank),
        ],
        edges: [edge('twin', 'left'), edge('twin', 'right')],
      );
      expect(
        rowNames(tester),
        containsAll(['Steel twin', 'Sidemount left', 'Sidemount right']),
      );
      expect(find.byTooltip('Show parts'), findsNothing);
      expect(find.textContaining('Part of'), findsNothing);
      expect(find.text('2 components'), findsNothing);
    });

    testWidgets('assemblies start folded and their parts leave their type', (
      tester,
    ) async {
      await pumpList(tester);
      expect(rowNames(tester), ['Fins', 'SF2']);
      expect(find.byTooltip('Show parts'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('equipment-type-fold-type:o2Cell')),
        findsNothing,
      );
    });

    testWidgets('the chevron opens an assembly and remembers it', (
      tester,
    ) async {
      final selected = ValueNotifier<String?>(null);
      addTearDown(selected.dispose);
      await pumpList(tester, selected: selected);

      await tester.tap(find.byTooltip('Show parts'));
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Fins', 'SF2', 'Cell 1', 'Cell 2', 'Cell 3']);
      expect(stored(), '["asm:sf2"]');
      expect(find.byTooltip('Hide parts'), findsOneWidget);
      expect(selected.value, isNull);

      await tester.tap(find.text('SF2'));
      await tester.pumpAndSettle();
      expect(selected.value, 'sf2');
    });

    testWidgets('with the switch off the list is flat', (tester) async {
      await pumpList(
        tester,
        arrangement: EquipmentArrangement.defaults.copyWith(nestParts: false),
      );
      expect(rowNames(tester), ['Fins', 'Cell 1', 'Cell 2', 'Cell 3', 'SF2']);
      expect(find.byTooltip('Show parts'), findsNothing);
    });

    testWidgets('table mode never nests', (tester) async {
      await pumpList(tester, viewMode: ListViewMode.table);
      expect(find.text('Cell 1'), findsOneWidget);
      expect(find.byTooltip('Show parts'), findsNothing);
    });

    testWidgets('an inventory with no parts shows no chevrons', (tester) async {
      final plain = [fins, item('mask', 'Mask', EquipmentType.mask)];
      await pumpList(tester, items: plain);
      expect(rowNames(tester), ['Fins', 'Mask']);
      expect(find.byTooltip('Show parts'), findsNothing);
      expect(find.byType(AssemblyRowFrame), findsNothing);
    });

    testWidgets('a filter opens every assembly and saves nothing', (
      tester,
    ) async {
      await pumpList(
        tester,
        filter: const EquipmentFilterState(status: EquipmentStatus.active),
      );
      expect(rowNames(tester), ['Fins', 'SF2', 'Cell 1', 'Cell 2', 'Cell 3']);

      await tester.tap(find.byTooltip('Hide parts'));
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Fins', 'SF2']);
      expect(stored(), isNull);

      containerOf(tester).read(equipmentFilterProvider.notifier).state =
          const EquipmentFilterState();
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Fins', 'SF2']);
    });

    testWidgets('expand and collapse all reach assemblies with no headings', (
      tester,
    ) async {
      await pumpList(
        tester,
        arrangement: EquipmentArrangement.defaults.copyWith(groupByType: false),
      );
      expect(rowNames(tester), ['Fins', 'SF2']);

      await openMenu(tester);
      await tester.tap(find.text('Expand all'));
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Fins', 'SF2', 'Cell 1', 'Cell 2', 'Cell 3']);
      expect(stored(), '["asm:sf2"]');

      await openMenu(tester);
      await tester.tap(find.text('Collapse all'));
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Fins', 'SF2']);
      expect(stored(), '[]');
    });

    testWidgets('opening a part from outside opens its assembly unsaved', (
      tester,
    ) async {
      await pumpList(tester, selectedId: 'c2');
      expect(rowNames(tester), ['Fins', 'SF2', 'Cell 1', 'Cell 2', 'Cell 3']);
      expect(stored(), isNull);
    });

    testWidgets('keyboard: Right opens, Left folds, Left on a part climbs', (
      tester,
    ) async {
      await pumpList(tester, highlightedId: 'sf2');
      await focusList(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Fins', 'SF2', 'Cell 1', 'Cell 2', 'Cell 3']);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(containerOf(tester).read(highlightedEquipmentIdProvider), 'c1');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Fins', 'SF2']);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(rowNames(tester), ['Fins', 'SF2']);
      expect(stored(), '[]');
    });

    testWidgets('a shared part is reached twice and marked twice', (
      tester,
    ) async {
      final regA = item('regA', 'Reg A', EquipmentType.regulator);
      final regB = item('regB', 'Reg B', EquipmentType.regulator);
      final stage = item('s', 'Stage', EquipmentType.secondStage);
      await pumpList(
        tester,
        items: [regA, regB, stage],
        edges: [edge('regA', 's'), edge('regB', 's')],
        saved: '["asm:regA","asm:regB"]',
        highlightedId: 'regA',
      );
      expect(rowNames(tester), ['Reg A', 'Stage', 'Reg B', 'Stage']);
      await focusList(tester);

      final visited = <String?>[];
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        visited.add(containerOf(tester).read(highlightedEquipmentIdProvider));
      }
      expect(visited, ['s', 'regB', 's']);

      final marked = tester
          .widgetList<AssemblyPartRow>(find.byType(AssemblyPartRow))
          .where((t) => t.isSelected)
          .map((t) => t.item.id);
      expect(marked, ['s', 's']);
    });

    group('one card per assembly (#5869)', () {
      Finder cardOf(String name) =>
          find.ancestor(of: find.text(name), matching: find.byType(Card)).first;

      for (final mode in [ListViewMode.detailed, ListViewMode.compact]) {
        testWidgets('${mode.name}: an open assembly holds its parts', (
          tester,
        ) async {
          await pumpList(tester, viewMode: mode, saved: '["asm:sf2"]');
          expect(rowNames(tester), [
            'Fins',
            'SF2',
            'Cell 1',
            'Cell 2',
            'Cell 3',
          ]);
          expect(
            find.descendant(
              of: cardOf('SF2'),
              matching: find.byType(AssemblyPartRow),
            ),
            findsNWidgets(3),
          );
          expect(find.text('3 parts'), findsOneWidget);
          expect(find.byTooltip('Hide parts'), findsOneWidget);
        });

        testWidgets('${mode.name}: a folded card names its parts', (
          tester,
        ) async {
          await pumpList(tester, viewMode: mode);
          expect(rowNames(tester), ['Fins', 'SF2']);
          expect(find.text('Cell 1, Cell 2, Cell 3'), findsOneWidget);
          expect(
            find.descendant(
              of: cardOf('SF2'),
              matching: find.byType(AssemblyFoldStrip),
            ),
            findsOneWidget,
          );
        });

        testWidgets('${mode.name}: other gear keeps the full width', (
          tester,
        ) async {
          await pumpList(tester, viewMode: mode);
          expect(find.byType(AssemblyRowFrame), findsNothing);
          // The list's usual 16 dp card margin, as with no assembly at all.
          expect(tester.getTopLeft(cardOf('Fins')).dx, 16);
          expect(tester.getTopLeft(cardOf('SF2')).dx, 16);
        });
      }

      testWidgets('the strip stands in for the part count chip', (
        tester,
      ) async {
        await pumpList(tester);
        expect(find.text('3 parts'), findsOneWidget);
        expect(find.text('3 components'), findsNothing);
      });

      testWidgets('tapping a part opens that part', (tester) async {
        final selected = ValueNotifier<String?>(null);
        addTearDown(selected.dispose);
        await pumpList(tester, selected: selected, saved: '["asm:sf2"]');
        await tester.tap(find.text('Cell 2'));
        await tester.pumpAndSettle();
        expect(selected.value, 'c2');
      });

      testWidgets('clicking the strip puts the arrow keys on the assembly', (
        tester,
      ) async {
        await pumpList(tester);
        await tester.tap(find.byTooltip('Show parts'));
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(containerOf(tester).read(highlightedEquipmentIdProvider), 'c1');
      });

      testWidgets('identical parts keep their tie-break detail', (
        tester,
      ) async {
        final reg = item('reg', 'Sidemount reg', EquipmentType.regulator);
        const left = EquipmentItem(
          id: 'l',
          name: 'Second stage',
          type: EquipmentType.secondStage,
          serialNumber: 'A1',
        );
        const right = EquipmentItem(
          id: 'r',
          name: 'Second stage',
          type: EquipmentType.secondStage,
          serialNumber: 'B2',
        );
        await pumpList(
          tester,
          items: [reg, left, right],
          edges: [edge('reg', 'l'), edge('reg', 'r')],
          saved: '["asm:reg"]',
        );
        expect(rowNames(tester), [
          'Sidemount reg',
          'Second stage',
          'Second stage',
        ]);
        expect(find.text('S/N A1'), findsOneWidget);
        expect(find.text('S/N B2'), findsOneWidget);
      });

      testWidgets('a sub-assembly folds inside its rig\'s card', (
        tester,
      ) async {
        final ccr = item('ccr', 'JJ-CCR', EquipmentType.rebreather);
        final head = item('head', 'Head', EquipmentType.other);
        final c1 = item('hc1', 'Head cell', EquipmentType.o2Cell, host: 'head');
        await pumpList(
          tester,
          items: [ccr, head, c1],
          edges: [edge('ccr', 'head')],
          saved: '["asm:ccr"]',
        );
        expect(rowNames(tester), ['JJ-CCR', 'Head']);

        // The strip under JJ-CCR hides; the chevron on Head opens it.
        await tester.tap(find.byTooltip('Show parts'));
        await tester.pumpAndSettle();
        expect(rowNames(tester), ['JJ-CCR', 'Head', 'Head cell']);
        expect(
          find.descendant(
            of: cardOf('JJ-CCR'),
            matching: find.byType(AssemblyPartRow),
          ),
          findsNWidgets(2),
        );
      });

      testWidgets('dense mode keeps its tree column', (tester) async {
        await pumpList(tester, viewMode: ListViewMode.dense);
        expect(find.byType(AssemblyRowFrame), findsWidgets);
        expect(find.byType(AssemblyFoldStrip), findsNothing);

        await tester.tap(find.byTooltip('Show parts'));
        await tester.pumpAndSettle();
        expect(stored(), '["asm:sf2"]');
      });

      testWidgets('selection mode ticks an assembly and its parts', (
        tester,
      ) async {
        final selection = SelectionController();
        addTearDown(selection.dispose);
        await pumpList(tester, saved: '["asm:sf2"]', selection: selection);
        selection.enterExplicit();
        await tester.pumpAndSettle();

        // The card's own checkbox, then a part's inside it.
        final boxes = find.descendant(
          of: find
              .ancestor(of: find.text('SF2'), matching: find.byType(Card))
              .first,
          matching: find.byType(Checkbox),
        );
        expect(boxes, findsNWidgets(4));
        await tester.tap(boxes.at(0));
        await tester.pumpAndSettle();
        await tester.tap(boxes.at(2));
        await tester.pumpAndSettle();
        expect(selection.value.checkedIds, {'sf2', 'c2'});
      });
    });

    group('review fixes', () {
      testWidgets('a folded heading counts each due part under it', (
        tester,
      ) async {
        final t0 = DateTime(2026);
        final due = ServiceClockStatus(
          schedule: ServiceSchedule(
            id: 's-c1',
            equipmentId: 'c1',
            serviceKindId: 'cell',
            createdAt: t0,
            updatedAt: t0,
          ),
          kind: ServiceKind(
            id: 'cell',
            name: 'Cell replacement',
            createdAt: t0,
            updatedAt: t0,
          ),
          anchor: t0,
          dueDate: DateTime.now().subtract(const Duration(days: 5)),
          severity: ServiceClockSeverity.overdue,
          now: DateTime.now(),
        );
        // Each due part counts, as in the flat view: two overdue cells are
        // two services, not one rig.
        await pumpList(
          tester,
          saved: '["type:rebreather"]',
          extra: [
            equipmentServiceUrgencyProvider.overrideWith(
              (ref) async => {'c1': due, 'c2': due},
            ),
          ],
        );
        expect(rowNames(tester), ['Fins']);
        expect(find.text('2 service due'), findsOneWidget);
      });

      testWidgets('a heading counts the parts nested under its assemblies', (
        tester,
      ) async {
        // The count agrees with the folded summaries, which count every
        // part: the SF2 and its three cells are four items.
        await pumpList(tester);
        expect(rowNames(tester), ['Fins', 'SF2']);
        expect(find.text('4 items'), findsOneWidget);
        expect(find.text('1 item'), findsOneWidget);
      });

      testWidgets('turning the view on keeps the open part in sight', (
        tester,
      ) async {
        await pumpList(
          tester,
          selectedId: 'c2',
          storedArrangement: EquipmentArrangement.defaults.copyWith(
            nestParts: false,
          ),
        );
        expect(rowNames(tester), contains('Cell 2'));

        settings.state = settings.state.copyWith(
          listArrangements: settings.state.listArrangements.copyWith(
            equipmentArrangement: encodeEquipmentArrangement(
              EquipmentArrangement.defaults,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('Hide parts'), findsOneWidget);
        expect(rowNames(tester), contains('Cell 2'));
        expect(stored(), isNull);
      });

      testWidgets('the open part stays in sight when the index arrives', (
        tester,
      ) async {
        final travel = item('travel', 'Travel reg', EquipmentType.regulator);
        final first = item('fs', 'First stage', EquipmentType.firstStage);
        final index = Completer<ComponentsIndex>();
        await pumpList(
          tester,
          items: [travel, first],
          selectedId: 'fs',
          index: index.future,
        );
        expect(rowNames(tester), contains('First stage'));

        index.complete(ComponentsIndex.fromRows([edge('travel', 'fs')]));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Hide parts'), findsOneWidget);
        expect(rowNames(tester), ['Travel reg', 'First stage']);
      });

      testWidgets('the list scrolls back to the open part when it moves', (
        tester,
      ) async {
        final rigItem = item('rig', 'Rig', EquipmentType.backplate);
        final part = item('part', 'Part', EquipmentType.wing);
        final filler = [
          for (var i = 0; i < 40; i++)
            item(
              'f$i',
              'Fin ${i.toString().padLeft(2, '0')}',
              EquipmentType.fins,
            ),
        ];
        final index = Completer<ComponentsIndex>();
        await pumpList(
          tester,
          items: [rigItem, ...filler, part],
          selectedId: 'part',
          index: index.future,
        );
        expect(find.text('Part').hitTestable(), findsOneWidget);

        index.complete(ComponentsIndex.fromRows([edge('rig', 'part')]));
        await tester.pumpAndSettle();
        expect(find.text('Part').hitTestable(), findsOneWidget);
      });

      testWidgets('a folded heading counts a ticked part nested in it', (
        tester,
      ) async {
        final selection = SelectionController();
        addTearDown(selection.dispose);
        await pumpList(tester, saved: '["asm:sf2"]', selection: selection);
        selection.selectAll(['c1']);
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('equipment-type-fold-type:rebreather')),
        );
        await tester.pumpAndSettle();
        expect(find.text('1 of 4 selected'), findsOneWidget);
      });

      testWidgets('a deep link to a part already in sight opens no other rig', (
        tester,
      ) async {
        final regA = item('regA', 'Reg A', EquipmentType.regulator);
        final regB = item('regB', 'Reg B', EquipmentType.regulator);
        final stage = item('s', 'Stage', EquipmentType.secondStage);
        await pumpList(
          tester,
          items: [regA, regB, stage],
          edges: [edge('regA', 's'), edge('regB', 's')],
          saved: '["asm:regB"]',
          selectedId: 's',
        );
        expect(rowNames(tester), ['Reg A', 'Reg B', 'Stage']);
      });

      testWidgets('an outside selection puts the cursor on the first row', (
        tester,
      ) async {
        final regA = item('regA', 'Reg A', EquipmentType.regulator);
        final regB = item('regB', 'Reg B', EquipmentType.regulator);
        final stage = item('s', 'Stage', EquipmentType.secondStage);
        final selected = ValueNotifier<String?>(null);
        addTearDown(selected.dispose);
        await pumpList(
          tester,
          items: [regA, regB, stage],
          edges: [edge('regA', 's'), edge('regB', 's')],
          saved: '["asm:regA","asm:regB"]',
          selected: selected,
          selectedFrom: selected,
        );
        String? cursor() => tester
            .widget<KeyboardListNavigator>(find.byType(KeyboardListNavigator))
            .currentKey;

        // The diver taps the Stage row under Reg B: the cursor keeps to it.
        await tester.tap(find.text('Stage').last);
        await tester.pumpAndSettle();
        expect(cursor(), isNot('s'));

        // A deep link opens Reg A, then the Stage again.
        selected.value = 'regA';
        await tester.pumpAndSettle();
        selected.value = 's';
        await tester.pumpAndSettle();
        expect(cursor(), 's');
      });

      testWidgets('an assembly opened for a deep link can be folded again', (
        tester,
      ) async {
        await pumpList(tester, selectedId: 'c2');
        expect(rowNames(tester), contains('Cell 2'));

        await tester.tap(find.byTooltip('Hide parts'));
        await tester.pumpAndSettle();
        expect(rowNames(tester), ['Fins', 'SF2']);
        expect(stored(), isNull);
      });

      testWidgets('a Shift range skips the parts of a folded assembly', (
        tester,
      ) async {
        final selection = SelectionController();
        addTearDown(selection.dispose);
        final mask = item('mask', 'Mask', EquipmentType.mask);
        await pumpList(tester, items: [...rig, mask], selection: selection);
        expect(rowNames(tester), ['Fins', 'Mask', 'SF2']);
        selection.enterExplicit();
        selection.toggle('fins');
        await tester.pumpAndSettle();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.tap(find.text('SF2'));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();

        expect(selection.value.checkedIds, {'fins', 'mask', 'sf2'});
      });

      testWidgets('dense mode nests parts too', (tester) async {
        await pumpList(
          tester,
          viewMode: ListViewMode.dense,
          saved: '["asm:sf2"]',
        );
        final tiles = tester
            .widgetList<DenseEquipmentListTile>(
              find.byType(DenseEquipmentListTile),
            )
            .toList();
        expect(tiles.map((t) => t.item.id), ['fins', 'sf2', 'c1', 'c2', 'c3']);
        final sf2Tile = tiles.firstWhere((t) => t.item.id == 'sf2');
        expect(sf2Tile.partCount, 3);
        expect(sf2Tile.rollupInstalledParts, isTrue);
      });

      testWidgets('a failed load offers no fold menu entries', (tester) async {
        await pumpList(
          tester,
          extra: [
            filteredEquipmentProvider.overrideWith(
              (ref) => AsyncValue<List<EquipmentItem>>.error(
                StateError('locked'),
                StackTrace.empty,
              ),
            ),
          ],
        );
        expect(find.textContaining('locked'), findsOneWidget);
        await openMenu(tester);
        expect(find.text('Expand all'), findsNothing);
      });

      testWidgets('an assembly with no parts on the list keeps its count', (
        tester,
      ) async {
        final travel = item('travel', 'Travel reg', EquipmentType.regulator);
        await pumpList(
          tester,
          items: [travel],
          edges: [edge('travel', 'fs'), edge('travel', 'ss')],
        );
        expect(find.text('2 components'), findsOneWidget);
      });
    });
  });
}
