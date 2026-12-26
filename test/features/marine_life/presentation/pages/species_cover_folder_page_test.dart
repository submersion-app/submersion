import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/marine_life/data/services/species_cover_adopter.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/presentation/helpers/species_cover_folder_picker.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_cover_folder_page.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_cover_folder_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_cover_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_cover_folder_row.dart';
import 'package:submersion/features/media/data/services/media_file_types.dart';
import 'package:submersion/shared/widgets/middle_ellipsis_text.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../media/presentation/support/media_widget_harness.dart';

Species _species(String id, String name, String scientificName) => Species(
  id: id,
  commonName: name,
  scientificName: scientificName,
  category: SpeciesCategory.fish,
);

class _Adopter extends Fake implements SpeciesCoverAdopter {
  final calls = <(String, String)>[];
  final failing = <String, Object>{};
  Completer<void>? gate;

  @override
  Future<String> adoptFile({
    required String diverId,
    required String speciesId,
    required String path,
    required SpeciesCover? replacing,
  }) async {
    calls.add((speciesId, p.basename(path)));
    await gate?.future;
    if (failing[p.basename(path)] case final error?) throw error;
    return 'm';
  }
}

String _in(String name) => p.join('pics', name);

/// The review of a folder of covers (issue #5694).
void main() {
  late _Adopter adopter;
  late List<Species> catalogue;
  late Map<String, SpeciesPicture> pictures;
  late Future<List<String>> Function(String) scan;
  String? picked;
  Object? pickError;
  var picks = 0;

  setUp(() {
    adopter = _Adopter();
    picks = 0;
    picked = 'other';
    pickError = null;
    catalogue = [
      _species('octopus', 'Common Octopus', 'Octopus vulgaris'),
      _species('eel', 'Ribbon Eel', 'Rhinomuraena quaesita'),
      _species('manta', 'Manta', 'Mobula birostris'),
    ];
    pictures = {'manta': PhotoPicture(testMediaItem(id: 'm1'))};
    scan = (_) async => [
      _in('Octopus vulgaris 1.jpg'),
      _in('Octopus vulgaris 2.jpg'),
      _in('Rhinomuraena quaesita.jpg'),
      _in('Mobula birostris.jpg'),
      _in('beach.jpg'),
    ];
  });

  Future<void> pump(
    WidgetTester tester, {
    String? folder = 'pics',
    Size size = const Size(1200, 900),
    double textScale = 1,
    bool settle = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final diver = MockCurrentDiverIdNotifier();
    await diver.setCurrentDiver('d1');
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          mediaResolverOverride(),
          currentDiverIdProvider.overrideWith((ref) => diver),
          folderPhotoScannerProvider.overrideWithValue((path) => scan(path)),
          speciesCoverFolderPickerProvider.overrideWithValue(() async {
            picks++;
            if (pickError case final error?) throw error;
            return picked;
          }),
          speciesCoverAdopterProvider.overrideWithValue(adopter),
          allSpeciesProvider.overrideWith((ref) async => catalogue),
          speciesPicturesProvider.overrideWith((ref) async => pictures),
          speciesPicturesCompleteProvider.overrideWith((ref) async => true),
          speciesCoversProvider.overrideWith((ref) async => const {}),
        ],
        child: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: SpeciesCoverFolderPage(folder: folder),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  Finder row(String id) => find.byKey(ValueKey('cover_row_$id'));
  bool? ticked(WidgetTester tester, String id) => tester
      .widget<CheckboxListTile>(
        find.descendant(of: row(id), matching: find.byType(CheckboxListTile)),
      )
      .value;

  testWidgets('lists what each file matches, and writes nothing', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Ready to set (2)'), findsOneWidget);
    expect(find.text('Already have a picture (1)'), findsOneWidget);
    expect(find.text('Matched no species (1)'), findsOneWidget);
    expect(find.text('Common Octopus'), findsOneWidget);
    expect(find.text('Octopus vulgaris'), findsOneWidget);
    expect(ticked(tester, 'octopus'), isTrue);
    expect(ticked(tester, 'manta'), isFalse);
    expect(find.text('Set 2 covers'), findsOneWidget);
    // The unmatched files wait until asked for.
    expect(find.text('beach.jpg'), findsNothing);
    expect(adopter.calls, isEmpty);
  });

  testWidgets('a species with a picture shows it beside the new one', (
    tester,
  ) async {
    await pump(tester);
    Finder labelled(String id, String label) => find.descendant(
      of: row(id),
      matching: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == label,
      ),
    );
    expect(labelled('manta', 'Current picture'), findsOneWidget);
    expect(labelled('manta', 'New picture'), findsOneWidget);
    expect(labelled('eel', 'Current picture'), findsNothing);
    expect(labelled('eel', 'New picture'), findsOneWidget);
  });

  // Images are cached by path, which an edited file keeps.
  testWidgets('pictures are read anew each time the folder is', (tester) async {
    Future<Object> cacheKey() async {
      final image = tester.widget<Image>(
        find.descendant(of: row('eel'), matching: find.byType(Image)),
      );
      return image.image.obtainKey(ImageConfiguration.empty);
    }

    await pump(tester);
    final first = await cacheKey();
    await tester.tap(find.text('Ribbon Eel'));
    await tester.pump();
    expect(await cacheKey(), first, reason: 'ticking reads nothing again');

    await tester.pumpWidget(const SizedBox());
    await pump(tester);
    expect(await cacheKey(), isNot(first));
  });

  testWidgets('ticking changes how many covers are set', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Manta'));
    await tester.pump();
    expect(find.text('Set 3 covers'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cover_section_ready')));
    await tester.pump();
    expect(find.text('Set 1 cover'), findsOneWidget);
    expect(ticked(tester, 'octopus'), isFalse);

    await tester.tap(find.text('Manta'));
    await tester.pump();
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('cover_folder_set')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('another picture of the species can be chosen', (tester) async {
    await pump(tester);
    expect(find.text('Octopus vulgaris 1.jpg'), findsOneWidget);
    await tester.tap(
      find.byKey(ValueKey('cover_choice_${_in('Octopus vulgaris 2.jpg')}')),
    );
    await tester.pump();
    expect(find.text('Octopus vulgaris 2.jpg'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cover_folder_set')));
    await tester.pumpAndSettle();
    expect(adopter.calls, [
      ('octopus', 'Octopus vulgaris 2.jpg'),
      ('eel', 'Rhinomuraena quaesita.jpg'),
    ]);
  });

  testWidgets('a mouse drags the strip to pictures out of sight', (
    tester,
  ) async {
    String name(int i) => 'Octopus vulgaris ${'$i'.padLeft(2, '0')}.jpg';
    scan = (_) async => [for (var i = 0; i < 40; i++) _in(name(i))];
    await pump(tester);
    final last = find.byKey(ValueKey('cover_choice_${_in(name(39))}'));
    expect(last, findsNothing);
    await tester.drag(
      find.byKey(ValueKey('cover_choice_${_in(name(5))}')),
      const Offset(-3000, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(last, findsOneWidget);
  });

  testWidgets('focus shows over a picture, not behind it', (tester) async {
    await pump(tester);
    final choice = find.byKey(
      ValueKey('cover_choice_${_in('Octopus vulgaris 2.jpg')}'),
    );
    // The ink is painted on a Material of its own, which lies over the
    // picture: the InkWell holds no picture that would cover it.
    expect(
      find.descendant(of: choice, matching: find.byType(Image)),
      findsNothing,
    );
    final stack = find.ancestor(of: choice, matching: find.byType(Stack)).first;
    final children = tester.widget<Stack>(stack).children;
    bool holds(Widget child, Finder target) => find
        .descendant(of: find.byWidget(child), matching: target, matchRoot: true)
        .evaluate()
        .isNotEmpty;
    expect(
      children.indexWhere((c) => holds(c, find.byType(Image))),
      lessThan(children.indexWhere((c) => holds(c, choice))),
    );
    final material = tester.widget<Material>(
      find.ancestor(of: choice, matching: find.byType(Material)).first,
    );
    expect(material.type, MaterialType.transparency);
  });

  group('a folder with more files than one scan reads', () {
    const note =
        'Only the first 5,000 photos and videos were read. '
        'Choose a smaller folder for the rest.';

    testWidgets('says so over the matches', (tester) async {
      scan = (_) async => [
        _in('Mobula birostris.jpg'),
        for (var i = 1; i < maxScannedMediaFiles; i++) _in('$i.jpg'),
      ];
      await pump(tester);
      expect(find.text(note), findsOneWidget);
      expect(find.text('Manta'), findsOneWidget);
    });

    testWidgets('says so when only videos were read', (tester) async {
      scan = (_) async => [
        for (var i = 0; i < maxScannedMediaFiles; i++) _in('$i.mp4'),
      ];
      await pump(tester);
      expect(find.text('No photos in this folder'), findsOneWidget);
      expect(find.text(note), findsOneWidget);
    });

    testWidgets('a smaller one has no such note', (tester) async {
      await pump(tester);
      expect(find.text(note), findsNothing);
    });
  });

  testWidgets('a folder dialog that cannot open says so', (tester) async {
    pickError = StateError('no file chooser');
    await pump(tester, folder: null);
    await tester.tap(find.text('Choose a folder'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Choose a folder'), findsOneWidget);
  });

  testWidgets('shows progress, then what was set and what failed', (
    tester,
  ) async {
    adopter
      ..gate = Completer<void>()
      ..failing['Octopus vulgaris 1.jpg'] = const FileSystemException('gone')
      ..failing['Mobula birostris.jpg'] = StateError('no');
    await pump(tester);
    await tester.tap(find.text('Manta'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('cover_folder_set')));
    await tester.pump();
    expect(find.text('Setting 0 of 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('cover_folder_set')), findsNothing);

    adopter.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('1 cover set'), findsOneWidget);
    expect(find.text('2 files could not be used'), findsOneWidget);
    expect(find.text('Octopus vulgaris 1.jpg'), findsOneWidget);
    expect(find.text('The file could not be opened'), findsOneWidget);
    expect(find.text('Mobula birostris.jpg'), findsOneWidget);
    expect(find.text('The cover could not be set'), findsOneWidget);
  });

  testWidgets('a cover that changed meanwhile is named as kept', (
    tester,
  ) async {
    adopter.failing['Octopus vulgaris 1.jpg'] =
        const SpeciesCoverChangedException('octopus');
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('cover_folder_set')));
    await tester.pumpAndSettle();
    expect(find.text('1 cover set'), findsOneWidget);
    expect(
      find.text(
        "The species' cover changed since this list was made. "
        'Choose the folder again to review it.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the files that matched nothing open on a tap', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Matched no species (1)'));
    await tester.pump();
    expect(find.text('beach.jpg'), findsOneWidget);
  });

  testWidgets('no photos offers another folder', (tester) async {
    scan = (folder) async =>
        folder == 'other' ? [_in('Mobula birostris.jpg')] : const [];
    await pump(tester);
    expect(find.text('No photos in this folder'), findsOneWidget);
    await tester.tap(find.text('Choose another folder'));
    await tester.pumpAndSettle();
    expect(picks, 1);
    expect(find.text('Manta'), findsOneWidget);
  });

  testWidgets('cancelling the folder dialog changes nothing', (tester) async {
    picked = null;
    scan = (_) async => const [];
    await pump(tester);
    await tester.tap(find.text('Choose another folder'));
    await tester.pumpAndSettle();
    expect(find.text('No photos in this folder'), findsOneWidget);
  });

  testWidgets('an unreadable folder says so', (tester) async {
    scan = (_) async => throw const FileSystemException('denied');
    await pump(tester);
    expect(find.text('This folder could not be read'), findsOneWidget);
    expect(find.text('Choose another folder'), findsOneWidget);
  });

  testWidgets('no match explains how to name a file', (tester) async {
    scan = (_) async => [_in('beach.jpg')];
    await pump(tester);
    expect(
      find.text("No file name holds a species' scientific name"),
      findsOneWidget,
    );
    expect(find.textContaining('Octopus vulgaris.jpg'), findsOneWidget);
    expect(find.text('beach.jpg'), findsOneWidget);
    expect(find.byKey(const ValueKey('cover_folder_set')), findsNothing);
  });

  testWidgets('any other failure can be started again', (tester) async {
    scan = (_) async => throw StateError('broken');
    await pump(tester);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Choose another folder'), findsOneWidget);
  });

  testWidgets('opened with no folder it offers to choose one', (tester) async {
    await pump(tester, folder: null);
    await tester.tap(find.text('Choose a folder'));
    await tester.pumpAndSettle();
    expect(find.text('Ready to set (2)'), findsOneWidget);
  });

  group('at any size', () {
    for (final (size, scale) in [
      (const Size(360, 740), 1.0),
      (const Size(360, 740), 2.0),
      (const Size(1200, 900), 2.0),
    ]) {
      testWidgets('${size.width} wide at text scale $scale', (tester) async {
        catalogue = [
          _species(
            'long',
            'Southern Blue-spotted Ribbontail Fantail Ray',
            'Taeniura lymma',
          ),
        ];
        final name = 'AdobeStock_${'very_long_' * 12}taeniura lymma_042.jpg';
        scan = (_) async => [_in(name), _in('a $name')];
        await pump(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        expect(row('long'), findsOneWidget);
      });
    }

    testWidgets('only the rows on screen are built', (tester) async {
      String word(int i) => String.fromCharCodes([
        97 + i ~/ 676 % 26,
        97 + i ~/ 26 % 26,
        97 + i % 26,
      ]);
      catalogue = [
        for (var i = 0; i < 700; i++)
          _species('s$i', 'Fish $i', 'Genus ${word(i)}'),
      ];
      scan = (_) async => [
        for (var i = 0; i < 700; i++) _in('Genus ${word(i)}.jpg'),
      ];
      await pump(tester);
      expect(find.text('Set 700 covers'), findsOneWidget);
      expect(
        tester.widgetList(find.byType(SpeciesCoverFolderRow)).length,
        lessThan(50),
      );
    });
  });

  testWidgets('a long name is cut in the middle, keeping its end', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        child: const SizedBox(
          width: 200,
          child: MiddleEllipsisText('a_long_beginning_octopus_042.jpg'),
        ),
      ),
    );
    final text = tester.widget<Text>(find.byType(Text)).data!;
    expect(text, startsWith('a'));
    expect(text, contains('\u2026'));
    expect(text, endsWith('.jpg'));

    await tester.pumpWidget(
      testApp(child: const MiddleEllipsisText('short.jpg')),
    );
    expect(find.text('short.jpg'), findsOneWidget);
  });
}
