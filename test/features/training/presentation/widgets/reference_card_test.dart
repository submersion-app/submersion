import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/features/training/presentation/reference_picture.dart';
import 'package:submersion/features/training/presentation/widgets/reference_card.dart';

/// A bundle whose every asset fails to load, as an unreadable picture would.
class _FailingBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) =>
      Future<ByteData>.error(FlutterError('no asset $key'));
}

const _backing = ValueKey('reference_picture_backing');

Future<void> _pump(
  WidgetTester tester,
  ReferencePicture picture, {
  double ratio = 1.5,
  ThemeData? theme,
  AssetBundle? bundle,
}) async {
  final card = Center(
    child: SizedBox(
      width: 240,
      child: ReferenceCard(
        picture: picture,
        frameAspectRatio: ratio,
        title: 'Code flag A (Alpha)',
        lines: const ['I have a diver down', 'International'],
      ),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: bundle == null
          ? card
          : DefaultAssetBundle(bundle: bundle, child: card),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a 3:2 frame shows the whole picture', (tester) async {
    await _pump(tester, const AssetPicture('assets/signals/ok.png'));
    final frame = tester.widget<AspectRatio>(find.byType(AspectRatio));
    expect(frame.aspectRatio, 1.5);
    final image = tester.widget<Image>(
      find.descendant(
        of: find.byType(AspectRatio),
        matching: find.byType(Image),
      ),
    );
    expect(image.fit, BoxFit.contain);
  });

  testWidgets('a light backing stays light in dark mode', (tester) async {
    final dark = ThemeData.dark();
    await _pump(
      tester,
      const AssetPicture(
        'assets/signals/ok.png',
        backing: PictureBacking.light,
      ),
      theme: dark,
    );
    final box = tester.widget<DecoratedBox>(find.byKey(_backing));
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.color, AppColors.artworkPlate);
    expect(
      (decoration.border! as Border).top.color,
      dark.colorScheme.outlineVariant,
    );
  });

  testWidgets('a dark backing is the night plate', (tester) async {
    await _pump(
      tester,
      const AssetPicture('assets/signals/ok.png', backing: PictureBacking.dark),
    );
    final box = tester.widget<DecoratedBox>(find.byKey(_backing));
    expect(
      (box.decoration as BoxDecoration).color,
      AppColors.nightArtworkPlate,
    );
  });

  testWidgets('no backing draws no plate', (tester) async {
    await _pump(
      tester,
      const AssetPicture('assets/signals/ok.png', fit: BoxFit.cover),
      ratio: 1,
    );
    expect(find.byKey(_backing), findsNothing);
  });

  testWidgets('a picture that fails keeps its frame', (tester) async {
    await _pump(
      tester,
      const AssetPicture('assets/flags/missing.png'),
      bundle: _FailingBundle(),
    );
    final placeholder = find.descendant(
      of: find.byType(AspectRatio),
      matching: find.byType(ColoredBox),
    );
    expect(placeholder, findsOneWidget);
    final size = tester.getSize(find.byType(AspectRatio));
    expect(size.width / size.height, closeTo(1.5, 0.01));
    expect(find.text('Code flag A (Alpha)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reads as one node: title, then each line', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const AssetPicture('assets/signals/ok.png'));
    final label = tester
        .getSemantics(find.byType(ReferenceCard))
        .getSemanticsData()
        .label;
    final title = label.indexOf('Code flag A (Alpha)');
    final means = label.indexOf('I have a diver down');
    final where = label.indexOf('International');
    expect(title, isNonNegative);
    expect(means, greaterThan(title));
    expect(where, greaterThan(means));
    handle.dispose();
  });
}
