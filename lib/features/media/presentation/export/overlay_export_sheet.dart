import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/overlay_export/layer_availability.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/presentation/export/overlay_export_flow.dart';
import 'package:submersion/features/media/presentation/export/overlay_export_prepare.dart';
import 'package:submersion/features/media/presentation/export/overlay_export_preview.dart';
import 'package:submersion/features/media/presentation/export/overlay_sources.dart';
import 'package:submersion/features/media/presentation/export/overlay_timeline_builder.dart';
import 'package:submersion/features/media/presentation/helpers/share_preparation.dart';
import 'package:submersion/features/media/presentation/providers/overlay_export_choices_provider.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Reads what an item can draw; with [withFace] false it leaves out the
/// face's resolver, which starts the dive's full analysis.
typedef OverlaySourcesProbe =
    Future<OverlaySources> Function(
      WidgetRef ref,
      MediaItem item,
      AppLocalizations l10n, {
      bool withFace,
    });

final _log = LoggerService.forClass(OverlayExportSheet);

/// Opens the Export with overlays sheet for [items] (issue #5143): a bottom
/// sheet on a phone, a dialog from the desktop breakpoint. Save and Share
/// close it and export from [context], which outlives the sheet.
///
/// Completes with whether a copy reached its destination: false when the
/// diver closes the sheet without exporting.
Future<bool> showOverlayExportSheet(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items, {
  Rect? anchor,
}) async {
  Future<bool>? export;
  Widget sheet(BuildContext sheetContext) => OverlayExportSheet(
    items: items,
    onExport: (choices, destination) {
      Navigator.of(sheetContext).pop();
      return export = exportWithOverlays(
        context,
        ref,
        items,
        choices,
        destination,
        anchor: anchor,
      );
    },
  );
  await _open(context, sheet);
  return await (export ?? Future.value(false));
}

Future<void> _open(BuildContext context, Widget Function(BuildContext) sheet) {
  if (MediaQuery.sizeOf(context).width >= ResponsiveBreakpoints.desktop) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _dialogWidth),
          child: sheet(dialogContext),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: sheet,
  );
}

/// The dialog's width on a desktop: room for a landscape preview and the
/// layer switches beside nothing else.
const double _dialogWidth = 560;

/// The Export with overlays sheet's content (issue #5143): a preview with
/// the layers drawn as the export draws them, the layer switches (off, with
/// the reason, where no selected item has the layer; diver names off until
/// turned on, issue #5887), the overlay size, a
/// video's resolution, and Save and Share.
class OverlayExportSheet extends ConsumerStatefulWidget {
  const OverlayExportSheet({
    super.key,
    required this.items,
    required this.onExport,
    this.readSources,
  });

  final List<MediaItem> items;

  /// Runs the export with the choices, to its destination.
  final Future<bool> Function(
    OverlayExportChoices choices,
    OverlayExportDestination destination,
  )
  onExport;

  /// For tests; the app reads providers.
  final OverlaySourcesProbe? readSources;

  /// The preview's dive computer face, for tests.
  static const faceKey = Key('overlay-export-face');
  static const profileKey = Key('overlay-export-profile');

  @override
  ConsumerState<OverlayExportSheet> createState() => _OverlayExportSheetState();
}

class _OverlayExportSheetState extends ConsumerState<OverlayExportSheet> {
  /// Each item's sources, by id, as they load.
  final _sources = <String, OverlaySources>{};

  /// Where the preview is drawn: set when the scrubber is let go, so a
  /// drag decodes one frame, not every position on the way.
  var _positionMs = 0;

  /// Where the scrubber's thumb is.
  var _scrubMs = 0;
  var _exporting = false;

  @override
  void initState() {
    super.initState();
    // After the first frame: reading needs the localizations.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(OverlayExportSheet old) {
    super.didUpdateWidget(old);
    final before = [for (final i in old.items) i.id];
    final now = [for (final i in widget.items) i.id];
    if (before.join('|') != now.join('|')) {
      _sources.clear();
      _positionMs = 0;
      _scrubMs = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  /// Which load is current: a new selection starts another, and the one
  /// before stops at its next batch.
  var _generation = 0;

  /// How many items are read at once.
  static const _batch = 4;

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_generation;
    final l10n = context.l10n;
    final enrichedDives = <String>{};
    final read =
        widget.readSources ??
        (ref, item, l10n, {bool withFace = true}) => readOverlaySources(
          ref,
          item,
          l10n,
          withFace: withFace,
          enrichedDives: enrichedDives,
        );
    final preview = _previewItem;
    // Only what can be exported: the rest is skipped and counted anyway.
    final items = _exportable;
    for (var i = 0; i < items.length; i += _batch) {
      if (!mounted || generation != _generation) return;
      final batch = items.sublist(i, math.min(i + _batch, items.length));
      final batchSources = await Future.wait([
        for (final item in batch)
          _readOne(
            read,
            item,
            l10n,
            // Only the previewed item draws its readout here.
            withFace: item.id == preview?.id,
          ),
      ]);
      if (!mounted || generation != _generation) return;
      setState(() {
        for (var k = 0; k < batch.length; k++) {
          _sources[batch[k].id] = batchSources[k];
        }
      });
    }
  }

  /// [item]'s sources; a read that fails (the sheet closed under it, a
  /// provider error) leaves the item without layers rather than raising.
  Future<OverlaySources> _readOne(
    OverlaySourcesProbe read,
    MediaItem item,
    AppLocalizations l10n, {
    required bool withFace,
  }) async {
    try {
      final sources = await read(ref, item, l10n, withFace: withFace);
      // Only the previewed item draws its divers here; the rest need only
      // their count, not every sample of every named track.
      return withFace ? sources : sources.withoutDiverPaths();
    } on Object catch (e, stackTrace) {
      if (mounted) {
        _log.warning(
          'Reading an item for the export sheet failed',
          error: e,
          stackTrace: stackTrace,
        );
      }
      return const OverlaySources(
        units: AppSettings(),
        diveReason: LayerUnavailable.noDive,
        speciesReason: LayerUnavailable.notAnalysed,
        diverReason: LayerUnavailable.noNamedDivers,
      );
    }
  }

  bool get _hasEncoder => ref.read(colorEncoderProvider) != null;

  List<MediaItem> get _exportable => [
    for (final item in widget.items)
      if (canExportWithOverlays(item, hasEncoder: _hasEncoder)) item,
  ];

  MediaItem? get _previewItem {
    final exportable = _exportable;
    return exportable.isEmpty ? null : exportable.first;
  }

  bool get _loaded => _exportable.every((i) => _sources.containsKey(i.id));

  LayerUnavailable? _reason(LayerUnavailable? Function(OverlaySources) of) =>
      _loaded
      ? combinedReason([for (final item in _exportable) of(_sources[item.id]!)])
      : null;

  void _set(OverlayExportChoices choices, {bool persist = true}) => ref
      .read(overlayExportChoicesProvider.notifier)
      .set(choices, persist: persist);

  Future<void> _export(
    OverlayExportChoices choices,
    OverlayExportDestination destination,
  ) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await widget.onExport(choices, destination);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // On Linux an encoder can come (or go) while this is open: the diver
    // installs ffmpeg and returns. What can be exported is then read anew.
    ref.listen(colorEncoderProvider.select((e) => e != null), (_, _) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    });
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final choices = ref.watch(overlayExportChoicesProvider);
    final preview = _previewItem;
    final exportable = _exportable;
    final anyVideo = exportable.any((i) => i.isVideo);
    final diveReason = _reason((s) => s.diveReason);
    final speciesReason = _reason((s) => s.speciesReason);
    final diverReason = _reason((s) => s.diverReason);
    final namedDivers = _loaded
        ? exportable.fold(0, (n, i) => n + _sources[i.id]!.namedDiverCount)
        : 0;
    // A remembered opt-in to diver names applies to an export, but its
    // switch cannot be turned off until every item is read: Save and Share
    // wait for it, so no name is burned in before the diver can say no.
    final holdForDivers =
        !_loaded &&
        choices.divers &&
        marineLifeLabelsShown &&
        diverDetectionEnabled;
    final canExport = !_exporting && !holdForDivers;
    final previewSources = preview == null ? null : _sources[preview.id];
    final scannedMs = previewSources?.scannedMs;
    final videoMs = previewSources?.videoMs;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.media_overlayExport_action,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: Spacing.s12),
            if (preview == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Spacing.s16),
                child: Text(
                  // ffmpeg is named only where the missing encoder is why.
                  !_hasEncoder &&
                          widget.items.any(
                            (i) => canExportWithOverlays(i, hasEncoder: true),
                          )
                      ? l10n.media_overlayExport_noVideoHere
                      : l10n.media_overlayExport_nothing,
                  style: theme.textTheme.bodyMedium,
                ),
              )
            else ...[
              OverlayExportPreview(
                item: preview,
                sources: previewSources,
                choices: choices,
                positionMs: _positionMs,
                faceKey: OverlayExportSheet.faceKey,
                profileKey: OverlayExportSheet.profileKey,
                // Shown while dragging, stored once the drag ends.
                onFaceMoved: (f) =>
                    _set(choices.copyWith(faceFraction: f), persist: false),
                onProfileMoved: (f) =>
                    _set(choices.copyWith(profileFraction: f), persist: false),
                onMoveEnded: () => _set(ref.read(overlayExportChoicesProvider)),
              ),
              if (preview.isVideo && (preview.durationSeconds ?? 0) > 0)
                Semantics(
                  label: l10n.media_overlayExport_previewPosition,
                  child: Slider(
                    value: _scrubMs.toDouble(),
                    max: preview.durationSeconds! * 1000.0,
                    label: _clock(_scrubMs),
                    semanticFormatterCallback: (v) => _clock(v.round()),
                    onChanged: AppHaptics.of(context).slider(
                      (v) => setState(() => _scrubMs = v.round()),
                      max: preview.durationSeconds! * 1000.0,
                    ),
                    onChangeEnd: (v) => setState(() => _positionMs = v.round()),
                  ),
                ),
              Text(
                l10n.media_overlayExport_dragHint,
                style: theme.textTheme.bodySmall,
              ),
              if (!_loaded)
                const Padding(
                  padding: EdgeInsets.only(top: Spacing.s8),
                  child: LinearProgressIndicator(),
                ),
              const SizedBox(height: Spacing.s12),
              Text(
                l10n.media_overlayExport_layers,
                style: theme.textTheme.titleSmall,
              ),
              _LayerSwitch(
                title: l10n.media_overlayExport_layerFace,
                value: choices.face,
                reason: diveReason,
                enabled: _loaded,
                onChanged: (v) => _set(choices.copyWith(face: v)),
              ),
              _LayerSwitch(
                title: l10n.media_overlayExport_layerProfile,
                value: choices.profile,
                reason: diveReason,
                enabled: _loaded,
                onChanged: (v) => _set(choices.copyWith(profile: v)),
              ),
              if (marineLifeLabelsShown)
                _LayerSwitch(
                  title: l10n.media_overlayExport_layerSpecies,
                  value: choices.species,
                  reason: speciesReason,
                  enabled: _loaded,
                  note: scannedMs != null && videoMs != null
                      ? l10n.media_overlayExport_scanned(
                          _clock(scannedMs),
                          _clock(videoMs),
                        )
                      : null,
                  onChanged: (v) => _set(choices.copyWith(species: v)),
                ),
              if (marineLifeLabelsShown && diverDetectionEnabled)
                _LayerSwitch(
                  title: l10n.media_overlayExport_layerDivers,
                  value: choices.divers,
                  reason: diverReason,
                  enabled: _loaded,
                  note: namedDivers > 0
                      ? l10n.media_overlayExport_namedDivers(namedDivers)
                      : null,
                  onChanged: (v) => _set(choices.copyWith(divers: v)),
                ),
              const SizedBox(height: Spacing.s12),
              Text(
                l10n.media_overlayExport_size,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: Spacing.s8),
              SegmentedButton<OverlaySize>(
                segments: [
                  ButtonSegment(
                    value: OverlaySize.small,
                    label: Text(l10n.media_overlayExport_sizeSmall),
                  ),
                  ButtonSegment(
                    value: OverlaySize.medium,
                    label: Text(l10n.media_overlayExport_sizeMedium),
                  ),
                  ButtonSegment(
                    value: OverlaySize.large,
                    label: Text(l10n.media_overlayExport_sizeLarge),
                  ),
                ],
                selected: {choices.size},
                onSelectionChanged: (s) =>
                    _set(choices.copyWith(size: s.single)),
              ),
              if (anyVideo) ...[
                const SizedBox(height: Spacing.s12),
                Text(
                  l10n.media_overlayExport_resolution,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: Spacing.s8),
                SegmentedButton<ExportResolution>(
                  segments: [
                    ButtonSegment(
                      value: ExportResolution.original,
                      label: Text(l10n.media_overlayExport_resolutionOriginal),
                    ),
                    ButtonSegment(
                      value: ExportResolution.p1080,
                      label: Text(ExportResolution.p1080.id),
                    ),
                    ButtonSegment(
                      value: ExportResolution.p720,
                      label: Text(ExportResolution.p720.id),
                    ),
                  ],
                  selected: {choices.resolution},
                  onSelectionChanged: (s) =>
                      _set(choices.copyWith(resolution: s.single)),
                ),
              ],
              const SizedBox(height: Spacing.s16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: !canExport
                        ? null
                        : () => _export(
                            _effective(
                              choices,
                              diveReason,
                              speciesReason,
                              diverReason,
                            ),
                            OverlayExportDestination.save,
                          ),
                    icon: const Icon(Icons.download_outlined),
                    label: Text(l10n.media_overlayExport_save),
                  ),
                  // Where the share sheet takes no files (Linux), Share could
                  // only save, as the button beside it does.
                  if (canShareFiles) ...[
                    const SizedBox(width: Spacing.s8),
                    FilledButton.icon(
                      onPressed: !canExport
                          ? null
                          : () => _export(
                              _effective(
                                choices,
                                diveReason,
                                speciesReason,
                                diverReason,
                              ),
                              OverlayExportDestination.share,
                            ),
                      icon: const Icon(Icons.share_outlined),
                      label: Text(l10n.media_overlayExport_share),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// [choices] with the layers no selected item has turned off for this
  /// export only: the stored choice stays for items that have them.
  OverlayExportChoices _effective(
    OverlayExportChoices choices,
    LayerUnavailable? diveReason,
    LayerUnavailable? speciesReason,
    LayerUnavailable? diverReason,
  ) => choices.copyWith(
    face: choices.face && diveReason == null,
    profile: choices.profile && diveReason == null,
    species: choices.species && speciesReason == null && marineLifeLabelsShown,
    divers:
        choices.divers &&
        diverReason == null &&
        marineLifeLabelsShown &&
        diverDetectionEnabled,
  );
}

/// One layer's switch; off and disabled, with [reason] under it, when no
/// selected item has the layer.
class _LayerSwitch extends StatelessWidget {
  const _LayerSwitch({
    required this.title,
    required this.value,
    required this.reason,
    required this.enabled,
    required this.onChanged,
    this.note,
  });

  final String title;
  final bool value;
  final LayerUnavailable? reason;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final why = reason;
    final subtitle = why != null ? _reasonText(l10n, why) : note;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      value: why == null && value,
      onChanged: why == null && enabled ? onChanged : null,
    );
  }
}

String _reasonText(AppLocalizations l10n, LayerUnavailable reason) =>
    switch (reason) {
      LayerUnavailable.noDive => l10n.media_overlayExport_reasonNoDive,
      LayerUnavailable.notPositioned =>
        l10n.media_overlayExport_reasonNotPositioned,
      LayerUnavailable.noProfile => l10n.media_overlayExport_reasonNoProfile,
      LayerUnavailable.notAnalysed =>
        l10n.media_overlayExport_reasonNotAnalysed,
      LayerUnavailable.noNames => l10n.media_overlayExport_reasonNoNames,
      LayerUnavailable.noNamedDivers =>
        l10n.media_overlayExport_reasonNoNamedDivers,
    };

/// [ms] as m:ss, or h:mm:ss from an hour.
String _clock(int ms) {
  final total = ms ~/ 1000;
  final h = total ~/ 3600, m = (total % 3600) ~/ 60, s = total % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}
