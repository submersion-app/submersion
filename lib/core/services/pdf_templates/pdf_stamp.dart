import 'dart:math' as math;

import 'package:pdf/pdf.dart';
// PdfGraphics.drawXObject takes a PdfFormXObject, which the package does not
// export.
// ignore: implementation_imports
import 'package:pdf/src/pdf/obj/formxobject.dart';
// ignore: implementation_imports
import 'package:pdf/src/pdf/obj/graphic_stream.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:submersion/features/dive_centers/domain/value_objects/stamp_svg.dart';

/// A dive center's stamp in a PDF: its outlines are written to the file once
/// and every page showing it refers to them (issue #6013).
///
/// A traced stamp is 10 to 64 KB of outlines. Drawn afresh on each page it
/// would add tens of megabytes to the logbook of a diver with thousands of
/// dives, so one [PdfStamp] is shared by all of a center's dives.
class PdfStamp {
  PdfStamp(this._stamp);

  /// The stamp in [source], or null when there is none or it is not a valid
  /// stamp document: one can arrive by sync or restore, so it is checked
  /// here before it is drawn.
  static PdfStamp? tryParse(String? source) {
    final stamp = source == null ? null : StampSvg.parse(source);
    return stamp == null ? null : PdfStamp(stamp);
  }

  final StampSvg _stamp;

  _StampForm? _form;

  /// The stamp's proportions, in units of its own.
  double get width => _stamp.viewBox.width;
  double get height => _stamp.viewBox.height;

  /// The stamp, fitted and centred in the space it is given.
  pw.Widget widget() => _StampImage(this);

  /// The drawing in [context]'s document, made the first time a page needs
  /// it.
  _StampForm _formIn(pw.Context context) {
    final made = _form;
    if (made != null && identical(made.pdfDocument, context.document)) {
      return made;
    }
    final form = _StampForm(context.document);
    pw.Widget.draw(
      pw.Center(child: pw.SvgImage(svg: _stamp.source)),
      context: context.copyWith(canvas: PdfGraphics(form, form.buf)),
      constraints: const pw.BoxConstraints.tightFor(
        width: _StampForm.side,
        height: _StampForm.side,
      ),
      offset: PdfPoint.zero,
    );
    return _form = form;
  }
}

/// A drawing pages refer to instead of repeating it.
class _StampForm extends PdfFormXObject with PdfGraphicStream {
  _StampForm(super.pdfDocument);

  /// The square a form is drawn in, the default `/BBox` of [PdfFormXObject].
  static const side = 1000.0;
}

class _StampImage extends pw.Widget {
  _StampImage(this.stamp);

  final PdfStamp stamp;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) {
    box = PdfRect.fromPoints(PdfPoint.zero, constraints.biggest);
  }

  @override
  void paint(pw.Context context) {
    super.paint(context);
    final space = box!;
    final side = math.min(space.width, space.height);
    final form = stamp._formIn(context);
    context.canvas.drawXObject(
      form,
      space.left + (space.width - side) / 2,
      space.bottom + (space.height - side) / 2,
      w: side,
      h: side,
    );
    // The package lists the form in the page's resources without the slash a
    // PDF name starts with. Apple's reader refuses such a page.
    context.page.xObjects
      ..remove(form.name)
      ..['/${form.name}'] = form;
  }
}
