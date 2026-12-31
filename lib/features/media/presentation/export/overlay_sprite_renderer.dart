import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart' show Bidi;

import 'package:submersion/l10n/arb/app_localizations.dart';

/// A widget drawn off screen: its pixels and its laid-out size.
class RenderedSprite {
  const RenderedSprite(this.image, this.logicalSize);

  /// [logicalSize] times the pixel ratio it was drawn at. The caller
  /// disposes it.
  final ui.Image image;
  final Size logicalSize;
}

/// Draws [child] off screen (issue #5143): the export's overlay layers are
/// the viewer's own widgets, so an exported readout looks exactly like the
/// one on screen.
///
/// [child] is laid out loosely within [maxLogicalSize] from the top-left
/// and drawn at its own size, [pixelRatio] output pixels per logical one.
/// It gets the app's strings in [locale], [theme], and a plain text scale:
/// a burned-in overlay must not follow this device's accessibility text
/// size, which says nothing about where the file will be watched.
Future<RenderedSprite> renderOverlayWidget(
  Widget child, {
  required Size maxLogicalSize,
  required double pixelRatio,
  required Locale locale,
  required ThemeData theme,
}) async {
  final boundary = RenderRepaintBoundary();
  final view =
      ui.PlatformDispatcher.instance.implicitView ??
      ui.PlatformDispatcher.instance.views.first;
  final renderView = RenderView(
    view: view,
    child: RenderPositionedBox(alignment: Alignment.topLeft, child: boundary),
    configuration: ViewConfiguration(
      logicalConstraints: BoxConstraints.tight(maxLogicalSize),
      physicalConstraints: BoxConstraints.tight(maxLogicalSize * pixelRatio),
      devicePixelRatio: pixelRatio,
    ),
  );
  final pipelineOwner = PipelineOwner()..rootNode = renderView;
  renderView.prepareInitialFrame();
  final buildOwner = BuildOwner(focusManager: FocusManager());
  final measured = <RenderBox>[];
  final root = RenderObjectToWidgetAdapter<RenderBox>(
    container: boundary,
    child: MediaQuery(
      data: MediaQueryData(
        size: maxLogicalSize,
        devicePixelRatio: pixelRatio,
        textScaler: TextScaler.noScaling,
      ),
      child: Localizations(
        locale: locale,
        delegates: AppLocalizations.localizationsDelegates,
        // As the viewer lays out in this language.
        child: Directionality(
          textDirection: Bidi.isRtlLanguage(locale.languageCode)
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: Theme(
            data: theme,
            // The text style and ink the viewer's widgets get from the
            // Material around them, with nothing painted of its own.
            // Nothing between the boundary and the child that would fill the
            // room: the boundary takes the child's size, so only the child is
            // rasterised, never the whole output frame.
            child: Material(
              type: MaterialType.transparency,
              child: _Measured(measured: measured, child: child),
            ),
          ),
        ),
      ),
    ),
  ).attachToRenderTree(buildOwner);
  try {
    buildOwner
      ..buildScope(root)
      ..finalizeTree();
    pipelineOwner
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
    final size = measured.isEmpty ? Size.zero : measured.single.size;
    final whole = await boundary.toImage(pixelRatio: pixelRatio);
    if (size == boundary.size) return RenderedSprite(whole, size);
    // Cropped to the child, which sits at the top-left.
    try {
      final recorder = ui.PictureRecorder();
      final width = (size.width * pixelRatio).ceil();
      final height = (size.height * pixelRatio).ceil();
      Canvas(recorder).drawImage(whole, Offset.zero, Paint());
      final cropped = await recorder.endRecording().toImage(
        width.clamp(1, whole.width),
        height.clamp(1, whole.height),
      );
      return RenderedSprite(cropped, size);
    } finally {
      whole.dispose();
    }
  } finally {
    // Unmounts the element tree, so nothing it holds outlives the draw.
    buildOwner
      ..buildScope(
        root,
        () => root.update(
          RenderObjectToWidgetAdapter<RenderBox>(container: boundary),
        ),
      )
      ..finalizeTree();
    buildOwner.focusManager.dispose();
    // Hundreds of these for a long clip: let their layers go now, not at
    // the next collection.
    pipelineOwner
      ..rootNode = null
      ..dispose();
    renderView.dispose();
  }
}

/// Hands back the render box around the child, whose size is the
/// child's own.
class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({required this.measured, required super.child});

  final List<RenderBox> measured;

  @override
  RenderObject createRenderObject(BuildContext context) {
    final box = RenderProxyBox();
    measured.add(box);
    return box;
  }
}
