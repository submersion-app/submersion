import 'package:meta/meta.dart';

import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/presentation/query_editor_context.dart';
import 'package:submersion/core/query/registry/query_entity.dart';
import 'package:submersion/core/query/registry/query_field.dart';
import 'package:submersion/core/query/registry/query_registry.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/syntax/query_tokenizer.dart';

/// One thing the diver can insert at the caret.
@immutable
class Completion {
  const Completion(
    this.text, {
    required this.replaceStart,
    required this.replaceLength,
  });

  /// What to insert, already quoted when a name needs it.
  final String text;

  /// The span of the host string it replaces (the partial word).
  final int replaceStart;
  final int replaceLength;
}

const _valueOperators = {'=', '!=', '<', '<=', '>', '>=', '~'};

/// The most a field offers at once.
const kMaxQueryCompletions = 8;

/// What the editor offers at [caret] in [text] (#2365):
///
/// * at the start of a term, the field and relation keys of the root, and
///   after a dot, the keys of the entity the path so far reaches;
/// * inside a scoped group (`tanks[role = `), all of these against the
///   group's entity rather than the root;
/// * after `:`, `none`, `any` and the enum values of the field;
/// * after an operator (or inside `in [...]`), the enum values of the field
///   or the ref names of the relation, quoted;
/// * after a complete condition, the keywords.
///
/// Pure: the widget decides how to show them. An unterminated quote or any
/// other text the tokenizer refuses offers nothing.
List<Completion> completionsAt(
  String text,
  int caret,
  QueryEditorContext context,
) {
  final head = text.substring(0, caret.clamp(0, text.length));
  final List<Token> tokens;
  try {
    tokens = tokenize(head);
  } on TokenizeException {
    return const [];
  }
  final body = tokens.where((t) => t.kind != TokenKind.end).toList();
  if (body.isEmpty) return const [];

  // The word being typed, if the caret sits right at the end of a word or
  // quoted token; otherwise the caret follows whitespace or a symbol.
  final last = body.last;
  final touching = last.offset + last.length == head.length;
  final partial =
      touching && (last.kind == TokenKind.word || last.kind == TokenKind.quoted)
      ? last
      : null;
  final prior = partial == null ? body : body.sublist(0, body.length - 1);
  final typed = partial?.text ?? '';
  final root = _scopeAt(context, prior);
  if (root == null) return const [];
  final replaceStart = partial?.offset ?? head.length;
  final replaceLength = partial?.length ?? 0;

  List<Completion> emit(Iterable<String> options, {bool quote = false}) {
    final lower = typed.toLowerCase();
    final out = <Completion>[];
    for (final o in options) {
      if (lower.isNotEmpty && !o.toLowerCase().startsWith(lower)) continue;
      out.add(
        Completion(
          quote ? '"${o.replaceAll('"', r'\"')}"' : o,
          replaceStart: replaceStart,
          replaceLength: replaceLength,
        ),
      );
      if (out.length == kMaxQueryCompletions) break;
    }
    return out;
  }

  // A dotted path being typed: complete the last segment against the
  // entity the earlier segments reach.
  if (partial != null &&
      partial.kind == TokenKind.word &&
      partial.text.contains('.')) {
    final segments = partial.text.split('.');
    final entity = _entityAtEnd(
      context,
      root,
      segments.sublist(0, segments.length - 1),
    );
    if (entity == null) return const [];
    final start = partial.offset + partial.text.length - segments.last.length;
    return [
      for (final k in _keysOf(entity, segments.last))
        Completion(k, replaceStart: start, replaceLength: segments.last.length),
    ];
  }

  final before = prior.isEmpty ? null : prior.last;

  // `path:` or `path:val`.
  if (before != null && _isSymbol(before, ':')) {
    final field = _fieldAt(context, root, prior, prior.length - 2);
    return emit(['none', 'any', ...?field?.enumValues]);
  }

  // `path op`, `path in [`, `path in [a, `; not the `[` of a scoped group.
  if (before != null &&
      before.kind == TokenKind.symbol &&
      (_valueOperators.contains(before.text) ||
          (before.text == '[' && !_opensScope(prior, prior.length - 1)) ||
          before.text == ',')) {
    final anchor = _pathIndexBeforeValue(prior);
    if (anchor == null) return const [];
    final resolved = _resolveWord(context, root, prior[anchor].text);
    if (resolved?.field case final field? when field.enumValues != null) {
      // Custom agencies and levels (issue #690) lead: the list is capped,
      // and the diver's own entries are the likelier pick.
      final custom = field.customValueSubject;
      final customLabels = switch (context.names) {
        final NameEntries names when custom != null => {
          for (final r in names.refEntries(custom)) r.label,
        },
        _ => const <String>{},
      };
      return [
        ...emit(customLabels, quote: true),
        ...emit(field.enumValues!),
      ].take(kMaxQueryCompletions).toList();
    }
    if (resolved?.terminalRelation case final rel?) {
      if (context.names case final NameEntries names) {
        return emit({
          for (final r in names.refEntries(rel.target)) r.label,
        }, quote: true);
      }
      return const [];
    }
    return const [];
  }

  // A bare word: a key of the root (or the open group's entity) at the
  // start of a term, or a keyword after a complete condition.
  if (partial != null && partial.kind == TokenKind.word) {
    final atTermStart =
        before == null ||
        _isSymbol(before, '(') ||
        (_isSymbol(before, '[') && _opensScope(prior, prior.length - 1)) ||
        _isKeyword(before, 'and') ||
        _isKeyword(before, 'or') ||
        _isKeyword(before, 'not');
    if (atTermStart) return emit(_keysOf(root, typed));
    return emit(const ['and', 'or']);
  }
  return const [];
}

bool _isKeyword(Token t, String kw) =>
    t.kind == TokenKind.word && t.text.toLowerCase() == kw;

bool _isSymbol(Token t, String s) => t.kind == TokenKind.symbol && t.text == s;

/// Keys (fields then relations, declared order) starting with [prefix].
List<String> _keysOf(QueryEntity entity, String prefix) {
  final lower = prefix.toLowerCase();
  return [
    for (final f in entity.fields)
      if (f.key.toLowerCase().startsWith(lower)) f.key,
    for (final r in entity.relations)
      if (r.key.toLowerCase().startsWith(lower)) r.key,
  ].take(kMaxQueryCompletions).toList();
}

/// Whether the `[` at [i] opens a scoped group (`tanks[`), not a value list
/// (`in [`): it follows a path word other than `in`.
bool _opensScope(List<Token> tokens, int i) =>
    i >= 1 &&
    tokens[i - 1].kind == TokenKind.word &&
    !_isKeyword(tokens[i - 1], 'in');

/// The entity a term at the end of [tokens] is written against: the root,
/// or the target of the innermost `path[` group still open, resolved from
/// the group around it. Null when a group names no relation.
QueryEntity? _scopeAt(QueryEditorContext context, List<Token> tokens) {
  final scopes = <QueryEntity>[context.root];
  final opened = <bool>[];
  for (var i = 0; i < tokens.length; i++) {
    final t = tokens[i];
    if (_isSymbol(t, '[')) {
      final opensScope = _opensScope(tokens, i);
      if (opensScope) {
        final entity = _entityAtEnd(
          context,
          scopes.last,
          tokens[i - 1].text.split('.'),
        );
        if (entity == null) return null;
        scopes.add(entity);
      }
      opened.add(opensScope);
    } else if (_isSymbol(t, ']') && opened.isNotEmpty) {
      if (opened.removeLast()) scopes.removeLast();
    }
  }
  return scopes.last;
}

QueryEntity? _entityAtEnd(
  QueryEditorContext context,
  QueryEntity root,
  List<String> segments,
) {
  if (segments.isEmpty) return root;
  final res = resolvePath(context.registry, root, FieldPath(segments));
  return res.error == null && res.terminalRelation != null
      ? res.entities.last
      : null;
}

PathResolution? _resolveWord(
  QueryEditorContext context,
  QueryEntity root,
  String pathText,
) {
  if (pathText.isEmpty) return null;
  final res = resolvePath(
    context.registry,
    root,
    FieldPath(pathText.split('.')),
  );
  return res.error == null ? res : null;
}

QueryField? _fieldAt(
  QueryEditorContext context,
  QueryEntity root,
  List<Token> tokens,
  int i,
) {
  if (i < 0 || i >= tokens.length) return null;
  final t = tokens[i];
  if (t.kind != TokenKind.word) return null;
  return _resolveWord(context, root, t.text)?.field;
}

/// The index of the path token that owns the value being typed: the word
/// before a value operator, or before `in [` (skipping earlier list items).
int? _pathIndexBeforeValue(List<Token> tokens) {
  for (var i = tokens.length - 1; i >= 0; i--) {
    final t = tokens[i];
    if (t.kind != TokenKind.symbol) continue;
    if (_valueOperators.contains(t.text)) {
      return i >= 1 && tokens[i - 1].kind == TokenKind.word ? i - 1 : null;
    }
    if (t.text == '[') {
      final ok =
          i >= 2 &&
          _isKeyword(tokens[i - 1], 'in') &&
          tokens[i - 2].kind == TokenKind.word;
      return ok ? i - 2 : null;
    }
  }
  return null;
}
