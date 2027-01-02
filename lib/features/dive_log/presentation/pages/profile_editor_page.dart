import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/data/services/profile_editing_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_series_revision.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_waypoint.dart';
import 'package:submersion/features/dive_log/domain/services/profile_series_owner.dart';
import 'package:submersion/features/dive_log/domain/services/source_name_resolver.dart';
import 'package:submersion/features/dive_log/presentation/helpers/refresh_after_source_removal.dart';
import 'package:submersion/features/dive_log/presentation/helpers/source_name_labels.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_editor_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/editor_context_panel.dart';
import 'package:submersion/features/dive_log/presentation/widgets/editor_toolbar.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_editor_app_bar.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_editor_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/remove_source_flow.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/fetch_conditions_flow.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Page for editing a dive profile's depth data.
///
/// Provides tools for smoothing, outlier removal, range manipulation,
/// and manual drawing via waypoints.
class ProfileEditorPage extends ConsumerStatefulWidget {
  final String diveId;
  final EditorMode? initialMode;

  /// The data source whose samples the editor starts from, chosen in the
  /// "Choose starting profile" sheet. Null edits the dive's profile, which
  /// is that one source's on a dive with a single source of samples. Saving
  /// an edit of a non-primary source makes that source primary (#3066).
  final String? sourceId;

  const ProfileEditorPage({
    super.key,
    required this.diveId,
    this.initialMode,
    this.sourceId,
  });

  @override
  ConsumerState<ProfileEditorPage> createState() => _ProfileEditorPageState();
}

class _ProfileEditorPageState extends ConsumerState<ProfileEditorPage> {
  late StateNotifierProvider<ProfileEditorNotifier, ProfileEditorState>
  _editorProvider;
  List<DiveProfilePoint>? _lastProfile;
  bool _didApplyProfileChange = false;

  /// Remove This Source is running: the editor may not be left until it
  /// reports, and once the source is gone the editor keeps showing its last
  /// profile through the exit transition rather than "no profile data".
  bool _removingSource = false;

  void _initializeProvider(List<DiveProfilePoint> profile) {
    final previous = _lastProfile;
    if (previous != null) {
      // diveProvider re-emits a fresh list on every dive-detail table tick
      // (a sync, a tank edit), so compare contents rather than identity.
      if (listEquals(previous, profile)) return;
      // Never throw away unsaved edits for a profile that changed underneath
      // the editor; the revision selector is disabled while edits are pending.
      if (ref.read(_editorProvider).hasChanges) return;
    }

    _lastProfile = profile;

    _editorProvider =
        StateNotifierProvider.autoDispose<
          ProfileEditorNotifier,
          ProfileEditorState
        >((ref) {
          final notifier = ProfileEditorNotifier(
            originalProfile: profile,
            editingService: ProfileEditingService(),
          );
          if (widget.initialMode != null) {
            notifier.setMode(widget.initialMode!);
          }
          return notifier;
        });
  }

  Future<bool> _onWillPop() async {
    final state = ref.read(_editorProvider);
    if (!state.hasChanges) return true;

    final shouldDiscard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.forms_discard_title),
        content: Text(context.l10n.diveLog_profileEditor_discardBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.forms_discard_discard),
          ),
        ],
      ),
    );
    return shouldDiscard ?? false;
  }

  Future<void> _handleSave() async {
    final state = ref.read(_editorProvider);
    if (!state.hasChanges) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.diveLog_profileEditor_saveTitle),
        content: Text(context.l10n.diveLog_profileEditor_saveBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.common_action_save),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final conditions = ref.read(bulkConditionsServiceProvider);
    final Map<String, DateTime> before;
    try {
      final repository = ref.read(diveRepositoryProvider);
      before = await readWeatherTimes(conditions, {widget.diveId});
      await repository.saveEditedProfileWithKind(
        diveId: widget.diveId,
        editedPoints: state.editedProfile,
        editKind: state.revisionEditKindToken,
        sourceId: widget.sourceId,
      );
      ref.invalidate(diveProvider(widget.diveId));
      ref.invalidate(diveProfileProvider(widget.diveId));
      if (widget.sourceId != null) {
        ref.invalidate(sourceProfilesProvider(widget.diveId));
        ref.invalidate(diveDataSourcesProvider(widget.diveId));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.diveLog_profileEditor_saveFailed('$e')),
          ),
        );
      }
      return;
    }

    if (mounted) {
      _didApplyProfileChange = true;
      await _offerWeather(conditions, before);
      if (mounted) context.pop(true);
    }
  }

  /// Asks about weather fetched for the time the dive had [before]: a save, a
  /// revision switch and a deletion can each make another source primary, and
  /// the dive then takes that one's time (issue #6272).
  Future<void> _offerWeather(
    BulkConditionsService conditions,
    Map<String, DateTime> before,
  ) async {
    final replaced = await offerWeatherForMovedDives(
      context: context,
      service: conditions,
      before: before,
    );
    if (replaced != null && mounted) {
      ref.invalidate(diveProvider(widget.diveId));
    }
  }

  Future<void> _handleDeleteProfileSeries({
    required String diveId,
    required String seriesId,
    required bool isComputerImport,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final l10n = context.l10n;
        return AlertDialog(
          title: Text(l10n.diveLog_profileEditor_deleteProfile_title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.diveLog_profileEditor_deleteProfile_permanentWarning),
              if (isComputerImport) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 18,
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.diveLog_profileEditor_deleteProfile_computerImportWarning,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onErrorContainer,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.common_action_cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              child: Text(l10n.diveLog_profileEditor_deleteProfile_confirmNow),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    try {
      final repository = ref.read(diveRepositoryProvider);
      final conditions = ref.read(bulkConditionsServiceProvider);
      final before = await readWeatherTimes(conditions, {diveId});
      await repository.deleteProfileSeriesWithHistoryForDive(diveId, seriesId);

      if (!mounted) return;
      ref.invalidate(diveProvider(diveId));
      ref.invalidate(diveProfileProvider(diveId));
      ref.invalidate(profileSeriesHistoryProvider(diveId));
      ref.invalidate(sourceProfilesProvider(diveId));
      ref.invalidate(diveDataSourcesProvider(diveId));

      _didApplyProfileChange = true;
      await _offerWeather(conditions, before);
      if (!mounted) return;
      context.pop(true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.diveLog_profileEditor_deleteProfile_failed,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final sourceId = widget.sourceId;
    if (sourceId != null) return _buildFromSource(sourceId);

    final diveAsync = ref.watch(diveProvider(widget.diveId));

    return diveAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: Text(context.l10n.diveLog_profileEditor_title)),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: Text(context.l10n.diveLog_profileEditor_title)),
        body: Center(
          child: Text(
            context.l10n.diveLog_profileEditor_errorLoadingDive('$error'),
          ),
        ),
      ),
      data: (dive) {
        if (dive == null || dive.profile.isEmpty) {
          return Scaffold(
            appBar: AppBar(
              title: Text(context.l10n.diveLog_profileEditor_title),
            ),
            body: Center(
              child: Text(context.l10n.diveLog_profileEditor_noProfileData),
            ),
          );
        }

        _initializeProvider(dive.profile);

        return _buildEditor();
      },
    );
  }

  /// Starts the editor from one data source's own samples rather than the
  /// dive's primary profile.
  Widget _buildFromSource(String sourceId) {
    final profilesAsync = ref.watch(sourceProfilesProvider(widget.diveId));

    return profilesAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: Text(context.l10n.diveLog_profileEditor_title)),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: Text(context.l10n.diveLog_profileEditor_title)),
        body: Center(
          child: Text(
            context.l10n.diveLog_profileEditor_errorLoadingDive('$error'),
          ),
        ),
      ),
      data: (profiles) {
        final points =
            profiles[sourceId]?.points ??
            (_removingSource ? _lastProfile : null) ??
            const [];
        if (points.isEmpty) {
          return Scaffold(
            appBar: AppBar(
              title: Text(context.l10n.diveLog_profileEditor_title),
            ),
            body: Center(
              child: Text(context.l10n.diveLog_profileEditor_noProfileData),
            ),
          );
        }

        _initializeProvider(points);

        // Sources are keyed primary first.
        return _buildEditor(
          showRevisions: profiles.keys.firstOrNull == sourceId,
        );
      },
    );
  }

  /// [showRevisions] is false while editing a source other than the
  /// primary, whose revision history the app bar selector shows.
  Widget _buildEditor({bool showRevisions = true}) {
    final state = ref.watch(_editorProvider);
    final notifier = ref.read(_editorProvider.notifier);
    final historyAsync = showRevisions
        ? ref.watch(profileSeriesHistoryProvider(widget.diveId))
        : null;
    final history = historyAsync?.valueOrNull;
    final activeRevision = (history == null || history.isEmpty)
        ? null
        : history.firstWhere((r) => r.isActive, orElse: () => history.first);
    final canDeleteProfile =
        showRevisions &&
        !state.hasChanges &&
        history != null &&
        history.length > 1 &&
        activeRevision != null;
    final l10n = context.l10n;
    final removableSource = _removableSource();
    // Said under the Cleanup buttons, since a disabled button alone left
    // divers thinking the editor could not remove anything (issue #4972).
    final String? deleteProfileHint;
    if (state.hasChanges) {
      // Names what waits: the outlier and trim tools keep working.
      deleteProfileHint = removableSource != null
          ? l10n.diveLog_profileEditor_unsavedEditsHintWithSource
          : l10n.diveLog_profileEditor_unsavedEditsHint;
    } else if (!showRevisions) {
      deleteProfileHint = l10n.diveLog_profileEditor_deleteProfile_notPrimary;
    } else if (history == null && (historyAsync?.hasError ?? false)) {
      deleteProfileHint =
          l10n.diveLog_profileEditor_deleteProfile_historyFailed;
    } else if (history != null && history.length == 1) {
      // An empty history has no revision to call the only one, so it says
      // nothing rather than something untrue.
      deleteProfileHint = l10n.diveLog_profileEditor_deleteProfile_onlyRevision;
    } else {
      deleteProfileHint = null;
    }

    return PopScope(
      canPop: !state.hasChanges && !_removingSource,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _removingSource) return;
        final shouldPop = await _onWillPop();
        if (shouldPop && mounted) {
          context.pop(_didApplyProfileChange);
        }
      },
      child: Scaffold(
        appBar: ProfileEditorAppBar.forScreen(
          context,
          // The revision history is the primary profile's lineage, so
          // switching it would reload a profile other than the source being
          // edited. A history known to be empty has nothing to show.
          revisionControl: showRevisions && !(history?.isEmpty ?? false)
              ? _buildProfileRevisionControl(
                  context,
                  ref,
                  widget.diveId,
                  enabled: !state.hasChanges,
                )
              : null,
          onUndo: state.undoStack.isNotEmpty ? notifier.undo : null,
          onSave: state.hasChanges ? _handleSave : null,
        ),
        body: Column(
          children: [
            Expanded(
              child: ProfileEditorChart(
                originalProfile: state.originalProfile,
                editedProfile: state.editedProfile,
                outliers: state.detectedOutliers,
                waypoints: state.waypoints,
                selectedRange: state.selectedRange,
                mode: state.mode,
                onTap: (timestamp, depth) {
                  if (state.mode == EditorMode.draw) {
                    notifier.addWaypoint(
                      ProfileWaypoint(timestamp: timestamp, depth: depth),
                    );
                  }
                },
                onRangeChanged: (start, end) =>
                    notifier.setSelectedRange(start: start, end: end),
                onRangeCleared: notifier.clearSelectedRange,
              ),
            ),
            EditorToolbar(
              mode: state.mode,
              onModeChanged: (mode) => notifier.setMode(mode),
            ),
            EditorContextPanel(
              mode: state.mode,
              notifier: notifier,
              outlierCount: state.detectedOutliers?.length,
              selectedRange: state.selectedRange,
              hasWaypoints: state.waypoints?.isNotEmpty ?? false,
              canDeleteProfile: canDeleteProfile,
              onDeleteProfile: canDeleteProfile
                  ? () => _handleDeleteProfileSeries(
                      diveId: widget.diveId,
                      seriesId: activeRevision.seriesId,
                      // A series a computer recorded keeps its computer id
                      // whatever its revision kind says: a reading added
                      // beside another computer's is stored as 'create'.
                      // An edit never has one.
                      isComputerImport:
                          activeRevision.computerId != null ||
                          activeRevision.revisionKind == 'computer_import',
                    )
                  : null,
              deleteProfileHint: deleteProfileHint,
              showRemoveSource: removableSource != null,
              onRemoveSource:
                  removableSource != null &&
                      !state.hasChanges &&
                      !_removingSource
                  ? () => _handleRemoveSource(removableSource)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  /// The source this editor started from, when Remove This Source can take
  /// it off the dive: the dive has another source, and this one does not
  /// share its computer with another, which the removal refuses. Null for
  /// the dive's profile on a single-source dive.
  DiveDataSource? _removableSource() {
    final sourceId = widget.sourceId;
    if (sourceId == null) return null;
    final sources =
        ref.watch(diveDataSourcesProvider(widget.diveId)).value ?? const [];
    if (sources.length < 2) return null;
    final source = sources.where((s) => s.id == sourceId).firstOrNull;
    if (source == null) return null;
    // Asked of the raw rows, which the display list above collapses. Not
    // offered until the answer is in, nor when it could not be read.
    final sharesComputer = ref
        .watch(
          sourceSharesComputerProvider((
            diveId: widget.diveId,
            sourceId: sourceId,
          )),
        )
        .valueOrNull;
    return sharesComputer == false ? source : null;
  }

  /// Removes the source being edited with everything it owns, through the
  /// flow the Data Sources menu runs (issue #4393), then leaves the editor:
  /// the profile it shows is gone. Like that menu on the dive page, it
  /// offers no Undo; the removal reverts from History (issue #4527).
  Future<void> _handleRemoveSource(DiveDataSource source) async {
    // A second tap while the first removal is still running would start a
    // second flow, whose failure would clear the flag the first relies on.
    if (_removingSource) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final diveId = widget.diveId;
    setState(() => _removingSource = true);
    var removed = false;
    try {
      removed = await removeSourceWithUndo(
        context,
        ref,
        diveId: diveId,
        sourceId: source.id,
        sourceName: resolveSourceName(source, sourceNameLabelsFor(context)),
        afterChange: () => refreshAfterSourceRemoval(
          container,
          diveId: diveId,
          sourceId: source.id,
        ),
        offerUndo: false,
      );
    } finally {
      // Kept after a removal, so the editor stays as it was through the
      // exit transition.
      if (!removed && mounted) setState(() => _removingSource = false);
    }
    if (!removed || !mounted) return;
    _didApplyProfileChange = true;
    context.pop(true);
  }

  /// Switching revisions reloads the editor, so [enabled] is false while
  /// the session has unsaved edits that the switch would discard.
  Widget _buildProfileRevisionControl(
    BuildContext context,
    WidgetRef ref,
    String diveId, {
    required bool enabled,
  }) {
    final historyAsync = ref.watch(profileSeriesHistoryProvider(diveId));
    final sources =
        ref.watch(diveDataSourcesProvider(diveId)).value ?? const [];
    final sourceLabels = sourceNameLabelsFor(context);
    final units = ref.watch(unitFormatterProvider);
    return historyAsync.when(
      loading: () => const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      error: (_, _) => Icon(
        Icons.history_toggle_off,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      data: (revisions) {
        if (revisions.isEmpty) {
          return const SizedBox.shrink();
        }

        final active = revisions.firstWhere(
          (r) => r.isActive,
          orElse: () => revisions.first,
        );

        final activeLabel =
            '${_revisionKindLabel(context, active.revisionKind)} · '
            '${_formatRevisionCreatedAt(units, active.createdAt)}';

        return PopupMenuButton<String>(
          tooltip: context.l10n.diveLog_profileEditor_revisionSelectorTooltip,
          enabled: enabled,
          onSelected: (seriesId) async {
            if (seriesId == active.seriesId) return;
            final repository = ref.read(diveRepositoryProvider);
            final conditions = ref.read(bulkConditionsServiceProvider);
            final before = await readWeatherTimes(conditions, {diveId});
            try {
              await repository.setActiveProfileSeries(diveId, seriesId);
              if (!mounted) return;
              _didApplyProfileChange = true;
              // Invalidate profile-related providers to refresh the editor.
              // The switch can change the primary source too (issue #3067).
              ref.invalidate(diveProvider(diveId));
              ref.invalidate(diveProfileProvider(diveId));
              ref.invalidate(profileSeriesHistoryProvider(diveId));
              // An editor started from the primary source reads it here.
              ref.invalidate(sourceProfilesProvider(diveId));
              ref.invalidate(diveDataSourcesProvider(diveId));
              await _offerWeather(conditions, before);
            } catch (_) {
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    context.l10n.diveLog_profileEditor_revisionSwitchFailed,
                  ),
                ),
              );
            }
          },
          itemBuilder: (_) => [
            for (final revision in revisions)
              CheckedPopupMenuItem<String>(
                value: revision.seriesId,
                checked: revision.isActive,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_revisionKindLabel(context, revision.revisionKind)),
                    Text(
                      _formatRevisionCreatedAt(units, revision.createdAt),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    for (final detail in _revisionDetails(
                      context,
                      revision,
                      sources,
                      sourceLabels,
                    ))
                      Text(
                        detail,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.history,
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    activeLabel,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.arrow_drop_down,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Extra lines under a revision entry: the source it belongs to when the
  /// dive has more than one, so two "Computer Import" entries can be told
  /// apart, and what a legacy entry is. Sources sharing a name are told
  /// apart by file ([tankSourceName]).
  List<String> _revisionDetails(
    BuildContext context,
    ProfileSeriesRevision revision,
    List<DiveDataSource> sources,
    SourceNameLabels labels,
  ) {
    final owner = sources.length > 1
        ? owningDataSource(
            sourceId: revision.sourceId,
            computerId: revision.computerId,
            sources: sources,
          )
        : null;
    final ownerName = owner == null
        ? null
        : tankSourceName(
            computerId: owner.computerId,
            sourceId: owner.id,
            sources: sources,
            labels: labels,
          );
    return [
      ?ownerName,
      if (revision.revisionKind == 'legacy')
        context.l10n.diveLog_profileEditor_revisionLegacyHint,
    ];
  }

  String _revisionKindLabel(BuildContext context, String revisionKind) =>
      switch (revisionKind) {
        final String s when _extractEditTypeToken(s) != null =>
          '${context.l10n.diveLog_detail_profileRevision_kind_edit}: '
              '${_revisionEditTypeLabel(context, _extractEditTypeToken(s)!)}',
        'edit' => context.l10n.diveLog_detail_profileRevision_kind_edit,
        'create' => context.l10n.diveLog_detail_profileRevision_kind_create,
        'computer_import' =>
          context.l10n.diveLog_detail_profileRevision_kind_computerImport,
        'legacy' => context.l10n.diveLog_detail_profileRevision_kind_legacy,
        _ => revisionKind,
      };

  String? _extractEditTypeToken(String revisionKind) {
    if (revisionKind.startsWith('Edit: ')) {
      return revisionKind.substring('Edit: '.length).trim();
    }
    if (revisionKind.startsWith('edit:')) {
      return revisionKind.substring('edit:'.length).trim();
    }
    return null;
  }

  String _revisionEditTypeLabel(BuildContext context, String editType) =>
      editType
          .split('+')
          .where((part) => part.trim().isNotEmpty)
          .map((part) => _singleRevisionEditTypeLabel(context, part.trim()))
          .join(', ');

  String _singleRevisionEditTypeLabel(
    BuildContext context,
    String editType,
  ) => switch (editType) {
    'profile_editor' =>
      context.l10n.diveLog_detail_profileRevision_editType_profileEditor,
    'data_quality_repair' =>
      context.l10n.diveLog_detail_profileRevision_editType_dataQualityRepair,
    'smooth_all' =>
      context.l10n.diveLog_detail_profileRevision_editType_smoothAll,
    'smooth_selection' =>
      context.l10n.diveLog_detail_profileRevision_editType_smoothSelection,
    'remove_all_outliers' =>
      context.l10n.diveLog_detail_profileRevision_editType_removeAllOutliers,
    'remove_selected_outliers' =>
      context
          .l10n
          .diveLog_detail_profileRevision_editType_removeSelectedOutliers,
    'shift_depth' =>
      context.l10n.diveLog_detail_profileRevision_editType_shiftDepth,
    'shift_time' =>
      context.l10n.diveLog_detail_profileRevision_editType_shiftTime,
    'delete_segment' =>
      context.l10n.diveLog_detail_profileRevision_editType_deleteSegment,
    'delete_segment_interpolated' =>
      context
          .l10n
          .diveLog_detail_profileRevision_editType_deleteSegmentInterpolated,
    'generate_from_waypoints' =>
      context
          .l10n
          .diveLog_detail_profileRevision_editType_generateFromWaypoints,
    'trim_end_zeros' =>
      context.l10n.diveLog_detail_profileRevision_editType_trimEndZeros,
    _ => editType,
  };

  String _formatRevisionCreatedAt(UnitFormatter units, int createdAtMs) {
    return units.formatDateTimeBullet(
      DateTime.fromMillisecondsSinceEpoch(createdAtMs),
    );
  }
}
