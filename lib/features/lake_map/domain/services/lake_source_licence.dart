import 'package:equatable/equatable.dart';

/// A lake pack source's `license` text taken apart for display (issue
/// #6003): the licence's name, the links to its text and the note on what
/// was changed. The pack writes `<licence>, <licence url>; <changes>`, and
/// the link and the note are both optional ("Open Government Data (OGD),
/// free use with attribution" has neither). A licence whose publisher left
/// the version open names a text for each candidate.
class LakeSourceLicence extends Equatable {
  const LakeSourceLicence({
    required this.name,
    this.urls = const [],
    this.changes,
  });

  /// Reads [license] as the pack writes it. The text after the first `;` is
  /// the note on what was changed. The https addresses before it are the
  /// licence links, and what is left there is the licence name; without one
  /// the first address of the note is the link. Any other address stays in
  /// the text, so it is still shown.
  factory LakeSourceLicence.parse(String license) {
    final split = license.indexOf(';');
    var head = split < 0 ? license : license.substring(0, split);
    var tail = split < 0 ? '' : license.substring(split + 1);
    // Keyed by the address as written, so one given twice is one link.
    final links = _linksIn(head);
    if (links.isNotEmpty) {
      head = _without(head, links.keys);
    } else if (_linksIn(tail).entries.firstOrNull case final link?) {
      links[link.key] = link.value;
      tail = tail.replaceFirst(link.key, '');
    }
    final name = _tidy(head);
    final changes = _tidy(tail);
    return LakeSourceLicence(
      name: name.isEmpty ? _tidy(license) : name,
      urls: List.unmodifiable(links.values),
      changes: changes.isEmpty ? null : changes,
    );
  }

  final String name;

  /// The licence texts the pack names, in its order.
  final List<Uri> urls;

  /// The licence text, when the pack names exactly one: with several, none
  /// of them stands for the licence.
  Uri? get url => urls.length == 1 ? urls.single : null;

  /// What was done to the data ("modified: reprojected, resampled, tiled").
  final String? changes;

  static final _url = RegExp(r'https://[^\s;,]+', caseSensitive: false);

  /// Punctuation that closes the prose around a link, not part of it: a
  /// link in brackets or at the end of a sentence.
  static final _urlTrail = RegExp(r'[.)\]]+$');

  /// The https addresses in [text], by how they are written there.
  static Map<String, Uri> _linksIn(String text) => {
    for (final match in _url.allMatches(text))
      if (match.group(0)!.replaceFirst(_urlTrail, '') case final raw)
        if (Uri.tryParse(raw) case final uri? when uri.host.isNotEmpty)
          raw: uri,
  };

  /// [text] without [addresses]; the longest go first, since one may start
  /// with another.
  static String _without(String text, Iterable<String> addresses) =>
      (addresses.toList()..sort((a, b) => b.length.compareTo(a.length))).fold(
        text,
        (left, address) => left.replaceAll(address, ''),
      );

  /// Drops what a removed link leaves behind (empty brackets, ", ;",
  /// ", ,", a lone full stop) and the spaces around the text.
  static String _tidy(String text) => text
      .replaceAll(RegExp(r'\s*\(\s*\)'), '')
      .replaceAll(RegExp(r'\s+\.$'), '')
      .replaceAll(RegExp(r'\s*,\s*(?=,|;|$)'), '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim()
      .replaceFirst(RegExp(r'^[,;]\s*'), '');

  @override
  List<Object?> get props => [name, urls, changes];
}
