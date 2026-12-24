import 'package:equatable/equatable.dart';

/// A lake pack source's `license` text taken apart for display (issue
/// #6003): the licence's name, the link to its text and the note on what
/// was changed. The pack writes `<licence>, <licence url>; <changes>`, and
/// the link and the note are both optional ("Open Government Data (OGD),
/// free use with attribution" has neither).
class LakeSourceLicence extends Equatable {
  const LakeSourceLicence({required this.name, this.url, this.changes});

  /// Reads [license] as the pack writes it. The first https address anywhere
  /// in the text is the licence link (any other address stays in the text,
  /// so it is still shown); the text after the first `;` is the
  /// note on what was changed; what is left before it is the licence name.
  factory LakeSourceLicence.parse(String license) {
    final match = _url.firstMatch(license);
    Uri? url;
    var text = license;
    if (match != null) {
      final raw = match.group(0)!.replaceFirst(_urlTrail, '');
      final parsed = Uri.tryParse(raw);
      if (parsed != null && parsed.host.isNotEmpty) {
        url = parsed;
        text = license.replaceFirst(raw, '');
      }
    }
    final split = text.indexOf(';');
    final head = split < 0 ? text : text.substring(0, split);
    final tail = split < 0 ? '' : text.substring(split + 1);
    final name = _tidy(head);
    final changes = _tidy(tail);
    return LakeSourceLicence(
      name: name.isEmpty ? _tidy(license) : name,
      url: url,
      changes: changes.isEmpty ? null : changes,
    );
  }

  final String name;

  /// The licence text, when the pack names one.
  final Uri? url;

  /// What was done to the data ("modified: reprojected, resampled, tiled").
  final String? changes;

  static final _url = RegExp(r'https://[^\s;,]+', caseSensitive: false);

  /// Punctuation that closes the prose around a link, not part of it: a
  /// link in brackets or at the end of a sentence.
  static final _urlTrail = RegExp(r'[.)\]]+$');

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
  List<Object?> get props => [name, url, changes];
}
