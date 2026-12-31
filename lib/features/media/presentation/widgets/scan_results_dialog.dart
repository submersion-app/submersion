import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/trip_media_scanner.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Result returned from the scan results dialog.
class ScanDialogResult {
  /// Whether the user confirmed the linking action.
  final bool confirmed;

  /// Photos selected for linking, keyed by dive.
  /// Only includes dives the user has checked.
  final Map<Dive, List<AssetInfo>> selectedPhotos;

  /// Photos taken off the dives that go on the trip itself (issue #1746);
  /// empty when the diver unticked them.
  final List<AssetInfo> tripPhotos;

  /// Stored trip photos to move to a dive, by media id.
  final Map<String, Dive> moves;

  const ScanDialogResult({
    required this.confirmed,
    required this.selectedPhotos,
    this.tripPhotos = const [],
    this.moves = const {},
  });

  /// Result when user cancels the dialog.
  static const ScanDialogResult cancelled = ScanDialogResult(
    confirmed: false,
    selectedPhotos: {},
  );
}

/// Bottom sheet dialog that shows scan results with selection options.
///
/// Displays photos matched to dives with checkboxes to select which
/// dives' photos should be linked. All dives are checked by default.
class ScanResultsDialog extends ConsumerStatefulWidget {
  final ScanResult scanResult;

  const ScanResultsDialog({super.key, required this.scanResult});

  @override
  ConsumerState<ScanResultsDialog> createState() => _ScanResultsDialogState();
}

class _ScanResultsDialogState extends ConsumerState<ScanResultsDialog> {
  /// Track which dives are selected for linking.
  late Map<Dive, bool> _selectedDives;

  /// Which dives' stored trip photos are moved to them (issue #1746).
  late Map<Dive, bool> _selectedMoves;

  /// Whether the photos off the dives go on the trip itself: ticked when
  /// the trip has dives, unticked when it has none (every photo in the
  /// trip's dates would otherwise be taken).
  late bool _keepOffDive;

  @override
  void initState() {
    super.initState();
    // Initialize all dives as selected
    _selectedDives = Map.fromEntries(
      widget.scanResult.matchedByDive.keys.map((dive) => MapEntry(dive, true)),
    );
    _selectedMoves = {
      for (final dive in widget.scanResult.movable.keys) dive: true,
    };
    _keepOffDive = widget.scanResult.tripHasDives;
  }

  /// Count of photos chosen: the selected dives', the off-dive group's and
  /// the moves'.
  int get _selectedCount {
    int count = 0;
    for (final entry in widget.scanResult.matchedByDive.entries) {
      if (_selectedDives[entry.key] == true) {
        count += entry.value.length;
      }
    }
    if (_keepOffDive) count += widget.scanResult.unmatched.length;
    for (final entry in widget.scanResult.movable.entries) {
      if (_selectedMoves[entry.key] == true) count += entry.value.length;
    }
    return count;
  }

  /// Build the map of selected photos for the result.
  Map<Dive, List<AssetInfo>> _buildSelectedPhotos() {
    final Map<Dive, List<AssetInfo>> result = {};
    for (final entry in widget.scanResult.matchedByDive.entries) {
      if (_selectedDives[entry.key] == true) {
        result[entry.key] = entry.value;
      }
    }
    return result;
  }

  void _onLink() {
    final result = ScanDialogResult(
      confirmed: true,
      selectedPhotos: _buildSelectedPhotos(),
      tripPhotos: _keepOffDive ? widget.scanResult.unmatched : const [],
      moves: {
        for (final entry in widget.scanResult.movable.entries)
          if (_selectedMoves[entry.key] == true)
            for (final item in entry.value) item.id: entry.key,
      },
    );
    Navigator.of(context).pop(result);
  }

  void _onCancel() {
    Navigator.of(context).pop(ScanDialogResult.cancelled);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final scanResult = widget.scanResult;

    // Check for empty state
    if (scanResult.totalNewPhotos == 0 && scanResult.movable.isEmpty) {
      return _buildEmptyState(colorScheme, textTheme);
    }

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Handle bar
          _buildHandleBar(colorScheme),
          const SizedBox(height: 8),

          // Title
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              context.l10n.media_scanResults_foundNewPhotos(
                scanResult.totalNewPhotos,
              ),
              style: textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: 8),

          // Already linked message
          if (scanResult.alreadyLinkedCount > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                context.l10n.media_scanResults_alreadyLinked(
                  scanResult.alreadyLinkedCount,
                ),
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),

          const SizedBox(height: 8),
          const Divider(height: 1),

          // Dive list with checkboxes
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  // Matched dives
                  ..._buildDiveItems(colorScheme, textTheme),

                  // Photos off the dives, kept on the trip (issue #1746)
                  if (scanResult.unmatched.isNotEmpty)
                    _buildOffDiveItem(textTheme),

                  // Stored trip photos that now fall in a dive
                  ..._buildMoveItems(textTheme),
                ],
              ),
            ),
          ),

          // Action buttons
          const Divider(height: 1),
          _buildActionButtons(colorScheme),
        ],
      ),
    );
  }

  Widget _buildHandleBar(ColorScheme colorScheme) {
    return ExcludeSemantics(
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
    );
  }

  List<Widget> _buildDiveItems(ColorScheme colorScheme, TextTheme textTheme) {
    final units = ref.watch(unitFormatterProvider);
    final sortedDives = widget.scanResult.matchedByDive.keys.toList()
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));

    return sortedDives.map((dive) {
      final photoCount = widget.scanResult.matchedByDive[dive]?.length ?? 0;
      final isSelected = _selectedDives[dive] == true;

      // Build dive subtitle
      final siteName =
          dive.site?.name ?? context.l10n.media_scanResults_unknownSite;
      final dateStr = units.formatDate(dive.dateTime);
      final timeStr = units.formatTime(dive.effectiveEntryTime);

      return CheckboxListTile(
        value: isSelected,
        onChanged: (value) {
          setState(() {
            _selectedDives[dive] = value ?? false;
          });
        },
        title: Text(
          dive.diveNumber != null
              ? context.l10n.media_scanResults_diveNumber(dive.diveNumber!)
              : siteName,
          style: textTheme.titleMedium,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (dive.diveNumber != null)
              Text(
                siteName,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            Row(
              children: [
                Icon(
                  Icons.calendar_today,
                  size: 14,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  '$dateStr at $timeStr',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
        secondary: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? colorScheme.primaryContainer
                : colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            '$photoCount',
            style: textTheme.labelLarge?.copyWith(
              color: isSelected
                  ? colorScheme.onPrimaryContainer
                  : colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        controlAffinity: ListTileControlAffinity.leading,
      );
    }).toList();
  }

  Widget _buildOffDiveItem(TextTheme textTheme) {
    final count = widget.scanResult.unmatched.length;
    return CheckboxListTile(
      value: _keepOffDive,
      onChanged: (value) => setState(() => _keepOffDive = value ?? false),
      title: Text(
        context.l10n.media_scanResults_offDiveTitle,
        style: textTheme.titleMedium,
      ),
      subtitle: Text(context.l10n.media_scanResults_offDiveSubtitle),
      secondary: _CountBadge(count: count, selected: _keepOffDive),
      controlAffinity: ListTileControlAffinity.leading,
    );
  }

  List<Widget> _buildMoveItems(TextTheme textTheme) {
    final movable = widget.scanResult.movable;
    final dives = movable.keys.toList()
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    return [
      for (final dive in dives)
        CheckboxListTile(
          value: _selectedMoves[dive] == true,
          onChanged: (value) =>
              setState(() => _selectedMoves[dive] = value ?? false),
          title: Text(
            dive.diveNumber != null
                ? context.l10n.media_scanResults_diveNumber(dive.diveNumber!)
                : dive.site?.name ?? context.l10n.media_scanResults_unknownSite,
            style: textTheme.titleMedium,
          ),
          subtitle: Text(
            context.l10n.media_scanResults_moveSubtitle(movable[dive]!.length),
          ),
          secondary: _CountBadge(
            count: movable[dive]!.length,
            selected: _selectedMoves[dive] == true,
          ),
          controlAffinity: ListTileControlAffinity.leading,
        ),
    ];
  }

  Widget _buildActionButtons(ColorScheme colorScheme) {
    final selectedCount = _selectedCount;
    final hasSelection = selectedCount > 0;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _onCancel,
              child: Text(context.l10n.media_scanResults_cancelButton),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: hasSelection ? _onLink : null,
              child: Text(
                hasSelection
                    ? context.l10n.media_scanResults_linkCountButton(
                        selectedCount,
                      )
                    : context.l10n.media_scanResults_linkButton,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme colorScheme, TextTheme textTheme) {
    final hasAlreadyLinked = widget.scanResult.alreadyLinkedCount > 0;
    final message = hasAlreadyLinked
        ? context.l10n.media_scanResults_allPhotosLinked
        : context.l10n.media_scanResults_noPhotosFound;

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle bar
          _buildHandleBar(colorScheme),
          const SizedBox(height: 24),

          // Checkmark icon
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              hasAlreadyLinked ? Icons.check : Icons.photo_library_outlined,
              size: 32,
              color: colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: 16),

          // Message
          Text(message, style: textTheme.titleMedium),
          const SizedBox(height: 8),

          if (hasAlreadyLinked)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                context.l10n.media_scanResults_allPhotosLinkedDescription(
                  widget.scanResult.alreadyLinkedCount,
                ),
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),

          const SizedBox(height: 24),

          // OK button
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () =>
                    Navigator.of(context).pop(ScanDialogResult.cancelled),
                child: Text(context.l10n.media_scanResults_okButton),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// Shows the scan results dialog as a bottom sheet.
///
/// Returns a [ScanDialogResult] indicating whether the user confirmed
/// and which photos were selected for linking.
Future<ScanDialogResult> showScanResultsDialog({
  required BuildContext context,
  required ScanResult scanResult,
}) async {
  final result = await showModalBottomSheet<ScanDialogResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => DraggableScrollableSheet(
      initialChildSize: 0.5,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, scrollController) =>
          ScanResultsDialog(scanResult: scanResult),
    ),
  );

  return result ?? ScanDialogResult.cancelled;
}

/// The count pill at the end of a scan result row.
class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count, required this.selected});

  final int count;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s12,
        vertical: Spacing.s6,
      ),
      decoration: BoxDecoration(
        color: selected
            ? colorScheme.primaryContainer
            : colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Radii.r16),
      ),
      child: Text(
        '$count',
        style: textTheme.labelLarge?.copyWith(
          color: selected
              ? colorScheme.onPrimaryContainer
              : colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
