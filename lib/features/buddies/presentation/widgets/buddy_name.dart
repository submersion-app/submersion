import 'package:flutter/material.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';

/// The muted ` (suffix)` span that follows a buddy's name, or null when the
/// suffix is blank (issue #5795). For a row that builds its own `Text.rich`,
/// such as one that adds a flag after the name.
TextSpan? buddyNameSuffixSpan(BuildContext context, String? suffix) {
  final s = suffix?.trim() ?? '';
  if (s.isEmpty) return null;
  return TextSpan(
    text: ' ($s)',
    style: TextStyle(
      fontWeight: FontWeight.normal,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// A buddy's name followed by its suffix in muted brackets, so buddies with
/// the same name can be told apart (issue #5795). The suffix keeps the
/// name's size but drops its weight and colour. Screen readers hear the
/// whole label, `Test Buddy (Egypt)`.
class BuddyName extends StatelessWidget {
  const BuddyName({
    super.key,
    required this.name,
    this.suffix,
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign,
    this.trailing = const [],
  });

  /// The name and suffix of [buddy].
  factory BuddyName.of(
    Buddy buddy, {
    Key? key,
    TextStyle? style,
    int? maxLines = 1,
    TextOverflow overflow = TextOverflow.ellipsis,
    TextAlign? textAlign,
    List<InlineSpan> trailing = const [],
  }) => BuddyName(
    key: key,
    name: buddy.name,
    suffix: buddy.nameSuffix,
    style: style,
    maxLines: maxLines,
    overflow: overflow,
    textAlign: textAlign,
    trailing: trailing,
  );

  final String name;
  final String? suffix;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow overflow;
  final TextAlign? textAlign;

  /// Spans drawn after the suffix, such as a country flag.
  final List<InlineSpan> trailing;

  @override
  Widget build(BuildContext context) {
    final suffixSpan = buddyNameSuffixSpan(context, suffix);
    return Text.rich(
      TextSpan(text: name, children: [?suffixSpan, ...trailing]),
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
      semanticsLabel: buddyLabel(name, suffix),
    );
  }
}
