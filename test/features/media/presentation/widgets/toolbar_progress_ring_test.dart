import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/presentation/widgets/toolbar_progress_ring.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  /// The ring round a 24 px icon in a default 48 px button, as the viewer's
  /// toolbar draws it.
  Future<void> pumpRing(
    WidgetTester tester, {
    double? value,
    bool disableAnimations = false,
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: disableAnimations),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: IconButton(
              key: const ValueKey('button'),
              onPressed: () {},
              icon: ToolbarProgressRing(
                value: value,
                child: const Icon(Icons.circle),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Finder badge() => find.byKey(ToolbarProgressRing.badgeKey);

  group('ToolbarProgressRing (issue #5209)', () {
    testWidgets('a video\'s ring keeps moving between progress updates', (
      tester,
    ) async {
      await pumpRing(tester, value: 0.42);
      // A determinate CircularProgressIndicator stood still until the next
      // 10 s chunk was scanned; this one is always in motion.
      expect(tester.hasRunningAnimations, isTrue);
    });

    testWidgets('a photo\'s ring spins', (tester) async {
      await pumpRing(tester);
      expect(tester.hasRunningAnimations, isTrue);
    });

    testWidgets('stands still when the system asks for less motion', (
      tester,
    ) async {
      await pumpRing(tester, value: 0.42, disableAnimations: true);
      expect(tester.hasRunningAnimations, isFalse);
      expect(badge(), findsOneWidget);
    });

    testWidgets('a video shows how far its scan has got as a badge', (
      tester,
    ) async {
      await pumpRing(tester, value: 0.42);
      expect(
        find.descendant(of: badge(), matching: find.text('42%')),
        findsOneWidget,
      );
    });

    testWidgets('the badge never says 100% before the scan is done', (
      tester,
    ) async {
      await pumpRing(tester, value: 0.998);
      expect(
        find.descendant(of: badge(), matching: find.text('99%')),
        findsOneWidget,
      );
    });

    testWidgets('the badge is written the locale\'s way', (tester) async {
      await pumpRing(tester, value: 0.42, locale: const Locale('fr'));
      final text = tester.widget<Text>(
        find.descendant(of: badge(), matching: find.byType(Text)),
      );
      // French puts a (narrow) no-break space before the percent sign.
      expect(text.data, matches(RegExp(r'^42\s%$', unicode: true)));
    });

    testWidgets('a photo, with no progress to tell, shows no badge', (
      tester,
    ) async {
      await pumpRing(tester);
      expect(badge(), findsNothing);
    });

    testWidgets('the nudge never carries an unfinished scan to 100%', (
      tester,
    ) async {
      await pumpRing(tester, value: 0.99999999999);
      expect(
        find.descendant(of: badge(), matching: find.text('99%')),
        findsOneWidget,
      );
    });

    testWidgets('a finished scan reads 100%', (tester) async {
      await pumpRing(tester, value: 1);
      expect(
        find.descendant(of: badge(), matching: find.text('100%')),
        findsOneWidget,
      );
    });

    testWidgets('a whole percent is not lost to floating point', (
      tester,
    ) async {
      // 0.29 * 100 is 28.999999999999996.
      await pumpRing(tester, value: 0.29);
      expect(
        find.descendant(of: badge(), matching: find.text('29%')),
        findsOneWidget,
      );
    });

    testWidgets('the ring is drawn thicker than the old 2 px line', (
      tester,
    ) async {
      await pumpRing(tester, value: 0.42);
      expect(ToolbarProgressRing.strokeWidth, greaterThan(2));
      // Track, progress and highlight, all at the ring's stroke.
      expect(
        tester.renderObject(find.byKey(ToolbarProgressRing.ringKey)),
        paints
          ..arc(strokeWidth: ToolbarProgressRing.strokeWidth)
          ..arc(strokeWidth: ToolbarProgressRing.strokeWidth)
          ..arc(strokeWidth: ToolbarProgressRing.strokeWidth),
      );
    });

    // The ring and its badge are painted out into the button's padding, so
    // the button keeps its size while work runs (issue #4870).
    for (final value in [null, 0.42]) {
      testWidgets('leaves its button the size it was (value $value)', (
        tester,
      ) async {
        await pumpRing(tester, value: value);
        expect(
          tester.getSize(find.byKey(const ValueKey('button'))),
          const Size.square(48),
        );
        expect(
          tester.getSize(find.byKey(ToolbarProgressRing.ringKey)),
          const Size.square(32),
        );
        if (value != null) {
          final button = tester.getRect(find.byKey(const ValueKey('button')));
          final rect = tester.getRect(badge());
          // Inside the button, so it never covers the next icon on the bar.
          expect(button.contains(rect.topLeft), isTrue);
          expect(rect.right, lessThanOrEqualTo(button.right));
          expect(rect.bottom, lessThanOrEqualTo(button.bottom));
        }
        expect(tester.takeException(), isNull);
      });
    }

    /// The badge's size at [scale] times the diver's text size.
    Future<Size> badgeAt(WidgetTester tester, double scale) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Center(
              child: IconButton(
                onPressed: () {},
                icon: const ToolbarProgressRing(
                  value: 0.42,
                  child: Icon(Icons.circle),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return tester.getSize(badge());
    }

    testWidgets('the badge grows with the diver\'s text size', (tester) async {
      final normal = await badgeAt(tester, 1);
      final large = await badgeAt(tester, 2);
      expect(large.height, greaterThan(normal.height));
    });

    testWidgets('a screen reader hears the percentage with the button', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpRing(tester, value: 0.42);
      expect(
        tester.getSemantics(find.byKey(const ValueKey('button'))).label,
        contains('42%'),
      );
      handle.dispose();
    });

    testWidgets('large text does not push the badge out of its button', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: Center(
              child: IconButton(
                key: const ValueKey('button'),
                onPressed: () {},
                icon: const ToolbarProgressRing(
                  value: 1,
                  child: Icon(Icons.circle),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final button = tester.getRect(find.byKey(const ValueKey('button')));
      final rect = tester.getRect(badge());
      expect(rect.right, lessThanOrEqualTo(button.right));
      expect(rect.bottom, lessThanOrEqualTo(button.bottom));
      expect(rect.left, greaterThanOrEqualTo(button.left));
    });
  });
}
