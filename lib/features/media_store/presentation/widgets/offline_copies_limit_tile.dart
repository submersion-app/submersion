import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/features/media_store/presentation/providers/offline_copies_providers.dart';
import 'package:submersion/features/media_store/presentation/widgets/offline_copies_dialogs.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _gib = 1024 * 1024 * 1024;

/// The largest limit the field takes, in GB: far past any phone, so a typo
/// of extra zeros reads as an error rather than as no limit at all.
const maxOfflineLimitGb = 100000;

/// The storage limit on offline copies (issue #5443, the diver's follow-up):
/// the newest photos and videos that fit stay on this device, older ones
/// play from the store.
class OfflineCopiesLimitTile extends ConsumerWidget {
  const OfflineCopiesLimitTile({super.key, required this.store});

  /// The store's name, for the dialog and the confirmation.
  final String store;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(offlineCopiesLimitProvider);
    final limit = state.value;
    return ListTile(
      leading: const Icon(Icons.data_usage),
      title: Text(l10n.settings_offline_limit),
      // Nothing until read: a set limit must not flash as "No limit".
      subtitle: !state.hasValue
          ? null
          : Text(
              limit == null
                  ? l10n.settings_offline_limitNone
                  : formatBytes(limit),
            ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _edit(context, ref, limit),
    );
  }

  /// Asks for the limit; a lower one asks again when it would remove copies.
  Future<void> _edit(BuildContext context, WidgetRef ref, int? current) async {
    // Read before any await: the page may be left while a dialog is open,
    // and a disposed widget's ref cannot be read.
    final notifier = ref.read(offlineCopiesLimitProvider.notifier);
    final keeperFuture = ref.read(offlineCopiesKeeperProvider.future);
    final choice = await showDialog<({int? bytes})>(
      context: context,
      builder: (context) => _LimitDialog(current: current, store: store),
    );
    if (choice == null) return;
    final next = choice.bytes;
    if (next != null && (current == null || next < current)) {
      ({int count, int bytes})? removed;
      try {
        removed = await (await keeperFuture)?.previewLimit(next);
      } on Object {
        removed = null;
      }
      if (removed != null && removed.count > 0) {
        if (!context.mounted) return;
        final confirmed = await confirmRemoveOfflineCopies(
          context,
          title: context.l10n.settings_offline_limitLowerTitle,
          count: removed.count,
          bytes: removed.bytes,
          store: store,
        );
        if (!confirmed) return;
      }
    }
    await notifier.set(next);
  }
}

/// A whole number of GB, or no limit. Pops `(bytes: n)` on Save,
/// `(bytes: null)` for No limit, and nothing on Cancel.
class _LimitDialog extends StatefulWidget {
  const _LimitDialog({required this.current, required this.store});

  final int? current;
  final String store;

  @override
  State<_LimitDialog> createState() => _LimitDialogState();
}

class _LimitDialogState extends State<_LimitDialog> {
  late final TextEditingController _controller;
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    final current = widget.current;
    _controller = TextEditingController(
      text: current == null ? '' : '${(current / _gib).round()}',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    // Whole GB only: a fraction, a minus sign or text is refused, not
    // rounded or dropped.
    final gb = switch (readNumber(
      _controller.text,
      integer: true,
      allowNegative: false,
    )) {
      NumberValue(:final value) => value.toInt(),
      _ => null,
    };
    if (gb == null || gb < 1 || gb > maxOfflineLimitGb) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop((bytes: gb * _gib));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.settings_offline_limit),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.settings_offline_limitBody(widget.store)),
          const SizedBox(height: Spacing.s16),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: l10n.settings_offline_limitField,
              errorText: _invalid
                  ? l10n.settings_offline_limitInvalid(maxOfflineLimitGb)
                  : null,
              errorMaxLines: 2,
            ),
            onChanged: (_) {
              if (_invalid) setState(() => _invalid = false);
            },
            onSubmitted: (_) => _save(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop((bytes: null)),
          child: Text(l10n.settings_offline_limitNone),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        TextButton(onPressed: _save, child: Text(l10n.common_action_save)),
      ],
    );
  }
}
