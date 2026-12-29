import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_favorite_button.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_favorite_button.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/shared/selection/selection_app_bar.dart';
import 'package:submersion/shared/selection/selection_controller.dart';
import 'package:submersion/shared/widgets/logbook_menu.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_form_scope.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';
import 'package:submersion/shared/widgets/record_editing/record_operation_gate.dart';

import '../../helpers/global_test_defaults.dart';
import '../../helpers/test_app.dart';

/// The shared controls in a view-only browser (issue #4165). Each is switched
/// off once, for every page that uses it.
void main() {
  setUp(() => ViewOnlyMode.instance.debugActive = true);
  tearDown(applyGlobalTestDefaults);

  Widget english(Widget child) =>
      testApp(locale: const Locale('en'), child: child);

  test('a record does not unlock, whatever asks', () {
    final controller = RecordEditController<String>(onSave: (_) async {});
    addTearDown(controller.dispose);
    controller.unlock('stored');
    expect(controller.isUnlocked, isFalse);

    ViewOnlyMode.instance.debugActive = false;
    controller.unlock('stored');
    expect(controller.isUnlocked, isTrue);
  });

  test('no whole-record operation runs, with a sitting or without one', () {
    final controller = RecordEditController<String>(onSave: (_) async {});
    addTearDown(controller.dispose);
    expect(recordOperationsAvailable(controller), isFalse);
    expect(recordOperationsAvailable(null), isFalse);
  });

  group('a record menu', () {
    const menu = <PopupMenuEntry<String>>[
      PopupMenuItem(value: 'export', child: Text('Export')),
      PopupMenuDivider(),
      PopupMenuItem(enabled: false, child: Text('Unlock to use these')),
      PopupMenuItem(value: 'delete', enabled: false, child: Text('Delete')),
    ];

    test('keeps only what works, without a divider left at the end', () {
      final shown = logbookMenuEntries(menu);
      expect(shown, hasLength(1));
      expect((shown.single as PopupMenuItem<String>).value, 'export');
    });

    test('is untouched where the logbook can be changed', () {
      ViewOnlyMode.instance.debugActive = false;
      expect(logbookMenuEntries(menu), same(menu));
    });
  });

  testWidgets('a button for an operation is not drawn', (tester) async {
    await tester.pumpWidget(
      english(
        RecordOperationButton(
          reason: null,
          onPressed: () {},
          builder: (onPressed) =>
              TextButton(onPressed: onPressed, child: const Text('Merge')),
        ),
      ),
    );
    expect(find.text('Merge'), findsNothing);
  });

  testWidgets('a selection offers what changes nothing, and no delete', (
    tester,
  ) async {
    final controller = SelectionController()..enterImplicit('a');
    addTearDown(controller.dispose);
    BulkAction action(String id, {bool changesData = true}) => BulkAction(
      id: id,
      icon: Icons.circle,
      label: id,
      changesData: changesData,
      onInvoke: () => BulkActionOutcome.completed,
    );
    await tester.pumpWidget(
      english(
        Scaffold(
          appBar: SelectionAppBar(
            controller: controller,
            selectableIds: const ['a', 'b'],
            actions: [action('merge'), action('export', changesData: false)],
            shell: SelectionBarShell.appBar,
            onDelete: () => BulkActionOutcome.completed,
          ),
        ),
      ),
    );
    expect(find.byTooltip('export'), findsOneWidget);
    expect(find.byTooltip('merge'), findsNothing);
    expect(find.byKey(const ValueKey('selection_overflow')), findsNothing);
  });

  testWidgets('a favourite shows and does not respond', (tester) async {
    await tester.pumpWidget(
      english(
        const Column(
          children: [
            DiveFavoriteButton(diveId: 'd', isFavorite: true),
            BuddyFavoriteButton(buddyId: 'b', isFavorite: true),
          ],
        ),
      ),
    );
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.byIcon(Icons.star), findsOneWidget);
    for (final button in tester.widgetList<IconButton>(
      find.byType(IconButton),
    )) {
      expect(button.onPressed, isNull);
    }
  });

  for (final width in [400.0, 1280.0]) {
    testWidgets('a list has no add button at $width wide', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/things',
        routes: [
          GoRoute(
            path: '/things',
            builder: (_, _) => MasterDetailScaffold(
              sectionId: 'things',
              masterBuilder: (context, _, _) => Text(
                MasterDetailFormScope.hidesCreateOf(context)
                    ? 'no create'
                    : 'create',
              ),
              detailBuilder: (_, _) => const SizedBox(),
              summaryBuilder: (_) => const SizedBox(),
              floatingActionButton: FloatingActionButton(onPressed: () {}),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(testAppRouter(router: router));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.text('no create'), findsOneWidget);
    });
  }
}
