import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/courses/data/services/course_edit_save_service.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/pages/course_detail_page.dart';
import 'package:submersion/features/courses/presentation/pages/course_edit_routes.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/settings_legacy_links.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/record_sitting_exit_blocker.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import 'course_detail_page_unlock_harness.dart';

final _storedProvider = StateProvider<Course?>((ref) => null);

/// A new course as a phone or an iPad reaches it (issue #5535): a settings
/// section looked at earlier in the session, then Training's courses, and
/// the new course pushed from the list's Add.
///
/// The on-screen keyboard opening or closing changes the window. That is no
/// navigation: it neither asks to discard what was typed nor rebuilds the
/// page, however often it happens.
///
/// In v1.8.7 the section's redirect read the window in the Router's context,
/// and the Router kept that dependency for the rest of the session. Each
/// keyboard change then parsed the route again, go_router took the pushed
/// new course for a page being left, and its `onExit` asked to discard,
/// again after every "Keep editing" (#5497, fixed by #5501).
void main() {
  final l = AppLocalizationsEn();

  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  Finder nameField() => find.byKey(const ValueKey('course-edit-name'));

  Future<void> pump(WidgetTester tester, {required Size size}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.view.resetViewInsets);
    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        ShellRoute(
          builder: (_, _, child) => Scaffold(body: child),
          routes: [
            GoRoute(
              path: '/settings',
              builder: (_, _) => const Text('SETTINGS'),
              routes: [
                GoRoute(
                  path: 'section/:sectionId',
                  // The app's own redirect for this route.
                  redirect: settingsSectionRedirect,
                  builder: (_, _) => const Text('SECTION'),
                ),
              ],
            ),
            GoRoute(
              path: '/courses',
              onExit: confirmLeaveRecordSitting,
              builder: (context, _) => TextButton(
                onPressed: () => openNewCourse(context),
                child: const Text('ADD'),
              ),
              routes: [
                GoRoute(
                  path: 'new',
                  onExit: confirmLeaveRecordSitting,
                  builder: (_, _) => newCoursePage(),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
          courseEditSaveServiceProvider.overrideWith(
            (ref) => FakeCourseSave(ref.watch(_storedProvider.notifier)),
          ),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(router.push('/settings/section/units'));
    await tester.pumpAndSettle();
    router.go('/courses');
    await tester.pumpAndSettle();
    await tester.tap(find.text('ADD'));
    await tester.pumpAndSettle();
    expect(find.byType(CourseDetailPage), findsOneWidget);
  }

  /// What the keyboard opening does to the window.
  Future<void> keyboardOpens(WidgetTester tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
  }

  /// What the keyboard closing does to the window.
  Future<void> keyboardCloses(WidgetTester tester) async {
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
  }

  String typedName(WidgetTester tester) =>
      tester.widget<TextField>(nameField()).controller!.text;

  // Both widths are below the master-detail split, where the list's Add
  // pushes the new course: an iPad in landscape adds it in the list's pane
  // (`?mode=new`) instead, a location that is gone to, not pushed, which a
  // parse again leaves as it was.
  for (final (device, size) in [
    ('a phone', const Size(400, 900)),
    ('an iPad in portrait', const Size(1024, 1366)),
  ]) {
    testWidgets('on $device, with a name typed, the keyboard opening and '
        'closing asks nothing and keeps the course', (tester) async {
      await pump(tester, size: size);
      await tester.enterText(nameField(), 'Nitrox');
      await tester.pumpAndSettle();

      for (var i = 0; i < 3; i++) {
        await keyboardOpens(tester);
        expect(find.text(l.forms_discard_title), findsNothing);
        await keyboardCloses(tester);
        expect(find.text(l.forms_discard_title), findsNothing);
      }

      expect(find.byType(CourseDetailPage), findsOneWidget);
      expect(typedName(tester), 'Nitrox');
    });
  }
}
