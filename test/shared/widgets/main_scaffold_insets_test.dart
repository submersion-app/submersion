import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/platform/system_bar_layout.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/display_zoom.dart';
import 'package:submersion/features/auto_update/presentation/providers/update_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/forms/edit_form_scaffold.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';
import 'package:submersion/shared/widgets/forms/form_section.dart';
import 'package:submersion/shared/widgets/forms/responsive_form_columns.dart';
import 'package:submersion/shared/widgets/main_scaffold.dart';
import 'package:submersion/shared/widgets/shell_chrome_scope.dart';

import '../../helpers/main_scaffold_stubs.dart';

const _screen = Size(390, 844);
const _keyboard = 330.0;

/// A page on the shell navigator with its own Scaffold, as every edit form
/// has.
class _Page extends StatelessWidget {
  const _Page();

  static const bodyKey = ValueKey('pageBody');

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Page')),
    body: const SizedBox.expand(key: bodyKey),
  );
}

Future<void> _pumpShell(
  WidgetTester tester,
  Widget page, {
  Size size = _screen,
  double keyboard = 0,
  SystemBarLayout? systemBar,
  FakeViewPadding padding = FakeViewPadding.zero,
  double zoom = DisplayZoom.defaultValue,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  tester.view.padding = padding;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({SettingsKeys.displayZoom: zoom});
  final prefs = await SharedPreferences.getInstance();
  final router = GoRouter(
    initialLocation: '/dashboard',
    routes: [
      ShellRoute(
        builder: (context, state, child) => MainScaffold(child: child),
        routes: [
          GoRoute(path: '/dashboard', builder: (context, state) => page),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        systemBarLayoutProvider.overrideWith((ref) => Stream.value(systemBar)),
        sharedPreferencesProvider.overrideWithValue(prefs),
        updateServiceProvider.overrideWith((ref) async => null),
        updateStatusProvider.overrideWith((ref) => StubUpdateStatusNotifier()),
        downloadNotifierProvider.overrideWith((ref) => StubDownloadNotifier()),
        settingsProvider.overrideWith(
          (ref) => StubSettingsNotifier(const AppSettings()),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) =>
            DisplayZoomScope(zoom: zoom, child: child!),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

MediaQueryData _pageQuery(WidgetTester tester) =>
    MediaQuery.of(tester.element(find.byType(_Page)));

void _expectKeyboardClearedOnce(WidgetTester tester) {
  expect(
    tester.getRect(find.byKey(_Page.bodyKey)).bottom,
    _screen.height - _keyboard,
  );
  expect(_pageQuery(tester).viewInsets.bottom, 0);
}

void main() {
  group('a shell page and the keyboard (#3784)', () {
    testWidgets('the keyboard takes its height off the page only once', (
      tester,
    ) async {
      await _pumpShell(tester, const _Page(), keyboard: _keyboard);

      _expectKeyboardClearedOnce(tester);
    });

    testWidgets('so does a page that hides the shell chrome', (tester) async {
      await _pumpShell(tester, const _Page(), keyboard: _keyboard);
      ShellChromeScope.maybeOf(
        tester.element(find.byType(_Page)),
      )!.requestHidden(tester);
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsNothing);
      _expectKeyboardClearedOnce(tester);
    });

    testWidgets('the formatting bar of long notes stays on screen', (
      tester,
    ) async {
      final notes = TextEditingController(
        text: List.generate(12, (i) => 'Line $i of the notes').join('\n'),
      );
      addTearDown(notes.dispose);
      await _pumpShell(
        tester,
        EditFormScaffold(
          title: 'Edit Dive',
          embedded: false,
          isSaving: false,
          hasUnsavedChanges: false,
          onSave: () {},
          child: ResponsiveFormColumns(
            children: [
              const SizedBox(height: 900),
              FormSection(
                label: 'Experience',
                expanded: true,
                onToggle: null,
                children: [
                  FormRow.text(
                    label: 'Notes',
                    controller: notes,
                    maxLines: 5,
                    markdown: true,
                  ),
                  const SizedBox(height: 300),
                ],
              ),
            ],
          ),
        ),
      );

      await tester.ensureVisible(find.text('Notes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Notes'));
      await tester.pumpAndSettle();
      // The keyboard arrives after the field takes focus.
      tester.view.viewInsets = const FakeViewPadding(bottom: _keyboard);
      await tester.pumpAndSettle();

      final bar = tester.getRect(find.byTooltip('Bold'));
      final appBar = tester.getRect(find.byType(AppBar));
      expect(bar.top, greaterThanOrEqualTo(appBar.bottom));
      expect(bar.bottom, lessThanOrEqualTo(_screen.height - _keyboard));
    });
  });

  group('a shell page and the system padding', () {
    testWidgets('the Duo outer display clears asymmetric side insets', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        const _Page(),
        size: const Size(466, 678),
        padding: const FakeViewPadding(left: 8, right: 44, top: 20),
      );

      final body = tester.getRect(find.byKey(_Page.bodyKey));
      expect(body.left, 8);
      expect(body.right, 422);
      expect(_pageQuery(tester).padding.left, 0);
      expect(_pageQuery(tester).padding.right, 0);
      expect(_pageQuery(tester).padding.top, 20);
      expect(find.byType(NavigationBar), findsOneWidget);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

    for (final edge in ['left', 'right']) {
      testWidgets('vertical bar is beneath the status region on $edge', (
        tester,
      ) async {
        await _pumpShell(
          tester,
          const _Page(),
          size: const Size(466, 678),
          padding: const FakeViewPadding(
            left: 72,
            right: 72,
            top: 20,
            bottom: 34,
          ),
          systemBar: SystemBarLayout(edge: edge, top: 136, width: 72),
        );
        final rail = tester.getRect(find.byType(NavigationRail));
        expect(rail.top, 136);
        expect(rail.width, 72);
        expect(
          tester
              .getRect(
                find.ancestor(
                  of: find.byType(NavigationRail),
                  matching: find.byType(SingleChildScrollView),
                ),
              )
              .bottom,
          678,
        );
        expect(tester.getRect(find.byType(VerticalDivider)).bottom, 678);
        if (edge == 'right') {
          expect(rail.right, 466);
          expect(rail.left, 394);
          expect(_pageQuery(tester).padding.right, 0);
          expect(
            tester.getRect(find.byKey(_Page.bodyKey)).right,
            rail.left - 1,
          );
        } else {
          expect(rail.left, 0);
        }
        expect(find.byType(NavigationBar), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    // The folded Duo follows rotation (#6253). On its side the camera is at
    // the top of the bar column one way round and at the bottom the other.
    for (final (edge, top, bottom) in [
      ('left', 66.0, 0.0),
      ('right', 0.0, 66.0),
    ]) {
      testWidgets('the folded Duo in landscape reaches every destination '
          'beside a bar on the $edge', (tester) async {
        await _pumpShell(
          tester,
          const _Page(),
          size: const Size(678, 466),
          systemBar: SystemBarLayout(
            edge: edge,
            top: top,
            bottom: bottom,
            width: 84,
          ),
        );

        final rail = tester.getRect(find.byType(NavigationRail));
        final viewport = tester.getRect(
          find.ancestor(
            of: find.byType(NavigationRail),
            matching: find.byType(SingleChildScrollView),
          ),
        );
        expect(viewport.top, top);
        expect(viewport.bottom, 466 - bottom);
        expect(rail.width, 84);
        expect(edge == 'left' ? rail.left : 678 - rail.right, 0);
        expect(find.byType(NavigationBar), findsNothing);

        final last = find
            .descendant(
              of: find.byType(NavigationRail),
              matching: find.byIcon(Icons.settings_outlined),
            )
            .last;
        expect(tester.getRect(last).bottom, greaterThan(466 - bottom));
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        expect(tester.getRect(last).bottom, lessThanOrEqualTo(466 - bottom));
        expect(last.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    // The body already ends at the keyboard, which covers the camera, so the
    // camera must not take its space a second time.
    for (final (keyboard, end) in [(230.0, 236.0), (40.0, 400.0)]) {
      testWidgets('the rail ends at the higher of the camera and a $keyboard '
          'point keyboard', (tester) async {
        await _pumpShell(
          tester,
          const _Page(),
          size: const Size(678, 466),
          keyboard: keyboard,
          systemBar: const SystemBarLayout(
            edge: 'right',
            bottom: 66,
            width: 84,
          ),
        );

        final viewport = tester.getRect(
          find.ancestor(
            of: find.byType(NavigationRail),
            matching: find.byType(SingleChildScrollView),
          ),
        );
        expect(viewport.bottom, end);
        expect(tester.takeException(), isNull);
      });
    }

    // The bar is measured in screen points, and Display Zoom rescales the app.
    for (final zoom in [DisplayZoom.min, DisplayZoom.max]) {
      testWidgets('the rail clears the camera and fills the bar column at zoom '
          '$zoom', (tester) async {
        for (final (top, bottom) in [(66.0, 0.0), (0.0, 66.0)]) {
          await _pumpShell(
            tester,
            const _Page(),
            size: const Size(678, 466),
            zoom: zoom,
            systemBar: SystemBarLayout(
              edge: 'right',
              top: top,
              bottom: bottom,
              width: 84,
            ),
          );

          final viewport = tester.getRect(
            find.ancestor(
              of: find.byType(NavigationRail),
              matching: find.byType(SingleChildScrollView),
            ),
          );
          expect(viewport.top, moreOrLessEquals(top));
          expect(viewport.bottom, moreOrLessEquals(466 - bottom));
          expect(viewport.width, moreOrLessEquals(84));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        }
      });
    }

    testWidgets('the folded Duo in landscape with a horizontal bar keeps the '
        'bottom bar', (tester) async {
      await _pumpShell(
        tester,
        const _Page(),
        size: const Size(678, 466),
        systemBar: const SystemBarLayout(edge: 'horizontal'),
      );
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a stale full-window rail width leaves the page usable', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        const _Page(),
        size: const Size(466, 678),
        systemBar: const SystemBarLayout(edge: 'right', width: 466),
      );
      final rail = tester.getRect(find.byType(NavigationRail));
      expect(rail.right, 466);
      expect(rail.width, 72);
      expect(tester.getRect(find.byKey(_Page.bodyKey)).right, rail.left - 1);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

    testWidgets('a regular iPhone in landscape keeps the width-based rail', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        const _Page(),
        size: const Size(852, 393),
        systemBar: const SystemBarLayout(edge: 'horizontal'),
      );
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      tester.view.physicalSize = const Size(393, 852);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

    testWidgets(
      'an iPad mini uses the 800 breakpoint in portrait and Split View',
      (tester) async {
        await _pumpShell(tester, const _Page(), size: const Size(756, 1158));
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(NavigationRail), findsNothing);

        tester.view.physicalSize = const Size(800, 756);
        await tester.pumpAndSettle();
        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);

        tester.view.physicalSize = const Size(694, 756);
        await tester.pumpAndSettle();
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(NavigationRail), findsNothing);
      },
      variant: const TargetPlatformVariant({TargetPlatform.iOS}),
    );

    testWidgets(
      'system horizontal layout keeps the bottom bar on the inner display',
      (tester) async {
        await _pumpShell(
          tester,
          const _Page(),
          size: const Size(669, 951),
          systemBar: const SystemBarLayout(edge: 'horizontal'),
        );
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(NavigationRail), findsNothing);
      },
      variant: const TargetPlatformVariant({TargetPlatform.iOS}),
    );

    testWidgets('the bottom bar alone clears the home indicator', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        const _Page(),
        padding: const FakeViewPadding(bottom: 34),
      );

      expect(_pageQuery(tester).padding.bottom, 0);
    });

    testWidgets('the page clears the status bar itself (#4428)', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        const _Page(),
        padding: const FakeViewPadding(top: 47),
      );

      // Nothing sits above the page, so it keeps the status bar inset and
      // pads for it itself (the demo strip once took it away, #3708).
      expect(_pageQuery(tester).padding.top, 47);
    });
  });
}
