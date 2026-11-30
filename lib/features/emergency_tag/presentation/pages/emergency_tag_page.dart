import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/cylinder_passports/data/services/nfc_tag_service.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_passport_providers.dart';
import 'package:submersion/features/cylinder_passports/presentation/utils/nfc_availability_text.dart';
import 'package:submersion/features/cylinder_passports/presentation/widgets/nfc_write_sheet.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/emergency_tag/data/services/emergency_card_pdf_service.dart';
import 'package:submersion/features/emergency_tag/domain/entities/emergency_tag_choices.dart';
import 'package:submersion/features/emergency_tag/presentation/providers/emergency_tag_providers.dart';
import 'package:submersion/features/emergency_tag/presentation/utils/emergency_tag_draft.dart';
import 'package:submersion/features/emergency_tag/presentation/utils/emergency_tag_l10n.dart';
import 'package:submersion/features/emergency_tag/presentation/widgets/emergency_tag_sections.dart';
import 'package:submersion/l10n/l10n_extension.dart';

final _log = LoggerService.forClass(EmergencyTagPage);

/// Hands the finished card on: the PDF share sheet in the app, a capture in
/// tests.
typedef EmergencyCardExport =
    Future<void> Function(
      EmergencyCardContent content,
      Rect? origin,
      PdfLocalization localization,
    );

Future<void> _shareCardPdf(
  EmergencyCardContent content,
  Rect? origin,
  PdfLocalization localization,
) => EmergencyCardPdfService().exportToPdf(
  content,
  sharePositionOrigin: origin,
  localization: localization,
);

/// Stores the diver's choices: on their diver row in the app, a capture in
/// tests.
typedef EmergencyTagSave =
    Future<void> Function(
      ProviderContainer container,
      String diverId,
      EmergencyTagChoices choices,
    );

/// Puts the diver's emergency details on an NFC tag or a printed card
/// (issue #5060).
class EmergencyTagPage extends ConsumerWidget {
  const EmergencyTagPage({
    super.key,
    this.export = _shareCardPdf,
    this.save = saveMyEmergencyTagChoices,
  });

  final EmergencyCardExport export;
  final EmergencyTagSave save;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final diver = ref.watch(currentDiverProvider);
    final choices = ref.watch(myEmergencyTagChoicesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.emergencyTag_title)),
      // Matched on hasValue, not on AsyncData: every save rewrites the diver
      // row, which reloads both providers with their last value kept. The
      // body stays (its scroll and its pending choices with it) instead of
      // giving way to a spinner.
      body: switch ((diver, choices)) {
        (
          AsyncValue(hasValue: true, value: final d?),
          AsyncValue(hasValue: true, value: final c?),
        ) =>
          _EmergencyTagBody(diver: d, stored: c, export: export, save: save),
        (AsyncValue(hasValue: true, value: null), _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s24),
            child: Text(
              l10n.emergencyCard_noDiverData,
              textAlign: TextAlign.center,
            ),
          ),
        ),
        (AsyncError(), _) ||
        (_, AsyncError()) => Center(child: Text(l10n.common_error_tryAgain)),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _EmergencyTagBody extends ConsumerStatefulWidget {
  const _EmergencyTagBody({
    required this.diver,
    required this.stored,
    required this.export,
    required this.save,
  });

  final Diver diver;
  final EmergencyTagChoices stored;
  final EmergencyCardExport export;
  final EmergencyTagSave save;

  @override
  ConsumerState<_EmergencyTagBody> createState() => _EmergencyTagBodyState();
}

class _EmergencyTagBodyState extends ConsumerState<_EmergencyTagBody> {
  /// The diver's latest choices, ahead of the save that stores them, so a
  /// switch answers at once.
  late EmergencyTagChoices _choices = widget.stored;

  /// Choices waiting for the save in flight to finish, by the id of the
  /// diver they were made for. Each diver keeps only their newest, so saves
  /// land in the order they were made, each on its own diver's row, and a
  /// change on the next profile never replaces the last profile's.
  final Map<String, EmergencyTagChoices> _unsaved = {};
  bool _saving = false;

  /// Whether a card is being made, so a second tap does not make another.
  bool _printing = false;

  @override
  void didUpdateWidget(covariant _EmergencyTagBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another profile is active: show its choices. A change still queued for
    // the last diver keeps their id and is saved to their row.
    if (widget.diver.id != oldWidget.diver.id) {
      _choices = widget.stored;
      return;
    }
    // Choices stored from elsewhere (a sync from another device) replace the
    // ones shown, but not while this page's own saves land: each lands in
    // turn and would show an older toggle for a moment.
    if (widget.stored != oldWidget.stored && !_saving && _unsaved.isEmpty) {
      _choices = widget.stored;
    }
  }

  void _change(EmergencyTagChoices next) {
    setState(() => _choices = next);
    _unsaved[widget.diver.id] = next;
    if (!_saving) {
      unawaited(
        _saveInOrder(
          ProviderScope.containerOf(context, listen: false),
          ScaffoldMessenger.of(context),
          context.l10n.emergencyTag_saveFailed,
        ),
      );
    }
  }

  /// Saves the newest choices until none are left, one save at a time. It
  /// holds the container and messenger itself so that it finishes, and can
  /// still report a failure, after the diver leaves the page.
  Future<void> _saveInOrder(
    ProviderContainer container,
    ScaffoldMessengerState messenger,
    String failed,
  ) async {
    _saving = true;
    try {
      while (_unsaved.isNotEmpty) {
        final MapEntry(key: diverId, value: choices) = _unsaved.entries.first;
        _unsaved.remove(diverId);
        try {
          await widget.save(container, diverId, choices);
        } catch (e, stackTrace) {
          _log.error(
            'Saving the emergency tag choices failed',
            error: e,
            stackTrace: stackTrace,
          );
          messenger.showSnackBar(SnackBar(content: Text(failed)));
        }
      }
    } finally {
      _saving = false;
    }
  }

  EmergencyTagDraft _draft() {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    return EmergencyTagDraft.of(
      widget.diver,
      _choices,
      written: DateTime.now(),
      labels: emergencyTagLabels(l10n, units.formatDate),
      languageCode: l10n.localeName.split('_').first,
    );
  }

  Future<void> _print(BuildContext anchor, EmergencyTagDraft draft) async {
    if (_printing) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final box = anchor.findRenderObject() as RenderBox?;
    setState(() => _printing = true);
    try {
      await widget.export(
        EmergencyCardContent(
          lines: draft.text.split('\n'),
          qrData: draft.qrUri,
          qrCaption: draft.callUri == null
              ? l10n.emergencyTag_card_qrLink
              : l10n.emergencyTag_card_qrCall,
        ),
        box == null ? null : box.localToGlobal(Offset.zero) & box.size,
        PdfLocalization.forLanguageCode(l10n.localeName),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Making the emergency card failed',
        error: e,
        stackTrace: stackTrace,
      );
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.emergencyTag_printFailed)),
      );
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final draft = _draft();
    final nfcPresent =
        ref.watch(deviceCapabilitiesProvider).nfc && nfcPlatform();
    final nfc = nfcPresent ? ref.watch(nfcSupportProvider).value : null;
    final nfcReason = nfcUnavailableReason(l10n, nfc);
    return ListView(
      padding: const EdgeInsets.all(Spacing.s16),
      children: [
        Text(l10n.emergencyTag_intro, style: theme.textTheme.bodyLarge),
        const SizedBox(height: Spacing.s12),
        EmergencyTagWarning(text: l10n.emergencyTag_warning),
        const SizedBox(height: Spacing.s16),
        EmergencyTagTapSection(draft: draft, onChanged: _change),
        const SizedBox(height: Spacing.s16),
        EmergencyTagFieldsSection(draft: draft, onChanged: _change),
        const SizedBox(height: Spacing.s16),
        EmergencyTagPreview(draft: draft),
        const SizedBox(height: Spacing.s16),
        Wrap(
          spacing: Spacing.s8,
          runSpacing: Spacing.s8,
          children: [
            if (nfcPresent)
              FilledButton.icon(
                key: const Key('emergencyTag_write'),
                onPressed: nfc == NfcSupport.enabled
                    ? () => showTagWriteSheet(
                        context,
                        request: TagWriteRequest(
                          fullUrl: draft.firstUri,
                          planFor: draft.planFor,
                          fieldLabel: emergencyTagDroppedLabel,
                          tooSmall: emergencyTagTooSmall,
                        ),
                      )
                    : null,
                icon: const Icon(Icons.nfc),
                label: Text(l10n.emergencyTag_write),
              ),
            Builder(
              builder: (anchor) => FilledButton.tonalIcon(
                key: const Key('emergencyTag_print'),
                onPressed: _printing
                    ? null
                    : () => unawaited(_print(anchor, draft)),
                icon: const Icon(Icons.print),
                label: Text(l10n.emergencyTag_print),
              ),
            ),
          ],
        ),
        if (nfcPresent && nfcReason != null) ...[
          const SizedBox(height: Spacing.s8),
          Text(nfcReason, style: theme.textTheme.bodySmall),
        ],
      ],
    );
  }
}
