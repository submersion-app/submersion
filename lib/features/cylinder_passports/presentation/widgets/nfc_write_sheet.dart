import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/cylinder_passports/data/services/nfc_tag_service.dart';
import 'package:submersion/features/cylinder_passports/data/services/passport_tag_io.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_passport_payload.dart';
import 'package:submersion/features/cylinder_passports/domain/services/passport_ndef.dart';
import 'package:submersion/features/cylinder_passports/domain/services/passport_payload_codec.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_passport_providers.dart';
import 'package:submersion/features/cylinder_passports/presentation/services/recent_passport_tags.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

final _log = LoggerService.forClass(NfcWriteSheet);

/// A readable name for a tag key left off a small tag.
String tagFieldLabel(AppLocalizations l10n, String key) => switch (key) {
  'fa' => l10n.passport_nfc_fieldFillAnalyzer,
  'fb' => l10n.passport_nfc_fieldFilledBy,
  'fc' => l10n.passport_nfc_fieldFillTemperature,
  'fill' => l10n.passport_nfc_fieldFill,
  'n' => l10n.passport_nfc_fieldName,
  'sn' => l10n.passport_nfc_fieldSerial,
  'vi' => attributeLabel(l10n, 'last_visual_inspection'),
  'h' => attributeLabel(l10n, 'last_hydro_test'),
  'oc' => l10n.passport_nfc_fieldO2Clean,
  'vt' => attributeLabel(l10n, 'valve_type'),
  'm' => attributeLabel(l10n, 'tank_material'),
  'wp' => attributeLabel(l10n, 'working_pressure_bar'),
  'v' => attributeLabel(l10n, 'volume_l'),
  _ => key,
};

/// Everything the write sheet needs about the tag it writes, whatever its
/// kind: the full link (noted as possibly on the tag when a write fails
/// part-way), how to fit it to a tag's capacity, the readable name of a
/// key left off a small tag, and what to say when nothing fits.
class TagWriteRequest {
  const TagWriteRequest({
    required this.fullUrl,
    required this.planFor,
    required this.fieldLabel,
    this.tooSmall = _passportTooSmall,
  });

  final String fullUrl;
  final TagNdefPlan? Function(int maxMessageBytes) planFor;
  final String Function(AppLocalizations l10n, String key) fieldLabel;

  /// The message when [planFor] finds nothing that fits a tag of
  /// `capacity` bytes, in words about this kind of tag.
  final String Function(AppLocalizations l10n, int capacity) tooSmall;

  static String _passportTooSmall(AppLocalizations l10n, int capacity) =>
      l10n.passport_nfc_tooSmall(capacity);
}

/// A cylinder passport write: the full payload, never the label-bounded one.
TagWriteRequest cylinderTagWriteRequest(CylinderPassportPayload payload) =>
    TagWriteRequest(
      fullUrl: PassportPayloadCodec.httpsUrl(payload),
      planFor: (max) => planPassportMessage(payload, maxMessageBytes: max),
      fieldLabel: tagFieldLabel,
    );

Future<void> showNfcWriteSheet(
  BuildContext context, {
  required CylinderPassportPayload payload,
}) => showTagWriteSheet(context, request: cylinderTagWriteRequest(payload));

/// Writes [request]'s tag to an NFC tag (spec 13.3) and reports the tag
/// type, its capacity and which fields fit.
Future<void> showTagWriteSheet(
  BuildContext context, {
  required TagWriteRequest request,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  builder: (_) => NfcWriteSheet(request: request),
);

class NfcWriteSheet extends ConsumerStatefulWidget {
  const NfcWriteSheet({super.key, required this.request});

  /// The tag to write, whatever its kind; its full payload, never the
  /// label-bounded one, so the tag's own capacity decides what is left off.
  final TagWriteRequest request;

  @override
  ConsumerState<NfcWriteSheet> createState() => _NfcWriteSheetState();
}

class _NfcWriteSheetState extends ConsumerState<NfcWriteSheet> {
  late final NfcTagService _service = ref.read(nfcTagServiceProvider);
  PassportTagWrite? _result;
  bool _waiting = false;

  /// Set once the sheet has started closing, so it is popped exactly once:
  /// a second pop would close the page under it.
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_write());
    });
  }

  @override
  void dispose() {
    if (_waiting) unawaited(_service.cancel());
    super.dispose();
  }

  Future<void> _write() async {
    final l10n = context.l10n;
    // Read now: the tag is noted inside the session, which can outlive the
    // sheet when the diver closes it mid-write.
    final recent = ref.read(recentPassportTagsProvider);
    setState(() {
      _waiting = true;
      _result = null;
    });
    PassportTagWrite result;
    try {
      result = await _service.withTag(
        promptIos: l10n.passport_nfc_holdNear,
        onTag: (tag) async {
          final outcome = await writeTagTo(tag, widget.request.planFor);
          _noteHeld(recent, tag, outcome);
          return outcome;
        },
        iosEnd: (result) => result is TagWritten
            ? IosSheetEnd.success(l10n.passport_nfc_written)
            : IosSheetEnd.failure(_failure(l10n, result)),
        iosFailure: l10n.passport_nfc_writeFailed,
      );
    } on NfcSessionCancelled {
      _waiting = false;
      _close();
      return;
    } on NfcSessionFailed catch (e) {
      // The system ended the session, usually a timeout with no tag
      // presented: expected, so not reported as an error.
      _log.info('NFC write session ended by the system: ${e.message}');
      result = TagWriteFailed(e);
    } catch (e, stackTrace) {
      _log.error('NFC write session failed', error: e, stackTrace: stackTrace);
      result = TagWriteFailed(e);
    }
    if (!mounted) return;
    setState(() {
      _waiting = false;
      _result = result;
    });
  }

  /// Notes what [tag] may hold once the session ends, while it is still
  /// open: the passport it held when found, and the one written, unless the
  /// tag was refused untouched. A failed write can leave either on the tag.
  void _noteHeld(
    RecentPassportTags recent,
    NdefTagHandle? tag,
    PassportTagWrite outcome,
  ) {
    if (tag == null) return;
    if (tag.discoveredMessage case final found?) {
      if (firstPassportUri(found) case final held?) recent.note(held);
    }
    final written = switch (outcome) {
      TagWritten(:final plan) => plan.url,
      TagReadBackMismatch() || TagWriteFailed() => widget.request.fullUrl,
      TagNotNdef() || TagReadOnly() || TagTooSmall() => null,
    };
    if (written != null) recent.note(written);
  }

  void _cancel() {
    _waiting = false;
    unawaited(_service.cancel());
    _close();
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  String _tagInfo(AppLocalizations l10n, TagWritten written) {
    final type = friendlyTagType(written.typeLabel);
    return type == null
        ? l10n.passport_nfc_capacity(written.capacity)
        : l10n.passport_nfc_tagInfo(type, written.capacity);
  }

  String _failure(AppLocalizations l10n, PassportTagWrite result) =>
      switch (result) {
        TagNotNdef() => l10n.passport_nfc_notNdef,
        TagReadOnly() => l10n.passport_nfc_readOnly,
        TagTooSmall(:final capacity) => widget.request.tooSmall(l10n, capacity),
        TagReadBackMismatch() => l10n.passport_nfc_readBackFailed,
        TagWriteFailed() || TagWritten() => l10n.passport_nfc_writeFailed,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final result = _result;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.passport_nfc_write, style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          if (result == null) ...[
            const Icon(Icons.nfc, size: 48),
            const SizedBox(height: 12),
            Text(l10n.passport_nfc_holdNear, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _cancel,
                child: Text(l10n.common_action_cancel),
              ),
            ),
          ] else if (result case final TagWritten written) ...[
            Icon(
              Icons.check_circle,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              l10n.passport_nfc_written,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(_tagInfo(l10n, written), textAlign: TextAlign.center),
            const SizedBox(height: 4),
            Text(
              written.plan.droppedKeys.isEmpty
                  ? l10n.passport_nfc_allFields
                  : l10n.passport_nfc_fieldsDropped(
                      written.plan.droppedKeys
                          .map((k) => widget.request.fieldLabel(l10n, k))
                          .join(', '),
                    ),
              textAlign: TextAlign.center,
            ),
            if (written.plan.includesFill) ...[
              const SizedBox(height: 4),
              Text(l10n.passport_nfc_fillIncluded, textAlign: TextAlign.center),
            ],
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.common_action_done),
              ),
            ),
          ] else ...[
            Icon(Icons.error_outline, size: 48, color: theme.colorScheme.error),
            const SizedBox(height: 12),
            Text(_failure(l10n, result), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.common_action_close),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _write,
                  child: Text(l10n.passport_nfc_retry),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
