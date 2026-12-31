import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The longest text each suggestion field takes. They keep any ordinary
/// suggestion's link well under the 8,000 characters the URL builders trim
/// at, so the preview is what is posted; the trimming stays as the
/// backstop for text that is almost all non-Latin (up to nine URL
/// characters a character) in every field at once.
const int kSuggestionNoteMax = 400;
const int kSuggestionSourceMax = 300;
const int kSuggestionValueMax = 200;
const int kSuggestionNameMax = 100;

/// What a catalogue suggestion will post, shown before the diver opens it
/// (issue #5301): the issue is public, so nothing leaves the app unseen.
class CatalogueSuggestionPreview extends StatelessWidget {
  const CatalogueSuggestionPreview({super.key, required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.public,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: Spacing.s8),
            Expanded(
              child: Text(
                context.l10n.equipment_catalogueSuggest_preview,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Spacing.s8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(Spacing.s12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(Radii.r8),
          ),
          child: Text(
            lines.join('\n'),
            key: const ValueKey('suggest-preview-text'),
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// The source link and note every catalogue suggestion asks for.
class CatalogueSourceAndNoteFields extends StatelessWidget {
  const CatalogueSourceAndNoteFields({
    super.key,
    required this.source,
    required this.note,
  });

  final TextEditingController source;
  final TextEditingController note;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      children: [
        TextField(
          key: const ValueKey('suggest-source'),
          controller: source,
          keyboardType: TextInputType.url,
          maxLength: kSuggestionSourceMax,
          decoration: InputDecoration(
            labelText: l10n.equipment_catalogueSuggest_source,
            helperText: l10n.equipment_catalogueSuggest_sourceHelp,
            helperMaxLines: 3,
          ),
        ),
        const SizedBox(height: Spacing.s12),
        TextField(
          key: const ValueKey('suggest-note'),
          controller: note,
          minLines: 1,
          maxLines: 4,
          maxLength: kSuggestionNoteMax,
          decoration: InputDecoration(
            labelText: l10n.equipment_catalogueSuggest_note,
          ),
        ),
      ],
    );
  }
}
