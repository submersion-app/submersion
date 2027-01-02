import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/diver_data_query.dart';
import 'package:submersion/features/data_quality/data/services/quality_repair_executor.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/domain/detectors/quality_detector_registry.dart';
import 'package:submersion/features/data_quality/domain/entities/diver_data_summary.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding_subjects.dart';
import 'package:submersion/features/data_quality/domain/repairs/quality_repair_action.dart';
import 'package:submersion/features/data_quality/data/services/profile_repair_service.dart';
import 'package:submersion/features/data_quality/domain/services/finding_ownership.dart';
import 'package:submersion/features/data_quality/presentation/pages/data_quality_inbox_actions.dart';
import 'package:submersion/features/data_quality/presentation/pages/import_notes_action.dart';
import 'package:submersion/features/data_quality/presentation/pages/profile_duplicates_action.dart';
import 'package:submersion/features/data_quality/presentation/pages/redundant_sources_action.dart';
import 'package:submersion/features/data_quality/presentation/providers/data_quality_providers.dart';
import 'package:submersion/features/data_quality/presentation/providers/quality_inbox_providers.dart';
import 'package:submersion/features/data_quality/presentation/widgets/delete_duplicate_dialog.dart';
import 'package:submersion/features/data_quality/presentation/widgets/dive_identity_label.dart';
import 'package:submersion/features/data_quality/presentation/widgets/quality_finding_card.dart';
import 'package:submersion/features/data_quality/presentation/widgets/quality_finding_message.dart';
import 'package:submersion/features/data_quality/presentation/widgets/quality_unit_formatters.dart';
import 'package:submersion/features/data_quality/presentation/widgets/set_primary_source_dialog.dart';
import 'package:submersion/features/data_quality/presentation/widgets/time_shift_sheet.dart';
import 'package:submersion/features/data_quality/presentation/widgets/use_as_bailout_flow.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/reassign_tank_picker.dart';
import 'package:submersion/features/dive_log/presentation/widgets/combine_dives_dialog.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/features/documents/presentation/providers/document_providers.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/fetch_conditions_flow.dart';

QualityUnitFormatters buildQualityUnitFormatters(WidgetRef ref) =>
    qualityUnitFormattersFor(ref.watch(unitFormatterProvider));

typedef _DiveGroup = ({String diveId, List<QualityFinding> findings});

List<_DiveGroup> _groupByDive(
  List<QualityFinding> findings, {
  required String Function(QualityFinding f) diveIdOf,
}) {
  // findings arrive ordered by updatedAt (not diveId), so a dive's findings
  // can be interleaved with others. Accumulate by diveId in a map (insertion
  // order = each dive's newest finding) so every dive gets exactly one header.
  final byDive = <String, List<QualityFinding>>{};
  for (final f in findings) {
    (byDive[diveIdOf(f)] ??= []).add(f);
  }
  return [
    for (final entry in byDive.entries)
      (diveId: entry.key, findings: entry.value),
  ];
}

class DataQualityInboxPage extends ConsumerStatefulWidget {
  const DataQualityInboxPage({super.key, this.filterDiveId});

  /// Comma-separated set of dive ids to scope the inbox to (deep link from
  /// dive detail with one id, or the import summary with the whole imported
  /// set). When null/empty, all findings are shown.
  final String? filterDiveId;

  @override
  ConsumerState<DataQualityInboxPage> createState() =>
      _DataQualityInboxPageState();
}

class _DataQualityInboxPageState extends ConsumerState<DataQualityInboxPage> {
  /// Material's own SnackBar default, restated because the framework keeps
  /// the constant private.
  static const Duration _defaultUndoWindow = Duration(seconds: 4);

  /// The window a repair that deletes a dive gets instead. Undo is the only
  /// way back from it, and a diver working through a batch of findings has
  /// dismissed the snackbar and moved on well before four seconds are up
  /// (#1729).
  static const Duration _destructiveUndoWindow = Duration(seconds: 10);

  ({int done, int total})? _scanProgress;
  bool _cancelRequested = false;

  /// The selected category chip. Page state rather than a provider: a dive
  /// pushed over the inbox keeps it, every new visit starts on All, and an
  /// inbox stacked on another (inbox, a dive, that dive's Data Quality link)
  /// keeps a selection of its own.
  QualityChip _chip = QualityChip.all;

  /// The source labels and tank refs last read, kept across a change of the
  /// findings' id set (see build). Read-through caches, not state: they only
  /// hold what the providers already delivered.
  Map<String, String> _lastSourceLabels = const {};
  Map<String, QualityTankRef> _lastTankRefs = const {};

  /// The dive identity lookup the last build had, for the bulk duplicate
  /// sheet the toolbar opens (issue #4393).
  DiveIdentityLabel? Function(String? diveId)? _identityOf;

  void _selectChip(QualityChip chip) => setState(() => _chip = chip);

  Future<void> _runFullScan() async {
    setState(() {
      _scanProgress = (done: 0, total: 0);
      _cancelRequested = false;
    });
    final service = ref.read(qualityScanServiceProvider);
    final store = ref.read(qualityScanStateStoreProvider);
    final findings = ref.read(qualityFindingsRepositoryProvider);
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final summary = await service.scanLibrary(
        onProgress: (done, total) {
          if (mounted) {
            setState(() => _scanProgress = (done: done, total: total));
          }
        },
        isCancelled: () => _cancelRequested,
      );
      // A partial scan is not a full one: recording it would clear the new
      // checks banner while the checks had not reached the whole library.
      if (summary.cancelled) return;
      await store.recordFullScan(DateTime.now(), qualityDetectorVersions());
      final open = await _openFindingsAfterScan(findings, summary);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            summary.detectorErrors > 0
                ? '${l10n.dataQuality_scan_done(open)} '
                      '${l10n.dataQuality_scan_errors(summary.detectorErrors)}'
                : l10n.dataQuality_scan_done(open),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _scanProgress = null);
    }
  }

  /// The open findings the scan leaves for the active diver: the same count
  /// as the Dives badge and the dashboard chip, so the three never disagree.
  /// The scan's own `findingsProduced` also counts dismissed findings it
  /// detected again, and a pair seen from both of its batches twice (issue
  /// #4209). A failed count, or a page closed during the scan, falls back to
  /// it rather than hiding the result.
  ///
  /// The diver is read here, after the scan, not before it: a future read
  /// up front would sit unlistened through a scan that can run for minutes,
  /// and an error in it would surface as uncaught.
  Future<int> _openFindingsAfterScan(
    QualityFindingsRepository findings,
    QualityScanSummary summary,
  ) async {
    if (!mounted) return summary.findingsProduced;
    try {
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      return await findings.watchOpenCount(diverId: diverId).first;
    } catch (_) {
      return summary.findingsProduced;
    }
  }

  /// [identityOf] names a dive the way the page's headers do; it comes from
  /// build, where the identity lookup is already watched, so a confirmation
  /// can name both dives of a pair without a second read.
  ///
  /// [sourceName] names the data source a source finding is about, as the
  /// card's "Recorded by" row does; null when it has no name.
  Future<void> _runAction(
    QualityFinding f,
    QualityRepairAction action, {
    required DiveIdentityLabel? Function(String? diveId) identityOf,
    String? sourceName,
  }) async {
    // An undone duplicate delete restores the dive's documents through the
    // mutations, which re-arm their expiry reminders too.
    final executor = QualityRepairExecutor(
      restoreDocuments: ref.read(documentMutationsProvider).restoreSnapshot,
    );
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);

    Future<void> withUndo(
      Future<RepairResult> Function() run, {
      Duration undoWindow = _defaultUndoWindow,
      String? Function()? note,
    }) async {
      try {
        final result = await run();
        final undo = result.undo;
        final extra = result.changed ? note?.call() : null;
        messenger.showSnackBar(
          SnackBar(
            duration: undoWindow,
            content: Text(
              result.changed
                  ? [l10n.dataQuality_repair_applied, ?extra].join(' ')
                  : l10n.dataQuality_repair_noChange,
            ),
            persist: false,
            action: undo == null
                ? null
                : SnackBarAction(
                    label: l10n.dataQuality_action_undo,
                    onPressed: () => unawaited(
                      runRepairUndo(undo, messenger: messenger, l10n: l10n),
                    ),
                  ),
          ),
        );
      } catch (e) {
        messenger.showSnackBar(
          SnackBar(content: Text('${l10n.dataQuality_repair_failed}: $e')),
        );
      }
    }

    switch (action) {
      case TimeShiftRepair(:final suggestedOffset, :final offerImportWide):
        final choice = await showTimeShiftSheet(
          context,
          suggestedOffset: suggestedOffset,
          widenLabel: offerImportWide
              ? l10n.dataQuality_repairLabel_shiftImport
              : null,
        );
        if (choice == null) return;
        // The widening lookup runs inside withUndo so a failed read is
        // reported like any failed repair: the card drops this Future, so
        // an escaped error would make the tap do nothing at all.
        final conditions = ref.read(bulkConditionsServiceProvider);
        await withUndo(() async {
          final diveIds = choice.widen
              ? await executor.divesInSameImport(f.diveId)
              : [f.diveId];
          final result = await executor.shiftTimes(
            diveIds: diveIds,
            offset: choice.offset,
            findingId: f.id,
          );
          final undoShift = result.undo;
          if (undoShift == null || choice.offset == Duration.zero || !mounted) {
            return result;
          }
          // Asked before the message with Undo shows, which a dialog over it
          // would outlast. Undo puts the old weather back with the old times,
          // as does reverting the shift from the change log (issue #6272).
          final undoWeather = await offerWeatherForNewTimes(
            context: context,
            service: conditions,
            diveIds: diveIds.toSet(),
            operationId: result.operationId,
          );
          if (undoWeather == null) return result;
          return RepairResult.applied(() async {
            await undoShift();
            await undoWeather();
          });
        });
      case SourceClockShiftRepair(:final sourceId, :final suggestedOffset):
        // Read the source as it is now: the finding's computerId is as of
        // its last scan, and only a source naming a registered computer
        // says which other dives share its clock. A failed read is reported
        // like any failed repair rather than dropped with this Future.
        final bool offerComputerWide;
        try {
          offerComputerWide = await executor.sourceNamesComputer(sourceId);
        } catch (e) {
          messenger.showSnackBar(
            SnackBar(content: Text('${l10n.dataQuality_repair_failed}: $e')),
          );
          return;
        }
        if (!mounted) return;
        final choice = await showTimeShiftSheet(
          context,
          suggestedOffset: suggestedOffset,
          widenLabel: offerComputerWide
              ? l10n.dataQuality_repairLabel_fixSourceClockAll
              : null,
          subject: sourceName == null
              ? null
              : l10n.dataQuality_dive_recordedBy(sourceName),
        );
        if (choice == null) return;
        await withUndo(
          () async => executor.shiftSourceTimes(
            sourceIds: choice.widen
                ? await executor.sourcesWithSameClockOffset(
                    sourceId: sourceId,
                    offset: choice.offset,
                  )
                : [sourceId],
            offset: choice.offset,
            findingId: f.id,
          ),
        );
      case SourceProfileShiftRepair(
        :final diveId,
        :final sourceId,
        :final seconds,
      ):
        // One tap with Undo: the shift is the one the profiles agree on,
        // and nothing but that source's own rows moves (#4296).
        await withUndo(
          () => executor.shiftSourceProfile(
            diveId: diveId,
            sourceId: sourceId,
            seconds: seconds,
            findingId: f.id,
          ),
        );
      case ConsolidateDuplicateRepair(:final diveIds)
          when f.params['profileMatch'] == true:
        // The clocks cannot place this pair, so it takes the same overview
        // and merge as many of them do (issue #6392).
        await runMergeProfileDuplicates(
          context,
          ref,
          shown: [f],
          identityOf: (id) => _identityOf?.call(id),
          formatDepth: buildQualityUnitFormatters(ref).depth,
          mergeByHand: () => showCombineDivesDialog(
            context: context,
            diveIds: diveIds,
            consolidateOnly: true,
          ),
        );
      case ConsolidateDuplicateRepair(:final diveIds):
        // The dialog owns the survivor choice, and runDiveConsolidation
        // queues the rescan once apply has resolved. Queueing one here on
        // return would scan the pre-merge rows: the dialog pops before the
        // merge completes.
        await showCombineDivesDialog(
          context: context,
          diveIds: diveIds,
          consolidateOnly: true,
        );
      case DeleteDuplicateRepair(:final keepDiveId, :final deleteDiveId):
        // Destructive, so it names both dives, says what the copy it deletes
        // carries, and waits for an explicit yes before the executor writes
        // anything. The counts are read here rather than in build: one dive,
        // once, on the tap that could lose it.
        //
        // A failed read aborts, reported like any failed repair. Opening the
        // dialog without the line instead would look exactly like "this copy
        // holds nothing", and the card drops this Future, so an uncaught
        // error would make the tap do nothing at all.
        final DiverDataSummary? carries;
        try {
          carries = await DiverDataQuery().forDive(deleteDiveId);
        } catch (e) {
          messenger.showSnackBar(
            SnackBar(content: Text('${l10n.dataQuality_repair_failed}: $e')),
          );
          return;
        }
        if (!mounted) return;
        final confirmed = await showDeleteDuplicateDialog(
          context,
          keep: identityOf(keepDiveId),
          delete: identityOf(deleteDiveId),
          carries: carries,
        );
        if (confirmed != true) return;
        await withUndo(
          () => executor.deleteDuplicate(
            keepDiveId: keepDiveId,
            deleteDiveId: deleteDiveId,
            findingId: f.id,
          ),
          undoWindow: _destructiveUndoWindow,
        );
      case CombineSplitRepair(:final diveIds):
        await showCombineDivesDialog(context: context, diveIds: diveIds);
        scheduleQualityScan(diveIds);
      case SetPrimarySourceRepair(:final diveId, :final sourceId):
        final effect = setPrimarySourceEffect(
          l10n,
          f,
          buildQualityUnitFormatters(ref),
        );
        if (!await confirmSetPrimarySource(
          context,
          source: sourceName,
          effect: effect,
        )) {
          return;
        }
        if (!mounted) return;
        final conditions = ref.read(bulkConditionsServiceProvider);
        await withUndo(() async {
          final before = await readWeatherTimes(conditions, {diveId});
          final result = await executor.setPrimarySource(
            diveId: diveId,
            sourceId: sourceId,
            findingId: f.id,
          );
          // The dive takes the time of its new primary source. Asked before
          // the message shows, as after a time shift (issue #6272).
          if (mounted) {
            await offerWeatherForMovedDives(
              context: context,
              service: conditions,
              before: before,
            );
          }
          return result;
        });
      case SplitSourceRepair(:final diveId, :final sourceId):
        // Split does not return a RepairResult, so withUndo cannot wrap it.
        // It still has to report a failure: it refuses a source that no
        // longer belongs to the dive, and a dive whose stored series this
        // build cannot decode. Left unwrapped, the tap did nothing visible
        // and the finding stayed open forever.
        try {
          final newId = await ref
              .read(diveSplitServiceProvider)
              .split(diveId: diveId, sourceId: sourceId);
          scheduleQualityScan([diveId, newId]);
          scheduleSensorSummaryRefresh([diveId, newId], force: true);
          scheduleDerivedMetricsRefresh([diveId, newId], force: true);
        } catch (e) {
          messenger.showSnackBar(
            SnackBar(content: Text(l10n.diveLog_sources_splitFailed)),
          );
        }
      case RemoveDuplicateCylinderRepair():
        await runRemoveDuplicate(context, ref, finding: f);
      case RemoveSourceRepair(:final diveId, :final sourceId):
        await runRemoveSource(
          context,
          ref,
          finding: f,
          diveId: diveId,
          sourceId: sourceId,
          sourceName: sourceName,
        );
      case DespikeRepair(:final diveId):
        await withUndo(
          () => executor.applyProfileRepair(
            diveId: diveId,
            findingId: f.id,
            compute: ProfileRepairService.despike,
          ),
        );
      case SmoothRatesRepair(:final diveId):
        await withUndo(
          () => executor.applyProfileRepair(
            diveId: diveId,
            findingId: f.id,
            compute: ProfileRepairService.smoothImpossibleRates,
          ),
        );
      case ClampNegativeDepthsRepair(:final diveId):
        await withUndo(
          () => executor.applyProfileRepair(
            diveId: diveId,
            findingId: f.id,
            compute: ProfileRepairService.clampNegativeDepths,
          ),
        );
      case FillGapsRepair(:final diveId):
        await withUndo(
          () => executor.applyProfileRepair(
            diveId: diveId,
            findingId: f.id,
            compute: ProfileRepairService.fillGaps,
          ),
        );
      case SmoothTemperatureRepair(:final diveId):
        await withUndo(
          () => executor.applyProfileRepair(
            diveId: diveId,
            findingId: f.id,
            compute: ProfileRepairService.smoothTemperature,
          ),
        );
      case ConvertTemperatureRepair(:final diveId, :final kelvinScale):
        await withUndo(
          () => executor.applyProfileRepair(
            diveId: diveId,
            findingId: f.id,
            compute: (points) => ProfileRepairService.convertTemperature(
              points,
              kelvinScale: kelvinScale,
            ),
          ),
        );
      case ConvertWaterTempRepair(:final diveId, :final kelvinScale):
        await withUndo(
          () => executor.convertWaterTemp(
            diveId: diveId,
            kelvinScale: kelvinScale,
            findingId: f.id,
          ),
        );
      case RecomputeMetricsRepair(:final diveId):
        await withUndo(
          () => executor.recomputeMetrics(diveId: diveId, findingId: f.id),
        );
      case RescaleGasMixRepair(:final diveId, :final tankId, :final mix):
        await withUndo(
          () => executor.rescaleGasMix(
            diveId: diveId,
            tankId: tankId,
            mix: mix,
            findingId: f.id,
          ),
        );
      case RemoveStarterCylinderRepair(:final diveId, :final tankId):
        await withUndo(
          () => executor.removeStarterCylinder(
            diveId: diveId,
            tankId: tankId,
            findingId: f.id,
          ),
        );
      case SwapTankRecordPressuresRepair(
        :final diveId,
        :final tankId,
        :final startBar,
        :final endBar,
      ):
        await withUndo(
          () => executor.swapTankRecordPressures(
            diveId: diveId,
            tankId: tankId,
            newStartBar: startBar,
            newEndBar: endBar,
            findingId: f.id,
          ),
        );
      case SetTankRecordFromSeriesRepair(
        :final diveId,
        :final tankId,
        :final seriesBar,
        :final endpoint,
      ):
        await withUndo(
          () => executor.setTankRecordEndpoint(
            diveId: diveId,
            tankId: tankId,
            endpoint: endpoint,
            bar: seriesBar,
            findingId: f.id,
          ),
        );
      case RemoveGearFromDiveRepair(
        :final diveId,
        :final otherDiveId,
        :final equipmentIds,
      ):
        await withUndo(
          () => executor.removeGearFromDive(
            diveId: diveId,
            otherDiveId: otherDiveId,
            equipmentIds: equipmentIds,
            findingId: f.id,
          ),
        );
      case SwapPressureSeriesRepair(
        :final diveId,
        :final tankIdA,
        :final tankIdB,
      ):
        await withUndo(
          () => executor.swapPressureSeries(
            diveId: diveId,
            tankIdA: tankIdA,
            tankIdB: tankIdB,
            findingId: f.id,
          ),
        );
      case UncrossPressureSeriesRepair(
        :final diveId,
        :final tankIdA,
        :final tankIdB,
      ):
        await withUndo(
          () => executor.uncrossPressureSeries(
            diveId: diveId,
            tankIdA: tankIdA,
            tankIdB: tankIdB,
            findingId: f.id,
          ),
        );
      case RemoveCopiedPressureSeriesRepair(
        :final diveId,
        :final tankId,
        :final copyOfTankId,
      ):
        await withUndo(
          () => executor.removeCopiedPressureSeries(
            diveId: diveId,
            tankId: tankId,
            copyOfTankId: copyOfTankId,
            findingId: f.id,
          ),
        );
      case ReassignPressureSeriesRepair(:final diveId, :final fromTankId):
        final toTankId = await showReassignTankPicker(
          context,
          ref,
          diveId: diveId,
          excludeTankId: fromTankId,
        );
        if (toTankId == null) return;
        await withUndo(
          () => executor.reassignPressureSeries(
            diveId: diveId,
            fromTankId: fromTankId,
            toTankId: toTankId,
            findingId: f.id,
          ),
        );
      case AddGasSwitchesRepair(:final diveId, :final switches):
        await withUndo(
          () => executor.addGasSwitches(
            diveId: diveId,
            switches: switches,
            findingId: f.id,
          ),
        );
      case CompareSourcesRepair(:final diveId):
        if (context.mounted) context.push('/dives/$diveId');
      case UseAsBailoutRepair():
        await runUseAsBailoutRepair(
          context,
          finding: f,
          action: action,
          executor: executor,
          withUndo: withUndo,
        );
      case SetUpTransmitterRepair(:final serial):
        // The same route the cylinders card's Assign chip opens: it finds or
        // registers the transmitter's item, else starts one (issue #3676).
        if (context.mounted) {
          context.push(
            Uri(
              path: '/transmitters/new',
              queryParameters: {'serial': serial, 'dive': f.diveId},
            ).toString(),
          );
        }
      case CorrectTericSerialsRepair():
        await runCorrectTericSerials(context, ref);
      case GoToDiveRepair(:final diveId):
        if (context.mounted) context.push('/dives/$diveId');
    }
  }

  /// The dives the page is scoped to, or null for the whole library.
  Set<String>? get _filterIds =>
      (widget.filterDiveId == null || widget.filterDiveId!.isEmpty)
      ? null
      : widget.filterDiveId!.split(',').toSet();

  /// What the page can show: open findings within the dive filter (scoped),
  /// and of those the ones the selected chip shows (open).
  ({List<QualityFinding> scoped, List<QualityFinding> open}) _visible(
    List<QualityFinding> all,
  ) {
    // `filterDiveId` is a comma-separated set of dive ids (a single id
    // from dive-detail, the whole imported set from the import summary),
    // so the review deep-link never hides other flagged dives in scope.
    final filterIds = _filterIds;
    // Everything this page could ever show: open, and within the dive
    // filter. The chip is applied separately below, deliberately -- it
    // changes as the diver taps, while the dive filter is fixed for the
    // life of the page.
    final scoped = [
      for (final f in all)
        if (f.status == QualityStatus.open &&
            (filterIds == null ||
                filterIds.contains(f.diveId) ||
                filterIds.contains(f.relatedDiveId)))
          f,
    ];
    final open = [
      for (final f in scoped)
        if (categoriesFor(_chip).contains(f.category)) f,
    ];
    return (scoped: scoped, open: open);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final findingsAsync = ref.watch(qualityFindingsStreamProvider);
    final store = ref.watch(qualityScanStateStoreProvider);
    final formatters = buildQualityUnitFormatters(ref);
    final allFindings = findingsAsync.value;
    // Once per build: the toolbar and the list read the same split.
    final visible = allFindings == null ? null : _visible(allFindings);
    final shown = visible?.open ?? const <QualityFinding>[];
    final needlessNotes =
        ref.watch(needlessImportNotesProvider(widget.filterDiveId)).value ??
        const <String>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.dataQuality_inbox_title),
        actions: [
          if (_chip == QualityChip.tanks)
            ?bulkRemoveDuplicatesButton(
              context,
              ref,
              shown: shown,
              identityOf: (id) => _identityOf?.call(id),
            ),
          if (_chip == QualityChip.duplicates)
            ?mergeProfileDuplicatesButton(
              context,
              ref,
              shown: shown,
              identityOf: (id) => _identityOf?.call(id),
              formatDepth: formatters.depth,
            ),
          if (_chip == QualityChip.sources)
            removeRedundantSourcesButton(
              context,
              ref,
              shown: shown,
              scopeDiveIds: _filterIds,
            ),
          if (_scanProgress == null)
            IconButton(
              icon: const Icon(Icons.radar),
              tooltip: l10n.dataQuality_scan_start,
              onPressed: _runFullScan,
            ),
          ?inboxOverflowMenu(
            context,
            ref,
            shown: shown,
            extra: [
              if (needlessNotes.isNotEmpty)
                PopupMenuItem<void>(
                  key: cleanImportNotesKey,
                  onTap: () =>
                      runCleanImportNotes(context, diveIds: needlessNotes),
                  child: Text(
                    l10n.dataQuality_importNotes_menu(needlessNotes.length),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: findingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (all) {
          final (:scoped, :open) = visible ?? _visible(all);
          // Keyed off the scoped set, not the visible one: narrowing by the
          // fixed dive filter keeps a deep link (from the import summary, say)
          // from loading identities for the whole library, while keeping the
          // chip out of the key so switching chips reuses one cached lookup.
          final divesAsync = ref.watch(
            qualityFindingDivesProvider(qualityFindingDivesKey(scoped)),
          );
          // `.value` rather than the `valueOrNull` extension: both keep the
          // previous map across a self-invalidate (a refresh skips the loading
          // branch), but only `.value` keeps it across a genuine reload or a
          // failed read. The names map has a dependency that really does
          // change -- switching the active diver reloads the saved-computer
          // list -- and blinking the identities out is worse than showing the
          // last good ones for a frame.
          final dives = divesAsync.value;
          // A shared gear pair can name another profile's dive. It is filed
          // under the active diver's own dive, and that other dive is never
          // a header to open (issue #3049).
          final activeDiverId = ref
              .watch(validatedCurrentDiverIdProvider)
              .value;
          String? foreignOf(QualityFinding f) =>
              foreignDiveIdOf(f, activeDiverId);
          // Reading the names costs a diver lookup plus a computers-table
          // read, so only pay it when some finding actually names a computer.
          final computerNames = scoped.any((f) => f.computerId != null)
              ? ref.watch(qualityComputerNamesProvider).value ?? const {}
              : const <String, String>{};
          // Which source or tank a finding is about (issue #4209). Each lookup
          // runs only when a finding in scope names one, and only the context
          // rows and button labels wait on it.
          //
          // A changed id set (a rescan adds or retires a finding) is a new
          // family key that starts out loading, so the labels last read stay
          // up meanwhile instead of blanking every card for a frame.
          final sourceKey = qualitySourceIdsKey(scoped);
          if (sourceKey.isNotEmpty) {
            final read = ref.watch(qualitySourceLabelsProvider(sourceKey));
            if (read.value case final labels?) _lastSourceLabels = labels;
          }
          final tankKey = qualityTankIdsKey(scoped);
          if (tankKey.isNotEmpty) {
            final read = ref.watch(qualityTankRefsProvider(tankKey));
            if (read.value case final tanks?) _lastTankRefs = tanks;
          }
          final subjects = QualityFindingSubjects(
            sourceLabels: _lastSourceLabels,
            tanks: _lastTankRefs,
          );
          // A source finding names its source as the source reads now: the
          // finding's computerId is as of its last scan, and the repair acts
          // on the source, whichever computer it belongs to today. Other
          // findings keep the saved computer's name, as before.
          String? recordedBy(QualityFinding f) =>
              subjects.sourceLabelOf(f) ?? computerNames[f.computerId];
          // Only the identity lines wait on that lookup; the findings
          // themselves render immediately from the stream that already
          // resolved.
          DiveIdentityLabel? identity(String? diveId) =>
              (dives == null || diveId == null)
              ? null
              : buildDiveIdentityLabel(
                  summary: dives[diveId],
                  l10n: l10n,
                  formatters: formatters,
                );
          _identityOf = identity;
          return Column(
            children: [
              if (_scanProgress != null)
                _ScanProgressBar(
                  progress: _scanProgress!,
                  onCancel: () => setState(() => _cancelRequested = true),
                ),
              if (_scanProgress == null && store.hasNewDetectorVersions)
                MaterialBanner(
                  content: Text(l10n.dataQuality_banner_newChecks),
                  actions: [
                    TextButton(
                      onPressed: _runFullScan,
                      child: Text(l10n.dataQuality_banner_rescan),
                    ),
                  ],
                ),
              // Counted off the same scoped set the cards come from, so a
              // chip's number matches what tapping it shows.
              _ChipRow(chip: _chip, findings: scoped, onSelected: _selectChip),
              Expanded(
                // Nothing in scope reads "All clear"; findings hidden only by
                // the chip must not, or the page claims a clean logbook while
                // the other chips still count open findings.
                child: scoped.isEmpty
                    ? _EmptyState(
                        lastScanAt: store.lastFullScanAt,
                        onScan: _runFullScan,
                      )
                    : open.isEmpty
                    ? _ChipEmptyState(
                        onShowAll: () => _selectChip(QualityChip.all),
                      )
                    : ListView(
                        children: [
                          for (final group in _groupByDive(
                            open,
                            diveIdOf: (f) => diveSidesOf(f, foreignOf(f)).own,
                          )) ...[
                            _DiveGroupHeader(
                              label: identity(group.diveId),
                              loading: divesAsync.isLoading,
                              onTap: () =>
                                  context.push('/dives/${group.diveId}'),
                            ),
                            for (final f in group.findings)
                              QualityFindingCard(
                                finding: f,
                                formatters: formatters,
                                relatedDive: identity(
                                  diveSidesOf(f, foreignOf(f)).paired,
                                ),
                                foreignDiveId: foreignOf(f),
                                computerName: recordedBy(f),
                                tanks: subjects.tanksOf(f),
                                tankRefs: subjects.tanks,
                                onRepair: (a) => _runAction(
                                  f,
                                  a,
                                  identityOf: identity,
                                  sourceName: recordedBy(f),
                                ),
                                onDismiss: () => ref
                                    .read(qualityFindingsRepositoryProvider)
                                    .setStatus(f.id, QualityStatus.dismissed),
                                onGoToDive: (id) => context.push('/dives/$id'),
                              ),
                          ],
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ScanProgressBar extends StatelessWidget {
  const _ScanProgressBar({required this.progress, required this.onCancel});
  final ({int done, int total}) progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.dataQuality_scan_progress(progress.done, progress.total),
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: progress.total == 0
                      ? null
                      : progress.done / progress.total,
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onCancel,
            child: Text(l10n.dataQuality_scan_cancel),
          ),
        ],
      ),
    );
  }
}

class _ChipRow extends StatelessWidget {
  const _ChipRow({
    required this.chip,
    required this.findings,
    required this.onSelected,
  });
  final QualityChip chip;
  final ValueChanged<QualityChip> onSelected;

  /// The findings the page can show: already open and already narrowed to
  /// the dive filter, so each count only has to split them by category.
  final List<QualityFinding> findings;

  int _count(QualityChip c) {
    final categories = categoriesFor(c);
    return findings.where((f) => categories.contains(f.category)).length;
  }

  String _label(BuildContext context, QualityChip c) {
    final l10n = context.l10n;
    return switch (c) {
      QualityChip.all => l10n.dataQuality_chip_all,
      QualityChip.time => l10n.dataQuality_chip_time,
      QualityChip.profile => l10n.dataQuality_chip_profile,
      QualityChip.gas => l10n.dataQuality_chip_gas,
      QualityChip.tanks => l10n.dataQuality_chip_tanks,
      QualityChip.duplicates => l10n.dataQuality_chip_duplicates,
      QualityChip.sources => l10n.dataQuality_chip_sources,
    };
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          for (final c in QualityChip.values)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                label: Text(
                  c == QualityChip.all
                      ? _label(context, c)
                      : '${_label(context, c)} (${_count(c)})',
                ),
                selected: chip == c,
                onSelected: (_) => onSelected(c),
                visualDensity: VisualDensity.compact,
              ),
            ),
        ],
      ),
    );
  }
}

/// Shown when the selected chip hides every open finding in scope while other
/// chips still have some.
class _ChipEmptyState extends StatelessWidget {
  const _ChipEmptyState({required this.onShowAll});
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.filter_list_off,
            size: 48,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            l10n.dataQuality_empty_chipFiltered,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: onShowAll,
            child: Text(l10n.dataQuality_empty_showAll),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends ConsumerWidget {
  const _EmptyState({required this.lastScanAt, required this.onScan});
  final DateTime? lastScanAt;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.verified_outlined,
            size: 80,
            color: scheme.primary.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.dataQuality_empty_title,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              l10n.dataQuality_empty_subtitle,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            lastScanAt == null
                ? l10n.dataQuality_neverScanned
                : l10n.dataQuality_lastScan(
                    ref
                        .watch(unitFormatterProvider)
                        .formatDateTime(lastScanAt, l10n: l10n),
                  ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: onScan,
            icon: const Icon(Icons.radar),
            label: Text(l10n.dataQuality_scan_start),
          ),
        ],
      ),
    );
  }
}

/// Names the dive a group of findings belongs to.
///
/// Reads as a dive the diver can recognize (number, site, when, how deep and
/// how long) rather than as the dive's uuid, which is what it showed before:
/// the old fallback chain ended at the raw id, and a downloaded dive with no
/// custom name and no assigned site reached that end every time.
class _DiveGroupHeader extends StatelessWidget {
  const _DiveGroupHeader({
    required this.label,
    required this.loading,
    required this.onTap,
  });

  /// Null while the identities are still being read. Rendering the "dive is
  /// gone" copy in that gap would accuse the log of losing a dive that is
  /// merely a frame away.
  final DiveIdentityLabel? label;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final stats = label?.stats;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label?.headline ??
                  (loading
                      ? context.l10n.common_label_loading
                      // Not loading and still no identity means the lookup
                      // itself failed. Say we cannot name the dive rather
                      // than leaving a blank line above its findings.
                      : context.l10n.dataQuality_dive_unknown),
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.primary,
              ),
            ),
            if (stats != null)
              Text(
                stats,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
