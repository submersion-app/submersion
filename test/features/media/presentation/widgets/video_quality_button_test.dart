import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/widgets/video_quality_button.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The Auto / Original menu over a server video (issue #6158).
void main() {
  final picks = <VideoVersion>[];
  setUp(picks.clear);

  Future<void> pump(
    WidgetTester tester, {
    VideoVersion playing = VideoVersion.smaller,
    int? originalBytes = 4080218931,
    Locale locale = const Locale('en'),
    double textScale = 1,
  }) => tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topRight,
          child: VideoQualityButton(
            playing: playing,
            originalBytes: originalBytes,
            onPick: picks.add,
          ),
        ),
      ),
    ),
  );

  CheckedPopupMenuItem<VideoVersion> item(WidgetTester tester, String key) =>
      tester.widget(find.byKey(ValueKey('video_quality_$key')));

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('videoQuality')));
    await tester.pumpAndSettle();
  }

  testWidgets('names the version playing, and checks it in the menu', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Auto'), findsOneWidget);
    await open(tester);
    expect(item(tester, 'auto').checked, isTrue);
    expect(item(tester, 'original').checked, isFalse);

    await tester.tapAt(const Offset(5, 500));
    await tester.pumpAndSettle();
    await pump(tester, playing: VideoVersion.original);
    expect(find.text('Original'), findsOneWidget);
    await open(tester);
    expect(item(tester, 'original').checked, isTrue);
  });

  testWidgets('shows how big the original is, when the server said', (
    tester,
  ) async {
    await pump(tester);
    await open(tester);
    expect(find.text('3.8 GB'), findsOneWidget);
    await tester.tapAt(const Offset(5, 500));
    await tester.pumpAndSettle();

    await pump(tester, originalBytes: null);
    await open(tester);
    expect(find.textContaining('GB'), findsNothing);
    expect(find.text('Original'), findsOneWidget);
  });

  testWidgets('hands on a pick, but not of the version playing', (
    tester,
  ) async {
    await pump(tester);
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('video_quality_auto')));
    await tester.pumpAndSettle();
    expect(picks, isEmpty);

    await open(tester);
    await tester.tap(find.byKey(const ValueKey('video_quality_original')));
    await tester.pumpAndSettle();
    expect(picks, [VideoVersion.original]);
  });

  testWidgets('a pick counts though the controls hid under the open menu', (
    tester,
  ) async {
    await pump(tester);
    await open(tester);
    // The controls hide on their own clock while the video plays.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(navigator.canPop(), isTrue);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context), child: child!),
        home: const Scaffold(),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('video_quality_original')));
    await tester.pumpAndSettle();
    expect(picks, [VideoVersion.original]);
  });

  testWidgets('fits a narrow phone in German at twice the text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, locale: const Locale('de'), textScale: 2);
    expect(tester.takeException(), isNull);
    await open(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Kleinere Kopie vom Server'), findsOneWidget);
  });
}
