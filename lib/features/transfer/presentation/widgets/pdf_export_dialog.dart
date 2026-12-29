import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/pdf_templates.dart';
import 'package:submersion/features/settings/presentation/pages/language_settings_page.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/transfer/presentation/pdf_page_size_display.dart';

/// Dialog for selecting PDF export options.
///
/// Allows users to choose:
/// - Template style (Simple, Detailed, PADI, NAUI)
/// - Page size (A4, Letter)
/// - The language the PDF prints in (#2252)
/// - Whether to include certification cards
/// - Whether to include verification areas (stamp and signature blocks)
/// - Whether each stamp block holds the dive center's saved stamp (#6013)
class PdfExportDialog extends ConsumerStatefulWidget {
  const PdfExportDialog({super.key});

  /// Finds the language dropdown in tests.
  @visibleForTesting
  static const languageFieldKey = ValueKey('pdfExportDialog.language');

  /// The languages a PDF can print in: every language the app ships.
  static final languageOptions = [
    for (final option in LanguageSettingsPage.supportedLocales)
      if (option.code != 'system') option,
  ];

  /// Show the dialog and return the selected options, or null if cancelled.
  static Future<PdfExportOptions?> show(BuildContext context) {
    return showModalBottomSheet<PdfExportOptions>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const PdfExportDialog(),
    );
  }

  @override
  ConsumerState<PdfExportDialog> createState() => _PdfExportDialogState();
}

class _PdfExportDialogState extends ConsumerState<PdfExportDialog> {
  PdfTemplate _selectedTemplate = PdfTemplate.detailed;
  PdfPageSize _selectedPageSize = PdfPageSize.a4;
  bool _includeCertCards = false;
  bool _includeVerificationAreas = false;
  bool _printCenterStamps = false;

  /// Only the detailed template draws the stamp and large signature boxes.
  bool get _hasVerificationAreas =>
      _selectedTemplate == PdfTemplate.detailed && _includeVerificationAreas;

  /// Starts on the language the app is shown in, so a French diver gets a
  /// French logbook unless they choose otherwise (#2252).
  String? _languageCode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_languageCode != null) return;
    final appLanguage = Localizations.localeOf(context).languageCode;
    final offered = PdfExportDialog.languageOptions.any(
      (option) => option.code == appLanguage,
    );
    _languageCode = offered ? appLanguage : 'en';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    // Material rather than a plain Container: the sheet's own background
    // would otherwise sit between the ListTiles and the nearest Material
    // ancestor, swallowing their ink splashes.
    return Material(
      color: colorScheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Handle bar
            ExcludeSemantics(
              child: Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            // Title
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(Icons.picture_as_pdf, color: colorScheme.primary),
                  const SizedBox(width: 12),
                  // Shrinks a translation too long for a narrow dialog (#5811).
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        context.l10n.transfer_pdfExport_dialogTitle,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // Scrollable content
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Template selection
                    Text(
                      context.l10n.transfer_pdfExport_templateHeader,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...PdfTemplate.values.map(
                      (template) => _buildTemplateOption(template, theme),
                    ),
                    const SizedBox(height: 16),
                    // Page size selection
                    Text(
                      context.l10n.transfer_pdfExport_pageSizeHeader,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<PdfPageSize>(
                      segments: PdfPageSize.values
                          .map(
                            (size) => ButtonSegment(
                              value: size,
                              label: Text(size.localizedName(context.l10n)),
                              tooltip: size.localizedDescription(context.l10n),
                            ),
                          )
                          .toList(),
                      selected: {_selectedPageSize},
                      onSelectionChanged: (selected) {
                        setState(() => _selectedPageSize = selected.first);
                      },
                    ),
                    const SizedBox(height: 16),
                    // Language the document prints in
                    Text(
                      context.l10n.transfer_pdfExport_languageHeader,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      key: PdfExportDialog.languageFieldKey,
                      initialValue: _languageCode,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        for (final option in PdfExportDialog.languageOptions)
                          DropdownMenuItem(
                            value: option.code,
                            child: Text(option.nativeName),
                          ),
                      ],
                      onChanged: (code) {
                        if (code != null) setState(() => _languageCode = code);
                      },
                    ),
                    const SizedBox(height: 16),
                    // Certification cards option
                    if (_selectedTemplate.supportsCertificationCards) ...[
                      SwitchListTile(
                        title: Text(
                          context.l10n.transfer_pdfExport_includeCertCards,
                        ),
                        subtitle: Text(
                          context
                              .l10n
                              .transfer_pdfExport_includeCertCardsSubtitle,
                        ),
                        value: _includeCertCards,
                        onChanged: (value) {
                          setState(() => _includeCertCards = value);
                        },
                        contentPadding: EdgeInsets.zero,
                      ),
                    ],
                    // Verification areas: only the detailed template renders
                    // the stamp and large signature boxes.
                    if (_selectedTemplate == PdfTemplate.detailed) ...[
                      SwitchListTile(
                        title: Text(
                          context
                              .l10n
                              .transfer_pdfExport_includeVerificationAreas,
                        ),
                        subtitle: Text(
                          context
                              .l10n
                              .transfer_pdfExport_includeVerificationAreasSubtitle,
                        ),
                        value: _includeVerificationAreas,
                        onChanged: (value) {
                          setState(() => _includeVerificationAreas = value);
                        },
                        contentPadding: EdgeInsets.zero,
                      ),
                      // Greyed out rather than hidden without the boxes it
                      // fills: on a phone it would appear below the visible
                      // part of the sheet, where a diver could miss it.
                      SwitchListTile(
                        title: Text(
                          context.l10n.transfer_pdfExport_printCenterStamps,
                        ),
                        subtitle: Text(
                          context
                              .l10n
                              .transfer_pdfExport_printCenterStampsSubtitle,
                        ),
                        value: _hasVerificationAreas && _printCenterStamps,
                        onChanged: _hasVerificationAreas
                            ? (value) {
                                setState(() => _printCenterStamps = value);
                              }
                            : null,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            // Action buttons
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(context.l10n.transfer_pdfExport_cancelButton),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: _exportPdf,
                      icon: const Icon(Icons.download),
                      label: Text(context.l10n.transfer_pdfExport_exportButton),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTemplateOption(PdfTemplate template, ThemeData theme) {
    final isSelected = _selectedTemplate == template;
    final colorScheme = theme.colorScheme;
    final templateName = _localizedTemplateName(context, template);
    final templateDesc = _localizedTemplateDescription(context, template);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        label: context.l10n.transfer_pdfExport_templateSemanticLabel(
          templateName,
        ),
        child: InkWell(
          onTap: () => setState(() => _selectedTemplate = template),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              border: Border.all(
                color: isSelected
                    ? colorScheme.primary
                    : colorScheme.outline.withValues(alpha: 0.5),
                width: isSelected ? 2 : 1,
              ),
              borderRadius: BorderRadius.circular(12),
              color: isSelected
                  ? colorScheme.primaryContainer.withValues(alpha: 0.3)
                  : null,
            ),
            child: Row(
              children: [
                // Template icon
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? colorScheme.primary.withValues(alpha: 0.1)
                        : colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    _getTemplateIcon(template),
                    size: 20,
                    color: isSelected
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
                // Template info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        templateName,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: isSelected ? colorScheme.primary : null,
                        ),
                      ),
                      Text(
                        templateDesc,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                // Selection indicator
                if (isSelected)
                  Icon(Icons.check_circle, color: colorScheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _localizedTemplateName(BuildContext context, PdfTemplate template) {
    switch (template) {
      case PdfTemplate.simple:
        return context.l10n.transfer_pdfExport_templateSimple;
      case PdfTemplate.detailed:
        return context.l10n.transfer_pdfExport_templateDetailed;
      case PdfTemplate.padiStyle:
        return context.l10n.transfer_pdfExport_templatePadiStyle;
      case PdfTemplate.nauiStyle:
        return context.l10n.transfer_pdfExport_templateNauiStyle;
    }
  }

  String _localizedTemplateDescription(
    BuildContext context,
    PdfTemplate template,
  ) {
    switch (template) {
      case PdfTemplate.simple:
        return context.l10n.transfer_pdfExport_templateSimpleDesc;
      case PdfTemplate.detailed:
        return context.l10n.transfer_pdfExport_templateDetailedDesc;
      case PdfTemplate.padiStyle:
        return context.l10n.transfer_pdfExport_templatePadiStyleDesc;
      case PdfTemplate.nauiStyle:
        return context.l10n.transfer_pdfExport_templateNauiStyleDesc;
    }
  }

  IconData _getTemplateIcon(PdfTemplate template) {
    switch (template) {
      case PdfTemplate.simple:
        return Icons.table_rows;
      case PdfTemplate.detailed:
        return Icons.article;
      case PdfTemplate.padiStyle:
        return Icons.scuba_diving;
      case PdfTemplate.nauiStyle:
        return Icons.waves;
    }
  }

  void _exportPdf() {
    final options = PdfExportOptions(
      template: _selectedTemplate,
      pageSize: _selectedPageSize,
      includeCertificationCards:
          _selectedTemplate.supportsCertificationCards && _includeCertCards,
      includeVerificationAreas: _hasVerificationAreas,
      printCenterStamps: _hasVerificationAreas && _printCenterStamps,
      languageCode: _languageCode,
    );
    Navigator.of(context).pop(options);
  }
}
