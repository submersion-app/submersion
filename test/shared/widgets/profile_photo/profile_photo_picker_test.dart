import 'dart:io' show FileSystemException;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:submersion/core/services/files/image_file_picker.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_crop_dialog.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_crop_mask.dart';
import 'package:submersion/core/services/images/profile_photo_codec.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_picker.dart';

import '../../../helpers/mock_file_picker_platform.dart';
import '../../../helpers/test_app.dart';

void main() {
  testWidgets('Contacts is hidden when no contactPhotoLoader is supplied', (
    tester,
  ) async {
    // allowContacts and contactPhotoLoader are separate parameters, so a
    // caller can ask for the option without supplying a way to fulfil it.
    // Offering it anyway would show a menu item that silently does nothing.
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => pickProfilePhoto(
              context: context,
              hasPhoto: false,
              allowContacts: true,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Choose from Contacts'), findsNothing);
  });

  testWidgets('Contacts is shown when a loader is supplied', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => pickProfilePhoto(
              context: context,
              hasPhoto: false,
              allowContacts: true,
              contactPhotoLoader: (_) async => Uint8List.fromList([1, 2, 3]),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Choose from Contacts'), findsOneWidget);
  });

  testWidgets('Remove Photo returns a removed result', (tester) async {
    ProfilePhotoResult? result;

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await pickProfilePhoto(
                context: context,
                hasPhoto: true,
                allowContacts: false,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Remove Photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(result, isNotNull);
    expect(result!.removed, isTrue);
    expect(result!.bytes, isNull);
  });

  testWidgets('a library pick runs through the crop dialog and returns bytes', (
    tester,
  ) async {
    // The complete happy path: source sheet, picker, crop dialog, encode.
    // Nothing else covers it end to end, because the real ImagePicker has no
    // Dart-side seam a fake can be injected through.
    final source = img.Image(width: 800, height: 600);
    img.fill(source, color: img.ColorRgb8(30, 140, 90));
    final bytes = Uint8List.fromList(img.encodeJpg(source, quality: 90));

    ProfilePhotoResult? result;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await pickProfilePhoto(
                context: context,
                hasPhoto: false,
                allowContacts: false,
                pickImageOverride: (source) async =>
                    (bytes: bytes, name: 'pick.jpg'),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Desktop host, so the sheet offers Choose File rather than a library.
    final libraryOption = find.text('Choose File').evaluate().isNotEmpty
        ? find.text('Choose File')
        : find.text('Choose from Library');
    await tester.tap(libraryOption);

    for (var i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    expect(find.text('Adjust Photo'), findsOneWidget);
    await tester.tap(find.text('Save'));

    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    expect(result, isNotNull);
    expect(result!.removed, isFalse);
    final out = img.decodeImage(result!.bytes!)!;
    expect(out.width, out.height, reason: 'the stored photo must be square');
    expect(out.width, lessThanOrEqualTo(512));
  });

  testWidgets('a caller can ask for a larger encode than the avatar', (
    tester,
  ) async {
    final source = img.Image(width: 2400, height: 1800);
    img.fill(source, color: img.ColorRgb8(30, 60, 160));
    final bytes = Uint8List.fromList(img.encodeJpg(source, quality: 90));

    ProfilePhotoResult? result;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await pickProfilePhoto(
                context: context,
                hasPhoto: false,
                allowContacts: false,
                encodeSpec: ImageEncodeSpec.stampSource,
                pickImageOverride: (source) async =>
                    (bytes: bytes, name: 'stamp.jpg'),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final libraryOption = find.text('Choose File').evaluate().isNotEmpty
        ? find.text('Choose File')
        : find.text('Choose from Library');
    await tester.tap(libraryOption);
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.tap(find.text('Save'));
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    final out = img.decodeImage(result!.bytes!)!;
    expect(out.width, out.height);
    expect(out.width, greaterThan(512));
    expect(out.width, lessThanOrEqualTo(1600));
  });

  testWidgets('a cancelled library pick returns null', (tester) async {
    ProfilePhotoResult? result;
    var completed = false;

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await pickProfilePhoto(
                context: context,
                hasPhoto: false,
                allowContacts: false,
                pickImageOverride: (source) async => null,
              );
              completed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final libraryOption = find.text('Choose File').evaluate().isNotEmpty
        ? find.text('Choose File')
        : find.text('Choose from Library');
    await tester.tap(libraryOption);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(completed, isTrue);
    expect(result, isNull);
    expect(find.text('Adjust Photo'), findsNothing);
  });

  testWidgets('choosing Contacts routes through the supplied loader', (
    tester,
  ) async {
    final source = img.Image(width: 400, height: 400);
    img.fill(source, color: img.ColorRgb8(200, 60, 60));
    final bytes = Uint8List.fromList(img.encodeJpg(source, quality: 90));
    var loaderCalls = 0;

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => pickProfilePhoto(
              context: context,
              hasPhoto: false,
              allowContacts: true,
              contactPhotoLoader: (_) async {
                loaderCalls++;
                return bytes;
              },
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Choose from Contacts'));
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    expect(loaderCalls, 1);
    expect(find.text('Adjust Photo'), findsOneWidget);
  });

  testWidgets('a picker that is denied the camera says so', (tester) async {
    ProfilePhotoResult? result;
    var completed = false;

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await pickProfilePhoto(
                context: context,
                hasPhoto: false,
                allowContacts: false,
                pickImageOverride: (source) async =>
                    throw PlatformException(code: 'camera_access_denied'),
              );
              completed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Take Photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(completed, isTrue);
    expect(result, isNull);
    expect(
      find.text(
        'The camera could not be opened. Please allow camera access in Settings.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a failing library pick is not reported as a camera problem', (
    tester,
  ) async {
    Object? error;

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              try {
                await pickProfilePhoto(
                  context: context,
                  hasPhoto: false,
                  allowContacts: false,
                  pickImageOverride: (source) async =>
                      throw PlatformException(code: 'read_failed'),
                );
              } catch (e) {
                error = e;
              }
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final libraryOption = find.text('Choose File').evaluate().isNotEmpty
        ? find.text('Choose File')
        : find.text('Choose from Library');
    await tester.tap(libraryOption);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.text(
        'The camera could not be opened. Please allow camera access in Settings.',
      ),
      findsNothing,
    );
    expect(
      find.text('The photo could not be opened. Try another one.'),
      findsOneWidget,
    );
    expect(error, isNull);
  });

  // Issue #5790: a phone's Choose from Files reads the image through the
  // file browser, never image_picker, and the crop dialog takes it from
  // there like a library pick.
  testWidgets('Choose from Files runs the picked file through the crop '
      'dialog', (tester) async {
    final source = img.Image(width: 800, height: 600);
    img.fill(source, color: img.ColorRgb8(30, 140, 90));
    final bytes = Uint8List.fromList(img.encodePng(source));
    final imageSources = <ImageSource>[];
    var filePicks = 0;

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => pickProfilePhoto(
              context: context,
              hasPhoto: false,
              allowContacts: false,
              pickImageOverride: (source) async {
                imageSources.add(source);
                return null;
              },
              pickFileOverride: () async {
                filePicks++;
                return (bytes: bytes, name: 'scan.png');
              },
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Choose from Files'));
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    expect(filePicks, 1);
    expect(imageSources, isEmpty);
    expect(find.text('Adjust Photo'), findsOneWidget);
  });

  testWidgets('a failing file browser is not reported as a camera problem', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => pickProfilePhoto(
              context: context,
              hasPhoto: false,
              allowContacts: false,
              pickFileOverride: () async =>
                  throw PlatformException(code: 'unknown_path'),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Choose from Files'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.text('The photo could not be opened. Try another one.'),
      findsOneWidget,
    );
    expect(find.text('Adjust Photo'), findsNothing);
  });

  testWidgets('a picked file that cannot be read says so rather than '
      'throwing', (tester) async {
    Object? error;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              try {
                await pickProfilePhoto(
                  context: context,
                  hasPhoto: false,
                  allowContacts: false,
                  pickFileOverride: () async =>
                      throw const FileSystemException('cannot read'),
                );
              } catch (e) {
                error = e;
              }
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Choose from Files'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(error, isNull);
    expect(
      find.text('The photo could not be opened. Try another one.'),
      findsOneWidget,
    );
  });

  // The crop dialog previews through the engine, which reads no TIFF on
  // Android, so the file browser does not offer one.
  testWidgets('Choose from Files offers only formats the crop preview can '
      'read', (tester) async {
    final original = FilePickerPlatform.instance;
    final picker = MockFilePickerPlatform();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = original);

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => pickProfilePhoto(
              context: context,
              hasPhoto: false,
              allowContacts: false,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Choose from Files'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(picker.lastPickType, FileType.custom);
    expect(picker.lastPickAllowedExtensions, kPlatformImageFileExtensions);
    expect(find.text('Adjust Photo'), findsNothing);
  });

  testWidgets('the crop dialog takes the mask the caller asks for (#5813)', (
    tester,
  ) async {
    final source = img.Image(width: 800, height: 600);
    img.fill(source, color: img.ColorRgb8(30, 140, 90));
    final bytes = Uint8List.fromList(img.encodeJpg(source, quality: 90));

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => pickProfilePhoto(
              context: context,
              hasPhoto: false,
              allowContacts: false,
              cropMask: const ProfilePhotoCropMask.roundedSquare(
                cornerFraction: 0.16,
              ),
              pickImageOverride: (source) async =>
                  (bytes: bytes, name: 'pick.jpg'),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final libraryOption = find.text('Choose File').evaluate().isNotEmpty
        ? find.text('Choose File')
        : find.text('Choose from Library');
    await tester.tap(libraryOption);
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    final mask = find.byKey(profilePhotoCropMaskKey);
    final side = tester.getSize(mask).width;
    final path = tester
        .widget<ClipPath>(mask)
        .clipper!
        .getClip(Size.square(side));
    // Inside the rounded square, outside the circle a default crop draws.
    expect(path.contains(Offset(side * 0.1, side * 0.1)), isTrue);

    await tester.tap(find.text('Cancel'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  });

  group('tagged photos', () {
    const label = 'Choose from Tagged Photos';

    /// Opens the sheet with [loader]; the returned list gets the result.
    Future<List<ProfilePhotoResult?>> open(
      WidgetTester tester, {
      Future<({Uint8List bytes, Rect? startFrame})?> Function(BuildContext)?
      loader,
    }) async {
      final results = <ProfilePhotoResult?>[];
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async => results.add(
                await pickProfilePhoto(
                  context: context,
                  hasPhoto: false,
                  allowContacts: false,
                  taggedPhotoLoader: loader,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return results;
    }

    testWidgets('are not offered without a loader', (tester) async {
      await open(tester);
      expect(find.text('Choose from Library'), findsOneWidget);
      expect(find.text(label), findsNothing);
    });

    testWidgets('are the first choice with one', (tester) async {
      await open(tester, loader: (_) async => null);
      expect(
        tester.getTopLeft(find.text(label)).dy,
        lessThan(tester.getTopLeft(find.text('Choose from Library')).dy),
      );
    });

    testWidgets('choosing none of them opens no crop', (tester) async {
      final results = await open(tester, loader: (_) async => null);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(results, [null]);
      expect(find.text('Adjust Photo'), findsNothing);
    });

    testWidgets('the crop opens on the part the photo came with', (
      tester,
    ) async {
      const frame = Rect.fromLTWH(0.7, 0.1, 0.2, 0.2);
      final source = img.Image(width: 400, height: 300);
      img.fill(source, color: img.ColorRgb8(0, 0, 255));
      img.fillRect(
        source,
        x1: 280,
        y1: 30,
        x2: 360,
        y2: 90,
        color: img.ColorRgb8(255, 0, 0),
      );
      final bytes = Uint8List.fromList(img.encodeJpg(source, quality: 95));
      final results = await open(
        tester,
        loader: (_) async => (bytes: bytes, startFrame: frame),
      );
      await tester.tap(find.text(label));
      Future<void> settle(int rounds) async {
        for (var i = 0; i < rounds; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 30));
        }
      }

      await settle(25);
      await tester.tap(find.text('Save'));
      await settle(30);

      final out = img.decodeImage(results.single!.bytes!)!;
      final centre = out.getPixel(out.width ~/ 2, out.height ~/ 2);
      expect(centre.r, greaterThan(200));
      expect(centre.b, lessThan(60));
    });
  });
}
