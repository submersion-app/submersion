import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/presentation/export/overlay_sprite_renderer.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Export overlays are the viewer's widgets drawn off screen (issue #5143).
void main() {
  Future<List<int>> pixel(ui.Image image, int x, int y) async {
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final at = (y * image.width + x) * 4;
    return [for (var c = 0; c < 4; c++) data.getUint8(at + c)];
  }

  testWidgets('draws a widget at its own size times the pixel ratio', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final sprite = await renderOverlayWidget(
        const SizedBox(
          width: 20,
          height: 10,
          child: ColoredBox(color: Color(0xFFFF0000)),
        ),
        maxLogicalSize: const Size(200, 200),
        pixelRatio: 2,
        locale: const Locale('en'),
        theme: ThemeData(),
      );
      expect(sprite.logicalSize, const Size(20, 10));
      expect(sprite.image.width, 40);
      expect(sprite.image.height, 20);
      expect(await pixel(sprite.image, 5, 5), [255, 0, 0, 255]);
      sprite.image.dispose();
    });
  });

  testWidgets('leaves what the widget does not paint transparent', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final sprite = await renderOverlayWidget(
        Container(
          width: 20,
          height: 20,
          decoration: const BoxDecoration(
            color: Color(0xFF00FF00),
            shape: BoxShape.circle,
          ),
        ),
        maxLogicalSize: const Size(200, 200),
        pixelRatio: 1,
        locale: const Locale('en'),
        theme: ThemeData(),
      );
      expect((await pixel(sprite.image, 0, 0))[3], 0);
      expect(await pixel(sprite.image, 10, 10), [0, 255, 0, 255]);
      sprite.image.dispose();
    });
  });

  testWidgets('gives the widget the app\'s strings', (tester) async {
    await tester.runAsync(() async {
      String? read;
      final sprite = await renderOverlayWidget(
        Builder(
          builder: (context) {
            read = context.l10n.media_photoViewer_shareTooltip;
            return const SizedBox(width: 4, height: 4);
          },
        ),
        maxLogicalSize: const Size(20, 20),
        pixelRatio: 1,
        locale: const Locale('en'),
        theme: ThemeData(),
      );
      expect(read, isNotEmpty);
      sprite.image.dispose();
    });
  });

  testWidgets(
    'text takes the theme\'s style, as under the viewer\'s Material',
    (tester) async {
      await tester.runAsync(() async {
        TextStyle? style;
        final theme = ThemeData(fontFamily: 'Overlay Test Font');
        final sprite = await renderOverlayWidget(
          Builder(
            builder: (context) {
              style = DefaultTextStyle.of(context).style;
              return const SizedBox(width: 4, height: 4);
            },
          ),
          maxLogicalSize: const Size(20, 20),
          pixelRatio: 1,
          locale: const Locale('en'),
          theme: theme,
        );
        expect(style?.fontFamily, 'Overlay Test Font');
        sprite.image.dispose();
      });
    },
  );

  testWidgets('a small widget in a huge room is drawn at its own size only', (
    tester,
  ) async {
    await tester.runAsync(() async {
      // A 61 MP photo's room: drawing the whole of it per sprite would be a
      // frame past the GPU's texture limit and hundreds of MB.
      final sprite = await renderOverlayWidget(
        const SizedBox(
          width: 30,
          height: 10,
          child: ColoredBox(color: Color(0xFF0000FF)),
        ),
        maxLogicalSize: const Size(30000, 30000),
        pixelRatio: 1,
        locale: const Locale('en'),
        theme: ThemeData(),
      );
      expect(sprite.image.width, 30);
      expect(sprite.image.height, 10);
      sprite.image.dispose();
    });
  });

  testWidgets('a right-to-left locale lays out right to left', (tester) async {
    await tester.runAsync(() async {
      TextDirection? direction;
      final sprite = await renderOverlayWidget(
        Builder(
          builder: (context) {
            direction = Directionality.of(context);
            return const SizedBox(width: 4, height: 4);
          },
        ),
        maxLogicalSize: const Size(20, 20),
        pixelRatio: 1,
        locale: const Locale('ar'),
        theme: ThemeData(),
      );
      expect(direction, TextDirection.rtl);
      sprite.image.dispose();
    });
  });
}
