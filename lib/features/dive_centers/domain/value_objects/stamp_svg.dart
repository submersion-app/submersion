import 'dart:convert';

import 'package:xml/xml.dart';

/// A dive center's stamp as an SVG document the app may draw (issue #6013).
///
/// A stamp can reach this device by sync, restore or a hand-edited database,
/// so it is never drawn as stored. [parse] accepts only the subset the stamp
/// vectorizer writes: one `<svg>` in the SVG namespace with a numeric
/// `viewBox`, holding `<path>` elements with straight-line path data, one
/// `#rrggbb` fill shared by every path and an optional fill rule. Anything
/// else (scripts, links, styles, images, comments, entities, curves, a second
/// colour) makes the whole document invalid.
class StampSvg {
  const StampSvg._({
    required this.source,
    required this.viewBox,
    required this.inkColor,
  });

  /// The largest document accepted, in UTF-8 bytes.
  static const maxBytes = 64 * 1024;

  static const svgNamespace = 'http://www.w3.org/2000/svg';

  /// The document as stored.
  final String source;

  /// The drawing's own coordinate box.
  final ({double minX, double minY, double width, double height}) viewBox;

  /// The ink as an opaque ARGB value.
  final int inkColor;

  static final _pathData = RegExp(r'^[MLZmlz0-9eE.,+\-\s]+$');
  static final _hexColour = RegExp(r'^#[0-9a-fA-F]{6}$');
  static const _fillRules = {'evenodd', 'nonzero'};
  static const _rootAttributes = {'xmlns', 'viewBox'};
  static const _pathAttributes = {'d', 'fill', 'fill-rule'};

  /// The stamp in [source], or null when it is not a document the vectorizer
  /// could have written.
  static StampSvg? parse(String source) {
    if (source.isEmpty || utf8.encode(source).length > maxBytes) return null;
    // Doctypes, entities, comments, CDATA and processing instructions all
    // start like this; the vectorizer writes none of them.
    if (source.contains('<!') || source.contains('<?')) return null;

    final XmlDocument document;
    try {
      document = XmlDocument.parse(source);
    } on XmlException {
      return null;
    }

    final root = document.rootElement;
    if (root.name.qualified != 'svg') return null;
    if (root.getAttribute('xmlns') != svgNamespace) return null;
    if (!_onlyAttributes(root, _rootAttributes)) return null;

    final viewBox = _parseViewBox(root.getAttribute('viewBox'));
    if (viewBox == null) return null;

    String? fill;
    var paths = 0;
    for (final node in root.children) {
      if (node is XmlText && node.value.trim().isEmpty) continue;
      if (node is! XmlElement || node.name.qualified != 'path') return null;
      if (node.children.isNotEmpty) return null;
      if (!_onlyAttributes(node, _pathAttributes)) return null;

      final d = node.getAttribute('d');
      if (d == null || !_pathData.hasMatch(d)) return null;
      final pathFill = node.getAttribute('fill');
      if (pathFill == null || !_hexColour.hasMatch(pathFill)) return null;
      if (fill != null && pathFill.toLowerCase() != fill) return null;
      fill = pathFill.toLowerCase();
      final rule = node.getAttribute('fill-rule');
      if (rule != null && !_fillRules.contains(rule)) return null;
      paths++;
    }
    if (paths == 0 || fill == null) return null;

    return StampSvg._(
      source: source,
      viewBox: viewBox,
      inkColor: 0xFF000000 | int.parse(fill.substring(1), radix: 16),
    );
  }

  /// This stamp drawn in [argb] instead, an opaque colour.
  StampSvg withInk(int argb) {
    final hex = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
    return StampSvg._(
      source: source.replaceAll(_fillAttribute, 'fill="#$hex"'),
      viewBox: viewBox,
      inkColor: 0xFF000000 | (argb & 0xFFFFFF),
    );
  }

  static final _fillAttribute = RegExp('fill="#[0-9a-fA-F]{6}"');

  static bool _onlyAttributes(XmlElement element, Set<String> allowed) =>
      element.attributes.every((a) => allowed.contains(a.name.qualified));

  static ({double minX, double minY, double width, double height})?
  _parseViewBox(String? value) {
    if (value == null) return null;
    final parts = value.trim().split(RegExp(r'[\s,]+'));
    if (parts.length != 4) return null;
    final numbers = parts.map(double.tryParse).toList();
    if (numbers.any((n) => n == null || !n.isFinite)) return null;
    final [minX, minY, width, height] = numbers.cast<double>();
    if (width <= 0 || height <= 0) return null;
    return (minX: minX, minY: minY, width: width, height: height);
  }
}
