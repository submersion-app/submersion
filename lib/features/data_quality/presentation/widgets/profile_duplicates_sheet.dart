import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/elapsed_duration_format.dart';
import 'package:submersion/features/data_quality/data/services/profile_duplicate_merge_service.dart';
import 'package:submersion/features/data_quality/presentation/widgets/dive_identity_label.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Merges the chosen pairs, reporting each as it finishes.
typedef ProfileDuplicatesRun =
    Future<ProfileDuplicateMergeResult> Function(
      List<ProfileDuplicatePair> chosen,
      void Function(int done, int total) onProgress,
    );

/// Lists the pairs found by depth profile, all ticked, and merges the ticked
/// ones once confirmed (issue #6392). Each pair can be swapped, so the other
/// of its dives stays. Resolves to the run's result, or null when the diver
/// cancels.
Future<ProfileDuplicateMergeResult?> showProfileDuplicatesSheet(
  BuildContext context, {
  required List<ProfileDuplicatePair> pairs,
  required DiveIdentityLabel? Function(String diveId) identityOf,
  required String Function(double meters) formatDepth,
  required ProfileDuplicatesRun run,
}) {
  return showModalBottomSheet<ProfileDuplicateMergeResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // A drag would close it mid-run; PopScope below blocks the barrier and
    // Back while the run goes, so the summary and its Undo always appear.
    enableDrag: false,
    builder: (_) => _ProfileDuplicatesSheet(
      pairs: pairs,
      identityOf: identityOf,
      formatDepth: formatDepth,
      run: run,
    ),
  );
}

class _ProfileDuplicatesSheet extends StatefulWidget {
  const _ProfileDuplicatesSheet({
    required this.pairs,
    required this.identityOf,
    required this.formatDepth,
    required this.run,
  });

  final List<ProfileDuplicatePair> pairs;
  final DiveIdentityLabel? Function(String diveId) identityOf;
  final String Function(double meters) formatDepth;
  final ProfileDuplicatesRun run;

  @override
  State<_ProfileDuplicatesSheet> createState() =>
      _ProfileDuplicatesSheetState();
}

class _ProfileDuplicatesSheetState extends State<_ProfileDuplicatesSheet> {
  /// As the sheet got them, apart from the ones the diver swapped.
  late List<ProfileDuplicatePair> _pairs = widget.pairs;

  /// The indices in [_pairs] of the ticked ones.
  late Set<int> _chosen = _all;
  double? _progress;

  /// Read once: the run rewrites the dives, and a lookup meanwhile finds them
  /// reloading or gone.
  late final Map<String, DiveIdentityLabel?> _identities;

  @override
  void initState() {
    super.initState();
    _identities = {
      for (final pair in widget.pairs)
        for (final id in [pair.keepDiveId, pair.mergeDiveId])
          id: widget.identityOf(id),
    };
  }

  bool get _running => _progress != null;

  Set<int> get _all => {for (var i = 0; i < widget.pairs.length; i++) i};

  Future<void> _start() async {
    final chosen = [
      for (final (i, pair) in _pairs.indexed)
        if (_chosen.contains(i)) pair,
    ];
    setState(() => _progress = 0);
    final result = await widget.run(chosen, (done, total) {
      if (mounted) setState(() => _progress = done / total);
    });
    if (mounted) Navigator.of(context).pop(result);
  }

  void _toggle(int index, bool chosen) => setState(
    () => _chosen = chosen ? {..._chosen, index} : _chosen.difference({index}),
  );

  void _swap(int index) => setState(
    () => _pairs = [
      for (final (i, pair) in _pairs.indexed)
        i == index ? pair.swapped() : pair,
    ],
  );

  /// The dive, led by the computer that recorded it: which of the two to keep
  /// is often a question of the computer.
  String _name(AppLocalizations l10n, String diveId, String? computer) => [
    ?computer,
    _identities[diveId]?.headline ?? l10n.dataQuality_dive_unknown,
  ].join(kDiveIdentitySeparator);

  String _details(AppLocalizations l10n, ProfileDuplicatePair pair) {
    return [
      l10n.dataQuality_profileMerge_adds(
        _name(l10n, pair.mergeDiveId, pair.mergeComputer),
      ),
      [
        pair.clockDifference < const Duration(minutes: 1)
            ? l10n.dataQuality_profileMerge_sameClock
            : l10n.dataQuality_profileMerge_clockApart(
                formatElapsed(l10n, pair.clockDifference),
              ),
        l10n.dataQuality_profileMerge_depthDifference(
          widget.formatDepth(pair.meanDepthDifference),
        ),
      ].join(kDiveIdentitySeparator),
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final total = _pairs.length;
    final count = _chosen.length;
    return PopScope(
      canPop: !_running,
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.dataQuality_profileMerge_title,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: Spacing.s8),
                Flexible(
                  // One list, explanation included: on a phone with large
                  // text it would otherwise leave the pairs no room.
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: total + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(l10n.dataQuality_profileMerge_body),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              tristate: true,
                              value: count == total
                                  ? true
                                  : count == 0
                                  ? false
                                  : null,
                              onChanged: _running
                                  ? null
                                  : (_) => setState(
                                      () => _chosen = count == total
                                          ? const {}
                                          : _all,
                                    ),
                              title: Text(
                                l10n.dataQuality_profileMerge_selected(
                                  count,
                                  total,
                                ),
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            const Divider(height: 1),
                          ],
                        );
                      }
                      final pair = _pairs[index - 1];
                      // Beside the tile, not in it: the tile merges what it
                      // holds into one node for a screen reader.
                      return Row(
                        children: [
                          Expanded(
                            child: CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              isThreeLine: true,
                              value: _chosen.contains(index - 1),
                              onChanged: _running
                                  ? null
                                  : (value) =>
                                        _toggle(index - 1, value ?? false),
                              title: Text(
                                _name(l10n, pair.keepDiveId, pair.keepComputer),
                              ),
                              subtitle: Text(_details(l10n, pair)),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.swap_vert),
                            tooltip: l10n.dataQuality_profileMerge_swap,
                            onPressed: _running ? null : () => _swap(index - 1),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: Spacing.s16),
                if (_running)
                  LinearProgressIndicator(value: _progress)
                else
                  OverflowBar(
                    alignment: MainAxisAlignment.end,
                    spacing: Spacing.s8,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(
                          MaterialLocalizations.of(context).cancelButtonLabel,
                        ),
                      ),
                      FilledButton(
                        onPressed: count == 0 ? null : _start,
                        child: Text(
                          l10n.dataQuality_profileMerge_confirm(count),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
