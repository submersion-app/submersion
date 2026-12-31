import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/feature_accent_colors.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/shared/models/subtitle_text.dart';

Widget _harness(
  Widget child, {
  bool navOn = false,
  bool headerOn = false,
  bool listOn = false,
  Brightness brightness = Brightness.light,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => _StubSettingsNotifier(
          AppSettings(
            accentNavIcons: navOn,
            accentSectionHeaders: headerOn,
            accentListIcons: listOn,
          ),
        ),
      ),
    ],
    child: MaterialApp(
      theme: ThemeData(
        brightness: brightness,
        extensions: <ThemeExtension<dynamic>>[
          brightness == Brightness.light
              ? FeatureAccentColors.light
              : FeatureAccentColors.dark,
        ],
      ),
      home: Scaffold(body: child),
    ),
  );
}

class _StubSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _StubSettingsNotifier(super.initial);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('FeatureAccentIcon', () {
    testWidgets('uses the accent color when its surface toggle is on', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          const FeatureAccentIcon(
            Icons.backpack,
            featureId: 'equipment',
            surface: AccentSurface.list,
          ),
          listOn: true,
        ),
      );

      final icon = tester.widget<Icon>(find.byIcon(Icons.backpack));
      expect(icon.color, FeatureAccentColors.light.of('equipment'));
    });

    testWidgets('falls back to the ambient color when the toggle is off', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          const FeatureAccentIcon(
            Icons.backpack,
            featureId: 'equipment',
            surface: AccentSurface.list,
          ),
        ),
      );

      expect(tester.widget<Icon>(find.byIcon(Icons.backpack)).color, isNull);
    });

    testWidgets('falls back for an unknown feature id', (tester) async {
      await tester.pumpWidget(
        _harness(
          const FeatureAccentIcon(
            Icons.backpack,
            featureId: 'nonexistent',
            surface: AccentSurface.list,
          ),
          listOn: true,
        ),
      );

      expect(tester.widget<Icon>(find.byIcon(Icons.backpack)).color, isNull);
    });

    testWidgets('each surface is gated by its own toggle', (tester) async {
      // The list toggle must not colour a nav-surface icon.
      await tester.pumpWidget(
        _harness(
          const FeatureAccentIcon(
            Icons.backpack,
            featureId: 'equipment',
            surface: AccentSurface.nav,
          ),
          listOn: true,
        ),
      );

      expect(tester.widget<Icon>(find.byIcon(Icons.backpack)).color, isNull);
    });

    testWidgets('resolves against the dark palette in dark mode', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          const FeatureAccentIcon(
            Icons.backpack,
            featureId: 'equipment',
            surface: AccentSurface.list,
          ),
          listOn: true,
          brightness: Brightness.dark,
        ),
      );

      final icon = tester.widget<Icon>(find.byIcon(Icons.backpack));
      expect(icon.color, FeatureAccentColors.dark.of('equipment'));
      expect(icon.color, isNot(FeatureAccentColors.light.of('equipment')));
    });

    testWidgets('falls back when no accent extension is registered', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              (ref) => _StubSettingsNotifier(
                const AppSettings(accentListIcons: true),
              ),
            ),
          ],
          child: MaterialApp(
            theme: ThemeData(brightness: Brightness.light),
            home: const Scaffold(
              body: FeatureAccentIcon(
                Icons.backpack,
                featureId: 'equipment',
                surface: AccentSurface.list,
              ),
            ),
          ),
        ),
      );

      expect(tester.widget<Icon>(find.byIcon(Icons.backpack)).color, isNull);
    });
  });

  group('FeatureAppBarTitle', () {
    testWidgets('is text-only when the header toggle is off', (tester) async {
      await tester.pumpWidget(
        _harness(const FeatureAppBarTitle(featureId: 'dives', title: 'Dives')),
      );

      expect(find.text('Dives'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);
    });

    testWidgets('shows the tinted feature icon when the toggle is on', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          const FeatureAppBarTitle(featureId: 'dives', title: 'Dives'),
          headerOn: true,
        ),
      );

      expect(find.text('Dives'), findsOneWidget);
      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.icon, Icons.scuba_diving);
      expect(icon.color, FeatureAccentColors.light.of('dives'));
    });

    // A header whose title is itself a control (the equipment section
    // switcher) passes a widget in place of the text; the accent icon still
    // has to lead it so the header matches every other titled pane.
    const customKey = ValueKey('custom-title');
    const customTitle = FeatureAppBarTitle.custom(
      featureId: 'equipment',
      child: SizedBox(key: customKey, width: 120, height: 20),
    );

    testWidgets('renders a custom title alone with the toggle off', (
      tester,
    ) async {
      await tester.pumpWidget(_harness(customTitle));

      expect(find.byKey(customKey), findsOneWidget);
      expect(find.byType(Icon), findsNothing);
    });

    testWidgets('leads a custom title with the tinted icon when on', (
      tester,
    ) async {
      await tester.pumpWidget(_harness(customTitle, headerOn: true));

      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.icon, Icons.backpack);
      expect(icon.color, FeatureAccentColors.light.of('equipment'));
      expect(
        tester.getRect(find.byType(Icon)).right,
        lessThanOrEqualTo(tester.getRect(find.byKey(customKey)).left),
      );
    });

    // Compact app bars style their own title, so the style has to survive the
    // accent wrapping in both states.
    const styledTitle = FeatureAppBarTitle(
      featureId: 'dives',
      title: 'Dives',
      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
    );

    testWidgets('keeps the caller style with the toggle off', (tester) async {
      await tester.pumpWidget(_harness(styledTitle));

      expect(
        tester.widget<Text>(find.text('Dives')).style,
        const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
      );
      expect(find.byType(Icon), findsNothing);
    });

    testWidgets('keeps the caller style with the toggle on', (tester) async {
      await tester.pumpWidget(_harness(styledTitle, headerOn: true));

      expect(
        tester.widget<Text>(find.text('Dives')).style,
        const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
      );
      expect(find.byType(Icon), findsOneWidget);
    });

    testWidgets('keeps the Certifications and Courses header icons after '
        'their nav entries merged into Training, and gives Signals one', (
      tester,
    ) async {
      for (final (id, glyph) in const [
        ('certifications', Icons.card_membership),
        ('courses', Icons.school),
        ('reference', Icons.menu_book),
      ]) {
        await tester.pumpWidget(
          _harness(
            FeatureAppBarTitle(featureId: id, title: id),
            headerOn: true,
          ),
        );
        expect(find.byIcon(glyph), findsOneWidget, reason: id);
      }
    });

    testWidgets('stays text-only for an id with no nav destination', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          const FeatureAppBarTitle(featureId: 'nonexistent', title: 'Other'),
          headerOn: true,
        ),
      );

      expect(find.text('Other'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);
    });

    // A list pane is a fixed 440px, so a long single-token title competing
    // with five trailing icons can be squeezed to a few dozen logical pixels.
    // Without maxLines the paragraph broke mid-word ("Certifica" / "tions")
    // and grew the bar's height instead of ellipsising.
    group('never wraps to a second line', () {
      /// Height of one line of the title's text style, for comparison.
      const singleLineCeiling = 30.0;

      for (final headerOn in [false, true]) {
        testWidgets('with the accent toggle ${headerOn ? "on" : "off"}', (
          tester,
        ) async {
          await tester.pumpWidget(
            _harness(
              const SizedBox(
                width: 56,
                child: FeatureAppBarTitle(
                  featureId: 'certifications',
                  title: 'Certifications',
                ),
              ),
              headerOn: headerOn,
            ),
          );

          final height = tester
              .renderObject<RenderBox>(find.text('Certifications'))
              .size
              .height;
          expect(
            height,
            lessThan(singleLineCeiling),
            reason: 'title occupied more than one line in a 56px box',
          );
        });
      }

      for (final headerOn in [false, true]) {
        testWidgets(
          'declares ellipsis overflow (accent ${headerOn ? "on" : "off"})',
          (tester) async {
            await tester.pumpWidget(
              _harness(
                const FeatureAppBarTitle(
                  featureId: 'certifications',
                  title: 'Certifications',
                ),
                headerOn: headerOn,
              ),
            );

            final text = tester.widget<Text>(find.text('Certifications'));
            expect(text.maxLines, 1);
            expect(text.overflow, TextOverflow.ellipsis);
          },
        );
      }
    });

    // A list's entry count ("34 of 812 dives") sits under its title.
    group('subtitle', () {
      for (final headerOn in [false, true]) {
        final state = headerOn ? 'on' : 'off';

        testWidgets('renders below the title with the accent $state', (
          tester,
        ) async {
          await tester.pumpWidget(
            _harness(
              const FeatureAppBarTitle(
                featureId: 'dives',
                title: 'Dives',
                subtitle: SubtitleText('34 of 812 dives'),
              ),
              headerOn: headerOn,
            ),
          );

          expect(find.text('Dives'), findsOneWidget);
          expect(find.text('34 of 812 dives'), findsOneWidget);
          expect(
            tester.getRect(find.text('34 of 812 dives')).top,
            greaterThanOrEqualTo(tester.getRect(find.text('Dives')).bottom),
          );
          expect(
            tester.getRect(find.text('34 of 812 dives')).left,
            tester.getRect(find.text('Dives')).left,
          );
        });

        testWidgets('is one muted line that ellipsises (accent $state)', (
          tester,
        ) async {
          await tester.pumpWidget(
            _harness(
              const FeatureAppBarTitle(
                featureId: 'dives',
                title: 'Dives',
                subtitle: SubtitleText('34 of 812 dives'),
              ),
              headerOn: headerOn,
            ),
          );

          final context = tester.element(find.text('34 of 812 dives'));
          final text = tester.widget<Text>(find.text('34 of 812 dives'));
          expect(text.maxLines, 1);
          expect(text.overflow, TextOverflow.ellipsis);
          expect(
            text.style?.color,
            Theme.of(context).colorScheme.onSurfaceVariant,
          );
        });

        testWidgets('follows a custom title (accent $state)', (tester) async {
          // Built at runtime, not const, the way a header passes a live count.
          final label = ['12', 'items'].join(' ');
          final count = SubtitleText(label);
          await tester.pumpWidget(
            _harness(
              FeatureAppBarTitle.custom(
                featureId: 'equipment',
                subtitle: count,
                child: const SizedBox(key: customKey, width: 120, height: 20),
              ),
              headerOn: headerOn,
            ),
          );

          expect(
            tester.getRect(find.text('12 items')).top,
            greaterThanOrEqualTo(tester.getRect(find.byKey(customKey)).bottom),
          );
        });
      }

      testWidgets('adds no second line when null', (tester) async {
        await tester.pumpWidget(
          _harness(
            const FeatureAppBarTitle(featureId: 'dives', title: 'Dives'),
          ),
        );

        expect(find.byType(Text), findsOneWidget);
      });
    });
  });
}
