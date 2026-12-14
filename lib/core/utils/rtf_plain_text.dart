import 'package:submersion/core/utils/rtf_code_pages.dart';

/// What every RTF document starts with. Control words are case-sensitive,
/// so this is matched exactly.
const _rtfStart = r'{\rtf';

/// Whether [text] holds an RTF document anywhere in it.
bool containsRtf(String text) => text.contains(_rtfStart);

/// [text] with every RTF document in it replaced by its plain text, and the
/// text around each kept as it is.
///
/// Diving Log stores its comments as RTF, and the importer joins a comment
/// to lines of its own ("Water type: ...", "Suit: ..."), so a stored note can
/// carry a document in the middle of other text (issue #5754). Returns
/// [text] itself when it holds no RTF. Applying it twice changes nothing
/// more, since the plain text it writes holds no document.
String replaceEmbeddedRtf(String text) {
  var start = text.indexOf(_rtfStart);
  if (start < 0) return text;
  final out = StringBuffer();
  var from = 0;
  while (start >= 0) {
    out.write(text.substring(from, start));
    final end = _documentEnd(text, start);
    out.write(rtfToPlainText(text.substring(start, end)));
    from = end;
    start = text.indexOf(_rtfStart, from);
  }
  out.write(text.substring(from));
  return out.toString();
}

/// The plain text of the RTF document [rtf], trimmed: paragraphs and line
/// breaks become newlines, `\'hh` bytes are read in the code page of the
/// document or of the current font, and `\uN` characters replace their
/// fallbacks. Formatting, tables of fonts, colours and styles, pictures and
/// field instructions are dropped.
///
/// Returns [rtf] unchanged when it is not an RTF document. A truncated
/// document reads as far as it goes; nothing here throws.
String rtfToPlainText(String rtf) {
  if (!rtf.startsWith(_rtfStart)) return rtf;
  return _RtfReader(rtf).read().trim();
}

/// The index just past the brace that closes the group opened at [start],
/// or the end of [text] when the group is never closed.
int _documentEnd(String text, int start) {
  var depth = 0;
  for (var i = start; i < text.length; i++) {
    switch (text[i]) {
      case r'\':
        // `\binN` is followed by N bytes of raw data, any of which may be a
        // brace; the reader skips them, so the boundary scan does too.
        final bin = _binWord.matchAsPrefix(text, i);
        if (bin != null) {
          final length = int.tryParse(bin.group(1)!) ?? 0;
          i = bin.end + (length > 0 ? length : 0) - 1;
          continue;
        }
        // An escaped brace or backslash is text, not structure.
        i++;
      case '{':
        depth++;
      case '}':
        depth--;
        if (depth == 0) return i + 1;
    }
  }
  return text.length;
}

/// `\binN` and its one delimiting space, at a backslash.
final _binWord = RegExp(r'\\bin(-?\d+) ?');

/// Destinations whose content is not part of the text.
const _ignoredDestinations = {
  'annotation',
  'atnauthor',
  'atnid',
  'author',
  'bkmkend',
  'bkmkstart',
  'colorschememapping',
  'colortbl',
  'comment',
  'datastore',
  'defchp',
  'defpap',
  'docvar',
  'falt',
  'filetbl',
  'fldinst',
  'footer',
  'footerf',
  'footerl',
  'footerr',
  'footnote',
  'generator',
  'header',
  'headerf',
  'headerl',
  'headerr',
  'info',
  'latentstyles',
  'listoverridetable',
  'listtable',
  'mmathPr',
  'nonshppict',
  'object',
  'objdata',
  'operator',
  'panose',
  'pgdsctbl',
  'pict',
  'pn',
  'revtbl',
  'rsidtbl',
  'shpinst',
  'stylesheet',
  'subject',
  'template',
  'themedata',
  'title',
  'userprops',
  'wgrffmtfilter',
  'xmlnstbl',
  'xmlopen',
};

/// Control words that stand for a character.
const _symbolWords = {
  'par': '\n',
  'line': '\n',
  'sect': '\n',
  'page': '\n',
  'row': '\n',
  'tab': '\t',
  'cell': '\t',
  'emdash': '\u2014',
  'endash': '\u2013',
  'emspace': '\u2003',
  'enspace': '\u2002',
  'qmspace': '\u2005',
  'bullet': '\u2022',
  'lquote': '\u2018',
  'rquote': '\u2019',
  'ldblquote': '\u201c',
  'rdblquote': '\u201d',
};

/// The state a group inherits from its parent and loses at its close.
class _Group {
  const _Group({
    this.skip = false,
    this.hidden = false,
    this.inFontTable = false,
    this.unicodeSkip = 1,
    this.font,
  });

  /// Inside a destination whose content is not text.
  final bool skip;

  /// Inside a run marked hidden (`\v`), which a reader does not see.
  final bool hidden;
  final bool inFontTable;
  final int unicodeSkip;
  final int? font;

  /// Whether text here is part of what the reader sees.
  bool get visible => !skip && !hidden;

  _Group copyWith({
    bool? skip,
    bool? hidden,
    bool? inFontTable,
    int? unicodeSkip,
    int? font,
    bool clearFont = false,
  }) => _Group(
    skip: skip ?? this.skip,
    hidden: hidden ?? this.hidden,
    inFontTable: inFontTable ?? this.inFontTable,
    unicodeSkip: unicodeSkip ?? this.unicodeSkip,
    font: clearFont ? null : (font ?? this.font),
  );
}

class _RtfReader {
  _RtfReader(this._rtf);

  final String _rtf;
  final _out = StringBuffer();
  final _stack = <_Group>[];
  var _group = const _Group();
  var _i = 0;
  var _codePage = 1252;
  int? _defaultFont;
  final _fontCodePages = <int, int>{};

  /// Fallback characters still to drop after a `\uN`.
  var _pendingSkip = 0;

  /// The font whose `\fcharset` the font table is reading.
  int? _tableFont;

  String read() {
    while (_i < _rtf.length) {
      final c = _rtf[_i++];
      switch (c) {
        case '{':
          _pendingSkip = 0;
          // The group starts with its parent's state; immutable, so the
          // parent's own copy on the stack is never touched.
          _stack.add(_group);
        case '}':
          _pendingSkip = 0;
          if (_stack.isEmpty) return _out.toString();
          _group = _stack.removeLast();
        case r'\':
          _control();
        case '\r' || '\n':
          // A line break in the source is not part of the text.
          continue;
        default:
          _text(c);
      }
    }
    return _out.toString();
  }

  void _text(String c) {
    if (_pendingSkip > 0) {
      _pendingSkip--;
      return;
    }
    if (_group.visible) _out.write(c);
  }

  void _control() {
    if (_i >= _rtf.length) return;
    final c = _rtf[_i];
    if (!_isLetter(c.codeUnitAt(0))) {
      _i++;
      _symbol(c);
      return;
    }
    final wordStart = _i;
    while (_i < _rtf.length && _isLetter(_rtf.codeUnitAt(_i))) {
      _i++;
    }
    final word = _rtf.substring(wordStart, _i);
    final numberStart = _i;
    if (_i < _rtf.length && _rtf[_i] == '-') _i++;
    while (_i < _rtf.length && _isDigit(_rtf.codeUnitAt(_i))) {
      _i++;
    }
    final param = int.tryParse(_rtf.substring(numberStart, _i));
    // One space ends a control word and belongs to it, not to the text.
    if (_i < _rtf.length && _rtf[_i] == ' ') _i++;
    _word(word, param);
  }

  void _symbol(String c) {
    switch (c) {
      case r'\' || '{' || '}':
        _text(c);
      case "'":
        final hex = _i + 2 <= _rtf.length ? _rtf.substring(_i, _i + 2) : '';
        // Exactly two hex digits: int.tryParse would also take a sign, and
        // a negative byte has no character.
        if (!_hexByte.hasMatch(hex)) return;
        _i += 2;
        _text(_decodeByte(int.parse(hex, radix: 16)));
      case '~':
        _text('\u00a0');
      case '_':
        _text('\u2011');
      case '*':
        _group = _group.copyWith(skip: true);
      case '\r' || '\n':
        _text('\n');
    }
  }

  void _word(String word, int? param) {
    if (_group.inFontTable) {
      if (word == 'f') _tableFont = param;
      if (word == 'fcharset' && _tableFont != null && param != null) {
        final page = rtfCharsetCodePages[param];
        if (page != null) _fontCodePages[_tableFont!] = page;
      }
      return;
    }
    if (_ignoredDestinations.contains(word)) {
      _group = _group.copyWith(skip: true);
      return;
    }
    final symbol = _symbolWords[word];
    if (symbol != null) {
      _text(symbol);
      return;
    }
    switch (word) {
      case 'fonttbl':
        _group = _group.copyWith(skip: true, inFontTable: true);
      case 'ansicpg' when param != null:
        _codePage = param;
      case 'deff':
        _defaultFont = param;
      case 'f':
        _group = _group.copyWith(font: param, clearFont: param == null);
      case 'v':
        // `\v0` ends a hidden run, `\v` starts one.
        _group = _group.copyWith(hidden: param != 0);
      case 'plain':
        // Resets character formatting: the font, and a hidden run.
        _group = _group.copyWith(clearFont: true, hidden: false);
      case 'uc' when param != null && param >= 0:
        _group = _group.copyWith(unicodeSkip: param);
      case 'u' when param != null:
        // RTF writes a code unit as a signed 16-bit number. Anything that
        // is no character at all is dropped rather than thrown on, so one
        // malformed note cannot stop an import or the v445 upgrade.
        final unit = param < 0 ? param + 0x10000 : param;
        if (_group.visible && unit >= 0 && unit <= 0x10ffff) {
          _out.writeCharCode(unit);
        }
        _pendingSkip = _group.unicodeSkip;
      case 'bin' when param != null && param > 0:
        _i = (_i + param).clamp(0, _rtf.length);
    }
  }

  String _decodeByte(int byte) {
    if (byte < 0x80) return String.fromCharCode(byte);
    final font = _group.font ?? _defaultFont;
    final page = _fontCodePages[font] ?? _codePage;
    final table = rtfCodePageHighHalves[page] ?? rtfCodePageHighHalves[1252]!;
    return table[byte - 0x80];
  }

  static final _hexByte = RegExp(r'^[0-9a-fA-F]{2}$');

  static bool _isLetter(int unit) =>
      (unit >= 0x41 && unit <= 0x5a) || (unit >= 0x61 && unit <= 0x7a);

  static bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;
}
