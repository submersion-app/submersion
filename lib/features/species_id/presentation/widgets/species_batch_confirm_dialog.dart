import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/theme/spacing.dart';

/// More items than this and the confirmation says the run takes a while.
const int kSpeciesBatchLongRun = 500;

/// The confirmation's width, where the screen has room for it.
const double kSpeciesBatchDialogWidth = 480;

/// What a run does with media not on this device.
enum SpeciesBatchDownloads {
  /// Downloads them and keeps the copies, as viewing them would.
  keep,

  /// Downloads them only to look, deleting each copy once looked at.
  discard,

  /// Leaves them out.
  skip,
}

/// What the diver chose in [SpeciesBatchConfirmDialog]. [fresh] looks at
/// every photo and video again, as Check again does on one dive.
/// [discardDownloads] deletes again what the run downloaded only to look.
typedef SpeciesBatchChoice = ({
  SpeciesBatchPlan plan,
  bool onDeviceOnly,
  bool fresh,
  bool discardDownloads,
});

/// The confirmation before Find species over many dives (issue #5127). It
/// opens at once and counts while it shows, chunk by chunk from [plans];
/// Cancel stops the counting. Pops a [SpeciesBatchChoice], or null.
///
/// Once photos or videos are already looked at, it offers to look at them
/// all again, for the selection, a trip or the logbook alike.
class SpeciesBatchConfirmDialog extends StatefulWidget {
  const SpeciesBatchConfirmDialog({
    super.key,
    required this.plans,
    required this.diveCount,
  });

  /// The plan as it grows; the last one is whole.
  final Stream<SpeciesBatchPlan> plans;

  /// Dives asked about, for the counting line.
  final int diveCount;

  @override
  State<SpeciesBatchConfirmDialog> createState() =>
      _SpeciesBatchConfirmDialogState();
}

class _SpeciesBatchConfirmDialogState extends State<SpeciesBatchConfirmDialog> {
  StreamSubscription<SpeciesBatchPlan>? _counting;
  SpeciesBatchPlan _plan = const SpeciesBatchPlan();
  var _counted = false;
  Object? _failure;
  var _downloads = SpeciesBatchDownloads.keep;
  var _recheck = false;

  @override
  void initState() {
    super.initState();
    _counting = widget.plans.listen(
      (plan) => setState(() => _plan = plan),
      onError: (Object e) => setState(() => _failure = e),
      onDone: () => setState(() => _counted = true),
    );
  }

  @override
  void dispose() {
    unawaited(_counting?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final counted = _counted && _failure == null;
    final canRecheck = counted && _plan.canRecheck;
    final fresh = canRecheck && _recheck;
    // What the run will do: the plan, or every photo and video again.
    final plan = fresh ? _plan.recheck : _plan;
    final canStart = counted && !plan.isEmpty;
    // Nothing to do and nothing to look at again: only OK.
    final onlyOk =
        _counted && (_failure != null || (plan.isEmpty && !canRecheck));
    return AlertDialog(
      title: Text(l10n.speciesReview_find),
      // A fixed width, narrower where the screen is: the dialog does not
      // jump as counting fills it in or a choice adds a note, and long
      // lines wrap instead of widening it.
      content: SizedBox(
        width: kSpeciesBatchDialogWidth,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_failure != null)
                Text(l10n.speciesBatch_countFailed)
              else if (!_counted)
                Row(
                  key: const ValueKey('species_batch_counting'),
                  children: [
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: Spacing.s12),
                    Expanded(
                      child: Text(
                        l10n.speciesBatch_counting(
                          _plan.divesAsked,
                          widget.diveCount,
                        ),
                      ),
                    ),
                  ],
                )
              else ...[
                // No dive with a photo or video at all is not "all checked".
                if (plan.isEmpty && _plan.recheckDives.isEmpty)
                  Text(
                    l10n.speciesBatch_noMedia,
                    key: const ValueKey('species_batch_no_media'),
                  )
                else if (plan.isEmpty)
                  Text(
                    l10n.speciesBatch_nothingToDo,
                    key: const ValueKey('species_batch_nothing'),
                  )
                else
                  Text(
                    plan.toLookAt == 0
                        ? l10n.speciesBatch_applyOnly(
                            l10n.speciesBatch_inDives(plan.dives.length),
                          )
                        : l10n.speciesBatch_toLookAt(
                            l10n.speciesBatch_dives(plan.dives.length),
                            l10n.speciesBatch_items(plan.toLookAt),
                          ),
                    key: const ValueKey('species_batch_summary'),
                  ),
                // Why a library checked for species has so much to look
                // at once a diver model arrives (issue #5887).
                if (!plan.isEmpty && plan.diversOnly > 0) ...[
                  const SizedBox(height: Spacing.s8),
                  Text(
                    l10n.speciesBatch_diversOnly(plan.diversOnly),
                    key: const ValueKey('species_batch_divers_only'),
                  ),
                ],
                if (canRecheck) ...[
                  const SizedBox(height: Spacing.s8),
                  CheckboxListTile(
                    key: const ValueKey('species_batch_recheck'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _recheck,
                    onChanged: (v) => setState(() => _recheck = v ?? false),
                    title: Text(l10n.speciesBatch_recheck),
                  ),
                  if (fresh)
                    Text(
                      l10n.speciesBatch_recheckNote,
                      key: const ValueKey('species_batch_recheck_note'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
                if (!plan.isEmpty && plan.notOnDevice > 0) ...[
                  const SizedBox(height: Spacing.s12),
                  Text(l10n.speciesBatch_notOnDevice(plan.notOnDevice)),
                  RadioGroup<SpeciesBatchDownloads>(
                    groupValue: _downloads,
                    onChanged: (v) => setState(
                      () => _downloads = v ?? SpeciesBatchDownloads.keep,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RadioListTile<SpeciesBatchDownloads>(
                          key: const ValueKey('species_batch_download'),
                          contentPadding: EdgeInsets.zero,
                          value: SpeciesBatchDownloads.keep,
                          title: Text(l10n.speciesBatch_downloadThem),
                        ),
                        RadioListTile<SpeciesBatchDownloads>(
                          key: const ValueKey('species_batch_download_discard'),
                          contentPadding: EdgeInsets.zero,
                          value: SpeciesBatchDownloads.discard,
                          title: Text(l10n.speciesBatch_downloadAndDiscard),
                          // Under the choice it explains, once chosen.
                          subtitle: _downloads == SpeciesBatchDownloads.discard
                              ? Text(
                                  l10n.speciesBatch_downloadAndDiscardNote,
                                  key: const ValueKey(
                                    'species_batch_download_discard_note',
                                  ),
                                )
                              : null,
                        ),
                        RadioListTile<SpeciesBatchDownloads>(
                          key: const ValueKey('species_batch_on_device_only'),
                          contentPadding: EdgeInsets.zero,
                          value: SpeciesBatchDownloads.skip,
                          title: Text(l10n.speciesBatch_onDeviceOnly),
                        ),
                      ],
                    ),
                  ),
                ],
                if (plan.toLookAt > kSpeciesBatchLongRun) ...[
                  const SizedBox(height: Spacing.s12),
                  Text(
                    l10n.speciesBatch_takesAWhile,
                    key: const ValueKey('species_batch_takes_a_while'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (onlyOk)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.common_action_ok),
          )
        else ...[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            key: const ValueKey('species_batch_start'),
            onPressed: canStart
                ? () => Navigator.of(context).pop<SpeciesBatchChoice>((
                    plan: plan,
                    onDeviceOnly:
                        plan.notOnDevice > 0 &&
                        _downloads == SpeciesBatchDownloads.skip,
                    fresh: fresh,
                    discardDownloads:
                        plan.notOnDevice > 0 &&
                        _downloads == SpeciesBatchDownloads.discard,
                  ))
                : null,
            child: Text(l10n.speciesBatch_start),
          ),
        ],
      ],
    );
  }
}
