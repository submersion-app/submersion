import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/courses/domain/constants/course_field.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/pages/course_list_page.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/models/entity_table_config.dart';
import 'package:submersion/shared/providers/entity_table_config_providers.dart';
import 'package:submersion/shared/widgets/section_header_title.dart';

import '../../../../helpers/mock_providers.dart';

class _MockListNotifier extends StateNotifier<AsyncValue<List<Course>>>
    implements CourseListNotifier {
  _MockListNotifier() : super(const AsyncValue.data(<Course>[]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _TestTableConfigNotifier extends EntityTableConfigNotifier<CourseField> {
  _TestTableConfigNotifier()
    : super(
        defaultConfig: EntityTableViewConfig<CourseField>(
          columns: [
            EntityTableColumnConfig(
              field: CourseField.courseName,
              isPinned: true,
            ),
          ],
        ),
        fieldFromName: CourseFieldAdapter.instance.fieldFromName,
      );
}

/// A header title that names the slot it was asked for, so each layout's
/// test can tell which header it landed in.
final _header = SectionHeaderTitle(
  build: (context, slot, subtitle) => Text('HEADER-${slot.name}'),
  appBarHeight: (context, subtitle) => 72,
);

/// The same header, narrow enough to share the phone app bar's row (#5947).
final _phoneFitHeader = SectionHeaderTitle(
  build: (context, slot, subtitle) =>
      Text('HEADER-${slot.name}${subtitle == null ? '' : '-count'}'),
  appBarHeight: (context, subtitle) => subtitle == null ? 56 : 72,
  appBarTitleWidth: (context) => 100,
);

/// The same header, saying it is narrow enough to share the pane's row.
final _narrowHeader = SectionHeaderTitle(
  build: (context, slot, subtitle) => Text('HEADER-${slot.name}'),
  appBarHeight: (context, subtitle) => 72,
  paneTitleWidth: (context) => 60,
);

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    required Size size,
    ListViewMode viewMode = ListViewMode.detailed,
    SectionHeaderTitle? header,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/courses',
      routes: [
        GoRoute(
          path: '/courses',
          builder: (context, state) =>
              CourseListPage(headerTitle: header ?? _header),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          currentDiverIdProvider.overrideWith(
            (ref) => MockCurrentDiverIdNotifier(),
          ),
          courseListNotifierProvider.overrideWith((ref) => _MockListNotifier()),
          courseListViewModeProvider.overrideWith((ref) => viewMode),
          courseTableConfigProvider.overrideWith(
            (ref) => _TestTableConfigNotifier(),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('CourseListPage headerTitle', () {
    testWidgets('phone: titles the app bar and moves the actions under it', (
      tester,
    ) async {
      await pumpPage(tester, size: const Size(400, 800));

      expect(find.text('HEADER-appBar'), findsOneWidget);
      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.toolbarHeight, 72);
      expect(appBar.actions, isNull);
      expect(appBar.bottom, isNotNull);
      expect(
        find.descendant(
          of: find.byWidget(appBar.bottom!),
          matching: find.byIcon(Icons.sort),
        ),
        findsOneWidget,
      );
    });

    testWidgets('desktop: titles the list pane, icons on a row below', (
      tester,
    ) async {
      await pumpPage(tester, size: const Size(1200, 800));

      expect(find.text('HEADER-pane'), findsOneWidget);
      final title = tester.getRect(find.text('HEADER-pane'));
      final sort = tester.getRect(find.byIcon(Icons.sort));
      expect(sort.top, greaterThanOrEqualTo(title.bottom));
    });

    testWidgets('desktop: a title that fits shares one row with the icons', (
      tester,
    ) async {
      await pumpPage(
        tester,
        size: const Size(1200, 800),
        header: _narrowHeader,
      );

      final title = tester.getRect(find.text('HEADER-pane'));
      final sort = tester.getRect(find.byIcon(Icons.sort));
      expect(sort.top, lessThan(title.bottom));
      expect(sort.left, greaterThan(title.right));
    });

    testWidgets('table mode: titles the table header', (tester) async {
      await pumpPage(
        tester,
        size: const Size(1200, 800),
        viewMode: ListViewMode.table,
      );

      expect(find.text('HEADER-table'), findsOneWidget);
      expect(find.byIcon(Icons.sort), findsWidgets);
    });
  });

  // A phone in landscape gave the course list about one card under a
  // three-row header (#5947).
  group('phone header rows (#5947)', () {
    Finder inAppBar(Finder matching) =>
        find.descendant(of: find.byType(AppBar), matching: matching);

    testWidgets('portrait: the actions keep their row even where they would '
        'fit beside the switch, the chips stay over the list', (tester) async {
      // Only the height moves them, so Training's tabs, with different action
      // counts, keep bars of the same height across a switch.
      await pumpPage(
        tester,
        size: const Size(400, 800),
        header: _phoneFitHeader,
      );

      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.bottom, isNotNull);
      expect(appBar.actions, isNull);
      expect(find.text('HEADER-appBar-count'), findsOneWidget);
      expect(inAppBar(find.byType(FilterChip)), findsNothing);
      expect(find.byType(FilterChip), findsNWidgets(3));
    });

    testWidgets('landscape: one row holds switch, chips and actions, '
        'without the count', (tester) async {
      await pumpPage(
        tester,
        size: const Size(760, 360),
        header: _phoneFitHeader,
      );

      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.bottom, isNull);
      expect(appBar.toolbarHeight, 56);
      expect(find.text('HEADER-appBar'), findsOneWidget);
      expect(inAppBar(find.byType(FilterChip)), findsNWidgets(3));
      // The chips left the body: none is drawn twice.
      expect(find.byType(FilterChip), findsNWidgets(3));
      final title = tester.getCenter(find.text('HEADER-appBar'));
      expect(
        tester.getCenter(find.byIcon(Icons.sort)).dy,
        closeTo(title.dy, 1),
      );
      expect(
        tester.getCenter(find.byType(FilterChip).first).dy,
        closeTo(title.dy, 1),
      );
    });

    testWidgets('landscape: a switch too wide for the row keeps two rows', (
      tester,
    ) async {
      await pumpPage(tester, size: const Size(760, 360));

      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.bottom, isNotNull);
      expect(inAppBar(find.byType(FilterChip)), findsNothing);
      expect(find.byType(FilterChip), findsNWidgets(3));
    });
  });
}
