import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/sync/sync_time_text.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The bar above every page of a view-only browser (issue #4165): that it is
/// view only, when its logbook was last updated, and a way to update it now.
///
/// It keeps the status bar's height clear itself, so what stands below it
/// goes in a [BelowViewOnlyBar].
class ViewOnlyBar extends ConsumerStatefulWidget {
  const ViewOnlyBar({super.key, this.now = DateTime.now});

  final DateTime Function() now;

  @override
  ConsumerState<ViewOnlyBar> createState() => _ViewOnlyBarState();
}

class _ViewOnlyBarState extends ConsumerState<ViewOnlyBar> {
  static const _buttonSize = Size(Spacing.s48, Spacing.s40);
  static const _iconSize = 20.0;

  /// Keeps "5 minutes ago" true while nothing else redraws the bar.
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sync = ref.watch(syncStateProvider);
    final units = ref.watch(unitFormatterProvider);
    final updating = sync.inFlight || sync.status == SyncStatus.syncing;
    final outOfDate =
        !updating &&
        (sync.behind != null ||
            sync.movedMarker != null ||
            sync.needsPassphrase ||
            sync.status == SyncStatus.error);
    final lastSync = sync.lastSync;
    final status = updating
        ? l10n.viewOnly_bar_updating
        : outOfDate
        ? l10n.viewOnly_bar_behind
        : lastSync == null
        ? l10n.viewOnly_bar_never
        : l10n.viewOnly_bar_lastUpdated(
            syncTimeText(l10n, units, lastSync, now: widget.now()),
          );
    final small = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return Material(
      color: scheme.surfaceContainerHigh,
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                // The Sync page says why the logbook is not up to date.
                onTap: () => context.push('/settings/cloud-sync'),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: Spacing.s16,
                    top: Spacing.s8,
                    bottom: Spacing.s8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        outOfDate
                            ? Icons.warning_amber_rounded
                            : Icons.visibility_outlined,
                        size: _iconSize,
                        color: outOfDate
                            ? StatusColors.of(context).warn.accent
                            : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: Spacing.s8),
                      Expanded(
                        child: Wrap(
                          spacing: Spacing.s12,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              l10n.viewOnly_title,
                              style: theme.textTheme.labelLarge,
                            ),
                            Text(status, style: small),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (updating)
              SizedBox.fromSize(
                size: _buttonSize,
                child: const Center(
                  child: SizedBox.square(
                    dimension: Spacing.s16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else
              IconButton(
                icon: const Icon(Icons.refresh, size: _iconSize),
                tooltip: l10n.viewOnly_bar_refresh,
                style: IconButton.styleFrom(
                  minimumSize: _buttonSize,
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () =>
                    ref.read(syncStateProvider.notifier).performSync(),
              ),
          ],
        ),
      ),
    );
  }
}

/// What stands below a [ViewOnlyBar], which already keeps the status bar
/// clear.
class BelowViewOnlyBar extends StatelessWidget {
  const BelowViewOnlyBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.removePadding(context: context, removeTop: true, child: child);
}
