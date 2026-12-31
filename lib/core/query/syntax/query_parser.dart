import 'package:submersion/core/query/domain/query_error_code.dart';

import 'package:submersion/core/query/domain/query_errors.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/registry/query_entity.dart';
import 'package:submersion/core/query/registry/query_field.dart';
import 'package:submersion/core/query/registry/query_registry.dart';
import 'package:submersion/core/query/registry/query_relation.dart';
import 'package:submersion/core/query/syntax/date_grammar.dart';
import 'package:submersion/core/query/syntax/query_parse_context.dart';
import 'package:submersion/core/query/syntax/query_plain_words.dart';
import 'package:submersion/core/query/syntax/query_suggestions.dart';
import 'package:submersion/core/query/syntax/query_tokenizer.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';

export 'package:submersion/core/query/domain/query_errors.dart'
    show ParseFailure, ParseOk, ParseResult;
export 'package:submersion/core/query/syntax/query_parse_context.dart';

class _Abort implements Exception {
  final QueryError error;
  _Abort(this.error);
}

/// Words the parser reads as syntax; the printer quotes text equal to one.
const Set<String> kQueryKeywords = {
  'and',
  'or',
  'not',
  'in',
  'between',
  'none',
  'any',
  'true',
  'false',
};

const _operatorSymbols = {'=', '!=', '<', '<=', '>', '>=', '~', ':', '['};

/// What a diver writes after `is` for a missing value before they learn
/// `:none` (#3810). `set` is the one word that says the opposite.
const _emptyWords = {'blank', 'null', 'empty', 'none', 'unset'};

/// Recursive-descent parser for the typed syntax (spec Unit 2). Returns a
/// tree or a positioned [ParseFailure]; never throws to the caller.
class QueryParser {
  final QueryRegistry registry;
  final QueryEntity root;
  final ParseContext context;

  QueryParser(this.registry, this.root, this.context);

  late List<Token> _tokens;
  int _pos = 0;

  /// The entity a path is resolved against; a scoped group pushes its
  /// relation's target while parsing the bracketed inner query.
  late List<QueryEntity> _scope;

  /// Relation hops the open scoped groups already crossed.
  int _hopDepth = 0;

  ParseResult parse(String text) {
    try {
      _tokens = tokenize(text);
    } on TokenizeException catch (e) {
      return ParseFailure(
        QueryError(e.code, args: e.args, offset: e.offset, length: 1),
      );
    }
    _pos = 0;
    _scope = [root];
    _hopDepth = 0;
    try {
      if (_peek.kind == TokenKind.end) return const ParseOk(null);
      final node = _or();
      if (_peek.kind != TokenKind.end) {
        throw _Abort(
          _err(
            QueryErrorCode.unexpectedToken,
            _peek,
            args: {'text': _peek.text},
          ),
        );
      }
      return ParseOk(node);
    } on _Abort catch (a) {
      return ParseFailure(a.error);
    }
  }

  Token get _peek => _tokens[_pos];
  Token _next() => _tokens[_pos++];
  QueryEntity get _entity => _scope.last;

  QueryError _err(
    QueryErrorCode code,
    Token at, {
    Map<String, String> args = const {},
    List<String> suggestions = const [],
  }) => QueryError(
    code,
    args: args,
    offset: at.offset,
    length: at.length == 0 ? 1 : at.length,
    suggestions: suggestions,
  );

  bool _isKeyword(Token t, String kw) =>
      t.kind == TokenKind.word && t.text.toLowerCase() == kw;
  bool _isSymbol(Token t, String s) =>
      t.kind == TokenKind.symbol && t.text == s;

  QueryNode _or() {
    final parts = [_and()];
    while (_isKeyword(_peek, 'or') || _isSymbol(_peek, '|')) {
      _next();
      parts.add(_and());
    }
    return parts.length == 1 ? parts.first : OrNode(parts);
  }

  bool _startsPrimary(Token t) =>
      (t.kind == TokenKind.word &&
          !_isKeyword(t, 'or') &&
          !_isKeyword(t, 'and')) ||
      t.kind == TokenKind.quoted ||
      t.kind == TokenKind.number ||
      _isSymbol(t, '(') ||
      _isSymbol(t, '-');

  QueryNode _and() {
    final parts = <QueryNode>[];
    final fillers = <int>{};
    void readTerm() {
      final first = _peek;
      final from = _pos;
      final part = _not();
      if (_pos == from + 1 && _isFiller(first)) fillers.add(parts.length);
      parts.add(part);
    }

    readTerm();
    while (true) {
      if (_isKeyword(_peek, 'and') || _isSymbol(_peek, '&')) {
        _next();
        // Half way through `between 2018 and 2020`, not a broken condition.
        if (_entity.plainWords != null && _peek.kind == TokenKind.end) break;
        readTerm();
      } else if (_startsPrimary(_peek)) {
        readTerm();
      } else if (_entity.plainWords != null && _isSymbol(_peek, ',')) {
        _next();
      } else {
        break;
      }
    }
    final kept = [
      for (final (i, part) in parts.indexed)
        if (!fillers.contains(i)) part,
    ];
    final terms = kept.isEmpty ? parts : kept;
    return terms.length == 1 ? terms.first : AndNode(terms);
  }

  /// Whether [t] is a bare word that only joins a sentence (`with`, `the`).
  bool _isFiller(Token t) =>
      _entity.plainWords != null &&
      t.kind == TokenKind.word &&
      isFillerWord(t.text, context.language);

  QueryNode _not() {
    if (_isKeyword(_peek, 'not') || _isSymbol(_peek, '-')) {
      _next();
      return NotNode(_not());
    }
    return _primary();
  }

  QueryNode _primary() {
    final t = _peek;
    if (_isSymbol(t, '(')) {
      _next();
      final inner = _or();
      if (!_isSymbol(_peek, ')')) {
        throw _Abort(_err(QueryErrorCode.expectedCloseParen, _peek));
      }
      _next();
      return inner;
    }
    if (t.kind == TokenKind.quoted) {
      _next();
      final words = t.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
      if (words.isEmpty) throw _Abort(_err(QueryErrorCode.emptyText, t));
      return TextNode(words.toList());
    }
    if (_entity.plainWords case final reading?) {
      final phrase = _plainPhrase(t, reading);
      if (phrase != null) return phrase;
    }
    if (t.kind == TokenKind.number) {
      _next();
      return TextNode([t.text]);
    }
    if (t.kind == TokenKind.word) {
      if (_operatorFollows(t) || _presenceFollows(t)) {
        return _condition();
      }
      _next();
      return TextNode([t.text]);
    }
    throw _Abort(_err(QueryErrorCode.expectedConditionOrText, t));
  }

  /// The date phrase or multi-word label starting at [t], or null. A word
  /// that starts a condition is left to the condition.
  QueryNode? _plainPhrase(Token t, PlainWordReading reading) {
    if (t.kind != TokenKind.word && t.kind != TokenKind.number) return null;
    if (_operatorFollows(t) || _presenceFollows(t)) return null;
    if (readDatePhrase(_tokens, _pos, context) case (
      :final range,
      :final length,
    )) {
      _pos += length;
      return _dateRangeNode(
        FieldPath([reading.dateField]),
        QueryOp.eq,
        range,
        t,
      );
    }
    final label = readLabelPhrase(_tokens, _pos, reading.isPhrase);
    if (label == null) return null;
    final words = [
      for (final token in _tokens.sublist(_pos, _pos + label)) token.text,
    ];
    _pos += label;
    return TextNode(words);
  }

  /// Whether an operator follows [word]. `in` and `between` are also words a
  /// diver types in a sentence (#3457), so they count only where they can
  /// mean the operator: `ressel in 2018` stays plain words, `date in 2018`
  /// and `dpeth in [5]` do not, the last so a mistyped field keeps its
  /// suggestion.
  bool _operatorFollows(Token word) {
    final after = _tokens[_pos + 1];
    if (_isKeyword(after, 'in')) {
      return _isSymbol(_tokens[_pos + 2], '[') ||
          _resolve(word).field?.type == FieldType.date;
    }
    if (_isKeyword(after, 'between')) {
      return _resolve(word).field?.ops.contains(QueryOp.between) ?? false;
    }
    return after.kind == TokenKind.symbol &&
        _operatorSymbols.contains(after.text);
  }

  PathResolution _resolve(Token word) =>
      resolvePath(registry, _entity, FieldPath(word.text.split('.')));

  /// Whether [word] starts `trip is blank`. It must name a field or relation:
  /// `boat is empty` stays three words of free text.
  bool _presenceFollows(Token word) =>
      _presencePhraseAt(_pos + 1) != null && _resolve(word).error == null;

  /// The spoken form of `:none` or `:any` starting at token [at] (`is blank`,
  /// `is not set`): what it means, how many tokens it spans and its last
  /// word, or null when the tokens there are not one.
  ({QueryOp op, int length, Token word})? _presencePhraseAt(int at) {
    if (!_isKeyword(_tokens[at], 'is')) return null;
    final negated = _isKeyword(_tokens[at + 1], 'not');
    final word = _tokens[at + (negated ? 2 : 1)];
    if (word.kind != TokenKind.word) return null;
    final text = word.text.toLowerCase();
    if (text != 'set' && !_emptyWords.contains(text)) return null;
    final saysEmpty = text != 'set';
    return (
      op: saysEmpty != negated ? QueryOp.isEmpty : QueryOp.isSet,
      length: negated ? 3 : 2,
      word: word,
    );
  }

  QueryNode _condition() {
    final pathTok = _next();
    final typed = FieldPath(pathTok.text.split('.'));
    final res = resolvePath(registry, _entity, typed);
    if (res.error != null) {
      final seg = res.errorSegment ?? 0;
      final segOffset =
          pathTok.offset +
          typed.segments.take(seg).fold<int>(0, (n, s) => n + s.length + 1);
      throw _Abort(
        QueryError(
          res.error!.code,
          args: res.error!.args,
          offset: segOffset,
          length: typed.segments[seg].length,
          suggestions: res.error!.suggestions,
        ),
      );
    }
    // The tree holds canonical keys, whatever alias was typed.
    final path = res.canonicalPath;
    if (_hopDepth + res.hops.length > kMaxPathHops) {
      throw _Abort(
        _err(
          QueryErrorCode.tooManyHops,
          pathTok,
          args: {'max': '$kMaxPathHops'},
        ),
      );
    }
    final phrase = _presencePhraseAt(_pos);
    if (phrase != null) {
      _pos += phrase.length;
      return _presence(path, res, phrase.op, phrase.word);
    }
    final opTok = _next();

    if (_isSymbol(opTok, '[')) {
      final rel = res.terminalRelation;
      if (rel == null) {
        throw _Abort(
          _err(
            QueryErrorCode.scopeNeedsRelationQuoted,
            pathTok,
            args: {'path': '$path'},
          ),
        );
      }
      _scope.add(registry.entityFor(rel.target));
      _hopDepth += res.hops.length;
      final inner = _or();
      _hopDepth -= res.hops.length;
      _scope.removeLast();
      if (!_isSymbol(_peek, ']')) {
        throw _Abort(_err(QueryErrorCode.expectedCloseBracket, _peek));
      }
      _next();
      return ScopedNode(path, inner);
    }

    if (_isSymbol(opTok, ':')) {
      final v = _peek;
      if (_isKeyword(v, 'none')) {
        final node = _presence(path, res, QueryOp.isEmpty, v);
        _next();
        return node;
      }
      if (_isKeyword(v, 'any')) {
        final node = _presence(path, res, QueryOp.isSet, v);
        _next();
        return node;
      }
      if (res.terminalRelation != null) {
        return _relationRef(path, res.terminalRelation!, opTok);
      }
      final field = _fieldOrAbort(res, pathTok);
      final op = field.type == FieldType.text ? QueryOp.contains : QueryOp.eq;
      _requireOp(field, op, opTok);
      if (field.type == FieldType.date) {
        return _dateCondition(path, QueryOp.eq, field);
      }
      return ConditionNode(path, op, _value(field, op));
    }

    if (res.terminalRelation != null) {
      return _relationRef(path, res.terminalRelation!, opTok);
    }
    final field = _fieldOrAbort(res, pathTok);
    if (_isKeyword(opTok, 'in')) {
      _requireOp(field, QueryOp.inList, opTok);
      if (field.type == FieldType.date && !_isSymbol(_peek, '[')) {
        return _dateCondition(path, QueryOp.inList, field);
      }
      if (!_isSymbol(_peek, '[')) {
        throw _Abort(_err(QueryErrorCode.expectedOpenBracketAfterIn, _peek));
      }
      final open = _next();
      if (field.type == FieldType.date) {
        // A list of days or periods: each is its own condition, ORed, so
        // `date in [2025-01-05, 2025-03]` keeps the whole of March.
        final days = <QueryNode>[];
        while (!_isSymbol(_peek, ']')) {
          if (_peek.kind == TokenKind.end) {
            throw _Abort(_err(QueryErrorCode.expectedCloseBracket, _peek));
          }
          days.add(_dateCondition(path, QueryOp.eq, field));
          if (_isSymbol(_peek, ',')) _next();
        }
        _next();
        if (days.isEmpty) throw _Abort(_err(QueryErrorCode.emptyList, open));
        return days.length == 1 ? days.first : OrNode(days);
      }
      final items = <QueryValue>[];
      while (!_isSymbol(_peek, ']')) {
        if (_peek.kind == TokenKind.end) {
          throw _Abort(_err(QueryErrorCode.expectedCloseBracket, _peek));
        }
        items.add(_value(field, QueryOp.inList));
        if (_isSymbol(_peek, ',')) _next();
      }
      _next();
      if (items.isEmpty) throw _Abort(_err(QueryErrorCode.emptyList, open));
      return ConditionNode(path, QueryOp.inList, ListValue(items));
    }
    if (_isKeyword(opTok, 'between')) {
      _requireOp(field, QueryOp.between, opTok);
      final isDate = field.type == FieldType.date;
      if (isDate && _entity.plainWords != null && !_betweenTwoDays()) {
        final phrase = readDateValue(_tokens, _pos - 1, context);
        if (phrase != null) {
          _pos += phrase.length - 1;
          return _dateRangeNode(path, QueryOp.eq, phrase.range, opTok);
        }
      }
      final a = isDate ? _singleDay() : _value(field, QueryOp.between);
      if (!_isKeyword(_peek, 'and')) {
        throw _Abort(_err(QueryErrorCode.expectedAnd, _peek));
      }
      _next();
      final b = isDate ? _singleDay() : _value(field, QueryOp.between);
      // Reversed bounds still mean the range between them; the tree keeps
      // them in order so the printed text is canonical.
      return ConditionNode(path, QueryOp.between, ListValue(_ordered(a, b)));
    }
    final op = switch (opTok.text) {
      '=' => QueryOp.eq,
      '!=' => QueryOp.neq,
      '<' => QueryOp.lt,
      '<=' => QueryOp.lte,
      '>' => QueryOp.gt,
      '>=' => QueryOp.gte,
      '~' => QueryOp.contains,
      _ => null,
    };
    if (op == null) throw _Abort(_err(QueryErrorCode.expectedOperator, opTok));
    _requireOp(field, op, opTok);
    if (field.type == FieldType.date) return _dateCondition(path, op, field);
    return ConditionNode(path, op, _value(field, op));
  }

  QueryField _fieldOrAbort(PathResolution res, Token pathTok) {
    final f = res.field;
    if (f == null) {
      throw _Abort(
        _err(
          QueryErrorCode.relationNeedsRefOp,
          pathTok,
          args: {'path': pathTok.text},
        ),
      );
    }
    return f;
  }

  /// Checked BEFORE the value is read, so `favorite ~ x` reports the
  /// operator, not a missing true/false.
  /// `path:none`, `path:any` or a spoken form of either, read at [at].
  ConditionNode _presence(
    FieldPath path,
    PathResolution res,
    QueryOp op,
    Token at,
  ) {
    final field = res.field;
    if ((op == QueryOp.isEmpty || _isKeyword(at, 'none')) &&
        (field?.enumValues?.contains('none') ?? false)) {
      // `current:none` would read as "unrecorded" while the diver may
      // mean the stored value "none", and `current is not none` the same
      // way round: refuse the ambiguity and name both spellings.
      throw _Abort(
        _err(
          QueryErrorCode.noneAmbiguous,
          at,
          args: {'field': path.segments.last},
        ),
      );
    }
    if (field != null) _requireOp(field, op, at);
    return ConditionNode(path, op, null);
  }

  void _requireOp(QueryField field, QueryOp op, Token opTok) {
    if (!field.ops.contains(op)) {
      throw _Abort(
        _err(
          QueryErrorCode.opNotForFieldQuoted,
          opTok,
          args: {'op': opTok.text, 'field': field.key},
        ),
      );
    }
  }

  /// `site = "Salt Pier"`, `site != x`, `site in [a, b]`, `site:name`: a
  /// relation named by a row of its target.
  QueryNode _relationRef(FieldPath path, QueryRelation rel, Token opTok) {
    if (_isKeyword(opTok, 'in')) {
      if (!_isSymbol(_peek, '[')) {
        throw _Abort(_err(QueryErrorCode.expectedOpenBracketAfterIn, _peek));
      }
      final open = _next();
      final items = <QueryValue>[];
      while (!_isSymbol(_peek, ']')) {
        if (_peek.kind == TokenKind.end) {
          throw _Abort(_err(QueryErrorCode.expectedCloseBracket, _peek));
        }
        items.add(_refValue(rel));
        if (_isSymbol(_peek, ',')) _next();
      }
      _next();
      if (items.isEmpty) throw _Abort(_err(QueryErrorCode.emptyList, open));
      return ConditionNode(path, QueryOp.inList, ListValue(items));
    }
    final op = switch (opTok.text) {
      '=' || ':' => QueryOp.eq,
      '!=' => QueryOp.neq,
      _ => throw _Abort(
        _err(
          QueryErrorCode.relationOpNotAllowed,
          opTok,
          args: {'op': opTok.text},
        ),
      ),
    };
    return ConditionNode(path, op, _refValue(rel));
  }

  RefValue _refValue(QueryRelation rel) {
    final tok = _next();
    if (tok.kind == TokenKind.symbol || tok.kind == TokenKind.end) {
      throw _Abort(_err(QueryErrorCode.expectedName, tok));
    }
    final ref = context.names.resolve(rel.target, tok.text);
    if (ref == null) {
      throw _Abort(
        _err(
          QueryErrorCode.noRefNamed,
          tok,
          suggestions: context.names.candidates(rel.target, tok.text),
          args: {'relation': rel.key, 'text': tok.text},
        ),
      );
    }
    return ref;
  }

  /// [a] and [b] in ascending order, for numbers and days.
  static List<QueryValue> _ordered(QueryValue a, QueryValue b) {
    final reversed = switch ((a, b)) {
      (final NumberValue x, final NumberValue y) => x.value > y.value,
      (final DateValue x, final DateValue y) => x.day.isAfter(y.day),
      _ => false,
    };
    return reversed ? [b, a] : [a, b];
  }

  /// One side of `date between a and b`: a single calendar day.
  DateValue _singleDay() {
    final t = _next();
    if (t.kind == TokenKind.end || t.kind == TokenKind.symbol) {
      throw _Abort(_err(QueryErrorCode.expectedDate, t));
    }
    final range = parseDateText(t.text, now: context.now);
    final start = range?.start;
    if (range == null || start == null || range.end != start) {
      throw _Abort(
        _err(QueryErrorCode.notSingleDay, t, args: {'text': t.text}),
      );
    }
    return DateValue(start);
  }

  /// Whether `date between` is followed by one token naming a day on each side
  /// of `and`, the form it compares directly. Anything else is a phrase.
  bool _betweenTwoDays() {
    bool isDay(Token t) {
      final range = parseDateText(t.text, now: context.now);
      return range != null && range.start == range.end;
    }

    return isDay(_peek) &&
        _pos + 2 < _tokens.length &&
        isDay(_tokens[_pos + 2]);
  }

  /// A date value is one token, or a phrase on an entity that reads plain
  /// words; a range collapses to `inList` and an open-ended phrase
  /// ("since 2024") to the bound it has.
  QueryNode _dateCondition(FieldPath path, QueryOp op, QueryField field) {
    if (_entity.plainWords != null) {
      final first = _peek;
      if (readDateValue(_tokens, _pos, context) case (
        :final range,
        :final length,
      ) when length > 1) {
        _pos += length;
        return _dateRangeNode(path, op, range, first);
      }
    }
    final t = _next();
    if (t.kind == TokenKind.end || t.kind == TokenKind.symbol) {
      throw _Abort(_err(QueryErrorCode.expectedDateValue, t));
    }
    final range = parseDateText(t.text, now: context.now);
    if (range == null) {
      throw _Abort(_err(QueryErrorCode.notADate, t, args: {'text': t.text}));
    }
    return _dateRangeNode(path, op, range, t);
  }

  /// [range] as a condition on [path]; [t] is where an error points.
  QueryNode _dateRangeNode(
    FieldPath path,
    QueryOp op,
    DateRange range,
    Token t,
  ) {
    final (:start, :end) = range;
    if (start != null && end != null) {
      if (start == end) {
        // `in` takes a period; one day is plain equality.
        final dayOp = op == QueryOp.inList ? QueryOp.eq : op;
        return ConditionNode(path, dayOp, DateValue(start));
      }
      if (op == QueryOp.eq || op == QueryOp.inList) {
        return ConditionNode(path, QueryOp.inList, DateRangeValue(start, end));
      }
      if (op == QueryOp.neq) {
        return NotNode(
          ConditionNode(path, QueryOp.inList, DateRangeValue(start, end)),
        );
      }
      // An ordering op against a range takes the edge the op faces.
      final edge = (op == QueryOp.lt || op == QueryOp.gte) ? start : end;
      return ConditionNode(path, op, DateValue(edge));
    }
    // An open-ended phrase ("since 2024", "before 2024") is one bound.
    // `in`, `=` take the bound, `!=` its complement; an ordering op has no
    // single reading, so it names the day to write instead.
    final bound = start != null
        ? ConditionNode(path, QueryOp.gte, DateValue(start))
        : ConditionNode(path, QueryOp.lte, DateValue(end!));
    switch (op) {
      case QueryOp.eq:
      case QueryOp.inList:
        return bound;
      case QueryOp.neq:
        return NotNode(bound);
      default:
        final day = _dayText(
          start ?? DateTime(end!.year, end.month, end.day + 1),
        );
        throw _Abort(
          _err(
            QueryErrorCode.openEndedDate,
            t,
            args: {
              'text': t.text,
              'field': path.segments.last,
              'symbol': op == QueryOp.lt || op == QueryOp.lte ? '<' : '>=',
              'day': day,
            },
          ),
        );
    }
  }

  String _dayText(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  QueryValue _value(QueryField field, QueryOp op) {
    final t = _peek;
    if (t.kind == TokenKind.end ||
        (t.kind == TokenKind.symbol && !_isSymbol(t, '-'))) {
      throw _Abort(_err(QueryErrorCode.expectedValue, t));
    }
    switch (field.type) {
      case FieldType.number:
        var negative = false;
        var tok = _next();
        if (_isSymbol(tok, '-')) {
          negative = true;
          tok = _next();
        }
        if (tok.kind != TokenKind.number) {
          throw _Abort(_err(QueryErrorCode.expectedNumber, tok));
        }
        final m = RegExp(
          r'^(\d+(?:\.\d+)?)(%|[A-Za-z]*)$',
        ).firstMatch(tok.text)!;
        // Canonical at four decimals in the typed unit, the precision the
        // printer keeps, so parse(print(x)) == parse(x) for any typed text.
        final raw =
            (double.parse(m[1]!) * 10000).round() / 10000 * (negative ? -1 : 1);
        final suffix = m[2]!;
        QueryUnit? unit;
        if (suffix == '%') {
          // `32%` on a percent field is the number it already means.
          if (field.dimension != FieldDimension.percent) {
            throw _Abort(
              _err(QueryErrorCode.unknownUnit, tok, args: {'unit': suffix}),
            );
          }
        } else if (suffix.isNotEmpty) {
          unit = QueryUnit.fromSuffix(suffix);
          if (unit == null) {
            throw _Abort(
              _err(QueryErrorCode.unknownUnit, tok, args: {'unit': suffix}),
            );
          }
          final unitless = const {
            FieldDimension.none,
            FieldDimension.percent,
            FieldDimension.count,
          }.contains(field.dimension);
          if (unitless) {
            throw _Abort(
              _err(
                QueryErrorCode.noUnitAllowed,
                tok,
                args: {'field': field.key},
              ),
            );
          }
          if (!unitFitsDimension(unit, field.dimension)) {
            throw _Abort(
              _err(
                QueryErrorCode.wrongUnitForField,
                tok,
                args: {
                  'unit': suffix,
                  'dimension': field.dimension.name,
                  'field': field.key,
                },
              ),
            );
          }
        }
        if (_isSymbol(_peek, ',') && op != QueryOp.inList) {
          throw _Abort(_err(QueryErrorCode.decimalComma, _peek));
        }
        final grain = displayGrain(
          raw,
          unit,
          field.dimension,
          context.prefs,
          decimals: field.displayDecimals,
          finerBelow: field.finerBelow,
        );
        return NumberValue(
          groundToStorage(raw, unit, field.dimension, context.prefs),
          unit,
          grain: grain,
          shown: grain == null ? null : raw.toDouble(),
          belowGrain: grain == null
              ? null
              : displayGrainBelow(
                  raw,
                  unit,
                  field.dimension,
                  context.prefs,
                  decimals: field.displayDecimals,
                  finerBelow: field.finerBelow,
                ),
        );
      case FieldType.text:
      case FieldType.id:
        final tok = _next();
        if (tok.kind == TokenKind.symbol) {
          throw _Abort(_err(QueryErrorCode.expectedText, tok));
        }
        if (tok.text.trim().isEmpty) {
          throw _Abort(_err(QueryErrorCode.emptyText, tok));
        }
        return StringValue(tok.text);
      case FieldType.bool:
        final tok = _next();
        if (_isKeyword(tok, 'true')) return const BoolValue(true);
        if (_isKeyword(tok, 'false')) return const BoolValue(false);
        throw _Abort(_err(QueryErrorCode.expectedBool, tok));
      case FieldType.enumName:
        final tok = _next();
        final values = field.enumValues ?? const [];
        final match = values
            .where((v) => v.toLowerCase() == tok.text.toLowerCase())
            .firstOrNull;
        if (match == null) {
          // A custom agency or level is typed by its name (issue #690).
          final custom = field.customValueSubject;
          if (custom != null) {
            final ref = context.names.resolve(custom, tok.text);
            if (ref != null) return EnumValue(ref.id, label: ref.label);
          }
          // A short closed list: when nothing is close, every value is a
          // better hint than none.
          final near = [
            ...suggestNames(tok.text, values),
            if (custom != null) ...context.names.candidates(custom, tok.text),
          ];
          throw _Abort(
            _err(
              QueryErrorCode.notEnumValue,
              tok,
              suggestions: near.isEmpty ? values.take(5).toList() : near,
              args: {'text': tok.text, 'field': field.key},
            ),
          );
        }
        return EnumValue(match);
      case FieldType.date:
        throw StateError('dates are parsed by _dateCondition');
    }
  }
}
