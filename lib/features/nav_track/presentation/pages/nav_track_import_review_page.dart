import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/track_locations.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_picker/site_picker_sheet.dart';
import 'package:submersion/features/nav_track/data/services/nav_track_import_service.dart';
import 'package:submersion/features/nav_track/data/services/parsers/parsed_nav_track.dart';
import 'package:submersion/features/nav_track/domain/dive_route_link_draft.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track_point.dart';
import 'package:submersion/features/nav_track/domain/nav_track_corrector.dart';
import 'package:submersion/features/nav_track/domain/nav_track_segmenter.dart';
import 'package:submersion/features/nav_track/presentation/nav_track_parse_error_text.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_import_flow_providers.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_dive_choice_sheet.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_duplicate_choice_picker.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_review_warning_card.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_equipment_picker_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Pushes the route review page for [bytes] freshly picked/dropped as
/// [fileName] and returns once the diver leaves it (whether or not they
/// saved). The entry points that recognise a Seacraft ENC file (the
/// universal import wizard's hand-off card, the GPS logger's "Import track"
/// and the routes area's own import button) call this, and the Dive Edit
/// page's route sheet calls [navigateToNavTrackReviewForResult]. None of
/// them builds the page itself, so a route path or a button label never
/// needs to be duplicated.
///
/// [preview] is passed by a caller that already parsed the file itself to
/// report a failed parse in place (the routes area and the Dive Edit route
/// sheet); see [NavTrackImportReviewPage.preview].
Future<void> navigateToNavTrackReview(
  BuildContext context,
  Uint8List bytes, {
  required String fileName,
  NavTrackImportPreview? preview,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => NavTrackImportReviewPage(
        bytes: bytes,
        fileName: fileName,
        preview: preview,
      ),
    ),
  );
}

/// What the review page pops with in return mode: the route to link, and
/// for a stored route the diver chose to update from this file, the update
/// itself (issue #4231). That update is not written yet: the caller stages
/// it until its own Save, so a cancelled edit leaves the stored route as it
/// was. A new route comes back with no update, already stored unlinked.
typedef NavTrackImportResult = ({
  String routeId,
  StagedRouteFileUpdate? update,
});

/// Opens the review page in return mode, for a caller that links the route
/// itself later (the Dive Edit page's route sheet, which stages links until
/// the dive is saved). The page hides its dive picker, saves the route
/// unlinked, and pops with the result instead of opening the route. Null
/// when the diver leaves without saving.
Future<NavTrackImportResult?> navigateToNavTrackReviewForResult(
  BuildContext context,
  Uint8List bytes, {
  required String fileName,
  NavTrackImportPreview? preview,
}) {
  return Navigator.of(context).push<NavTrackImportResult>(
    MaterialPageRoute(
      builder: (_) => NavTrackImportReviewPage(
        bytes: bytes,
        fileName: fileName,
        preview: preview,
        returnResult: true,
      ),
    ),
  );
}

/// Opens the review page for a route the Seacraft ENC download page fetched
/// (design spec 2026-12-09-seacraft-enc-ble-import-design.md, D10): the page
/// works as usual but closes itself after saving, back to the download page,
/// which keeps downloading underneath. True when the route was saved (new or
/// as an update), false or null when the diver left without saving.
Future<bool?> navigateToNavTrackReviewAndClose(
  BuildContext context,
  Uint8List bytes, {
  required String fileName,
}) {
  return Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => NavTrackImportReviewPage(
        bytes: bytes,
        fileName: fileName,
        closeOnSave: true,
      ),
    ),
  );
}

/// Reviews a parsed Seacraft ENC route before it is written: the link
/// proposal, the dive site, warnings, and the save action (spec
/// 2026-09-10-underwater-nav-track-design.md, "Review page").
///
/// Parsing happens once, in [initState]: against the service's [prepare],
/// or reused from [preview] when a caller already parsed the file. The
/// routes area's import button and the Dive Edit route sheet do that,
/// through the navigate helpers above, so they can report a failed parse
/// themselves before ever pushing this page. Nothing is written until
/// [_save] calls its `commit`.
class NavTrackImportReviewPage extends ConsumerStatefulWidget {
  const NavTrackImportReviewPage({
    super.key,
    required this.bytes,
    required this.fileName,
    this.preview,
    this.returnResult = false,
    this.closeOnSave = false,
  });

  final Uint8List bytes;
  final String fileName;

  /// Already-parsed preview, when a caller (e.g. the routes area's import
  /// button) ran `NavTrackImportService.prepare` itself. Null re-parses
  /// [bytes] in [initState].
  final NavTrackImportPreview? preview;

  /// Return mode (see [navigateToNavTrackReviewForResult]): no dive picker,
  /// the route is saved unlinked, and the page pops with a
  /// [NavTrackImportResult] instead of opening the route.
  final bool returnResult;

  /// Close mode (see [navigateToNavTrackReviewAndClose]): after saving, the
  /// page confirms and pops with true instead of opening the route.
  final bool closeOnSave;

  @override
  ConsumerState<NavTrackImportReviewPage> createState() =>
      _NavTrackImportReviewPageState();
}

class _NavTrackImportReviewPageState
    extends ConsumerState<NavTrackImportReviewPage> {
  late final Future<NavTrackImportPreview> _previewFuture;

  Dive? _selectedDive;
  bool _diveChoiceInitialized = false;
  String? _siteId;
  String? _siteName;

  /// True once the diver has explicitly picked a site through [_pickSite],
  /// so a later dive selection never silently overwrites their own choice.
  bool _siteChosenManually = false;
  String? _equipmentId;
  String? _equipmentName;
  NavTrackDuplicateChoice _duplicateChoice = NavTrackDuplicateChoice.update;
  bool _busy = false;
  String? _error;

  final _nameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _previewFuture = widget.preview != null
        ? Future.value(widget.preview)
        : ref
              .read(navTrackImportServiceProvider)
              .prepare(widget.bytes, fileName: widget.fileName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// The link proposal defaults to the unique overlap match; several
  /// candidates or none leave the route unlinked until the diver chooses,
  /// and a nearest-by-time fallback dive is never proposed on its own. Runs
  /// once, the first time the preview is available.
  void _initializeDiveChoice(NavTrackImportPreview preview) {
    if (_diveChoiceInitialized) return;
    _diveChoiceInitialized = true;
    // Updating is proposed only for the same recording read again: a file
    // of the same name recorded at another time may be a different dive.
    _duplicateChoice = preview.duplicateIsSameRecording
        ? NavTrackDuplicateChoice.update
        : NavTrackDuplicateChoice.newTrack;
    // The caller links the route itself, so nothing is pre-selected here.
    if (widget.returnResult) return;
    _selectedDive = preview.candidateDives.length == 1
        ? preview.candidateDives.single
        : null;
    _applySiteFromSelectedDive();
  }

  /// Pre-fills the site from [_selectedDive]'s own hydrated site, unless the
  /// diver has already explicitly picked one through [_pickSite]. Without
  /// this, accepting or picking a dive that already has a site left the
  /// route with no default anchor unless the diver picked the same site
  /// again by hand.
  ///
  /// Also clears a previously pre-filled site when the newly selected dive
  /// has none (or none is selected at all): otherwise switching from a
  /// site-bearing dive to one with no site left the old site attached, even
  /// though it no longer matches the current selection.
  void _applySiteFromSelectedDive() {
    if (_siteChosenManually) return;
    final site = _selectedDive?.site;
    _siteId = site?.id;
    _siteName = site?.name;
  }

  void _selectDive(Dive? dive) => setState(() {
    _selectedDive = dive;
    _applySiteFromSelectedDive();
  });

  /// Opens the full nearest-by-time list (the same sheet as the detail
  /// page's "Choose dive") for a dive past the few shown inline.
  Future<void> _chooseAnotherDive(NavTrackImportPreview preview) async {
    final chosen = await showNavTrackDiveChoiceSheet(
      context,
      dives: preview.nearbyDives,
      selectedDiveId: _selectedDive?.id,
    );
    if (chosen != null && mounted) _selectDive(chosen);
  }

  Future<void> _pickSite() async {
    final result = await pickOrCreateSite(
      context,
      ref,
      selectedSiteId: _siteId,
      // Creating a brand-new site from mid-review is a separate flow this
      // page does not open, so the sheet offers no "New Dive Site" button;
      // the diver can still pick one already in their log, or leave the
      // route unanchored and set a site later from the routes area.
      allowCreate: false,
    );
    if (result != null && mounted) {
      setState(() {
        _siteId = result.id;
        _siteName = result.name;
        _siteChosenManually = true;
      });
    }
  }

  Future<void> _pickEquipment() async {
    final choice = await pickNavTrackEquipment(
      context,
      selectedEquipmentId: _equipmentId,
    );
    if (!mounted) return;
    switch (choice) {
      case NavTrackEquipmentChosen(:final item):
        setState(() {
          _equipmentId = item.id;
          _equipmentName = item.name;
        });
      case NavTrackEquipmentCleared():
        setState(() {
          _equipmentId = null;
          _equipmentName = null;
        });
      case NavTrackEquipmentPickCancelled():
        break;
    }
  }

  String _segmentSummary(
    AppLocalizations l10n,
    UnitFormatter units,
    List<NavTrackPoint> points,
    NavTrackSegmentation segmentation,
  ) {
    final underwater = segmentation.kinds
        .where((k) => k == NavTrackSampleKind.underwater)
        .length;
    final surface = segmentation.kinds
        .where((k) => k == NavTrackSampleKind.surfaceReckoned)
        .length;
    // Only a fix after the dive says anything about where it ended; a
    // pre-dive calibration does not.
    final postDiveFix = NavTrackCorrector.postDiveFixEvent(points);
    if (postDiveFix == null) {
      return l10n.navTrack_review_segmentSummaryNoFix(underwater);
    }
    // Where the fix settles, measured from the reckoned end: the same
    // target the gpsFix correction pulls the route to.
    final end = points[NavTrackCorrector.activeRange(points).end];
    final settled = NavTrackSegmenter.stabilizedFixPosition(
      points,
      postDiveFix,
    );
    final dNorth = settled.north - end.north;
    final dEast = settled.east - end.east;
    return l10n.navTrack_review_segmentSummaryWithFix(
      underwater,
      surface,
      units.formatDistance(math.sqrt(dNorth * dNorth + dEast * dEast)),
    );
  }

  /// True when this save updates the stored route rather than adding one.
  bool _updatesDuplicate(NavTrackImportPreview preview) =>
      preview.duplicateOfRouteId != null &&
      _duplicateChoice == NavTrackDuplicateChoice.update;

  /// Re-reads the stored duplicate's data from this file, keeping every
  /// setting on it (issue #4231), then leaves the page for that route.
  Future<void> _updateDuplicate(NavTrackImportPreview preview) async {
    final l10n = context.l10n;
    final routeId = preview.duplicateOfRouteId!;
    // Return mode writes nothing: the caller stages the update with its
    // other route changes until its own Save.
    if (widget.returnResult) {
      Navigator.of(context).pop<NavTrackImportResult>((
        routeId: routeId,
        update: (
          points: preview.parsed.points,
          sourceFile: preview.sourceFile,
          anchor: preview.parsed.anchor,
          sourceMetadata: preview.parsed.sourceMetadata,
        ),
      ));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await ref
          .read(navTrackImportServiceProvider)
          .updateFromFile(
            routeId: routeId,
            parsed: preview.parsed,
            sourceFile: preview.sourceFile,
          );
      // Deleted since the review opened (here or by a sync): nothing was
      // written, so say so rather than open a track that is gone. The diver
      // can still import the file as a new track.
      if (!updated) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _duplicateChoice = NavTrackDuplicateChoice.newTrack;
          _error = l10n.navTrack_common_trackNotFound;
        });
        return;
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.navTrack_review_trackSaveError(e.toString());
      });
      return;
    }
    if (!mounted) return;
    if (widget.closeOnSave) {
      return _close(l10n.navTrack_review_trackUpdatedConfirmation);
    }
    _leaveFor(routeId, l10n.navTrack_review_trackUpdatedConfirmation);
  }

  Future<void> _save(NavTrackImportPreview preview) async {
    if (_updatesDuplicate(preview)) return _updateDuplicate(preview);
    final l10n = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
    });
    final String id;
    try {
      final name = _nameController.text.trim();
      // A new route of its own, kept next to any duplicate: updating that
      // duplicate instead goes through [_updateDuplicate].
      id = await ref
          .read(navTrackImportServiceProvider)
          .commit(
            parsed: preview.parsed,
            sourceRef: preview.sourceRef,
            diverId: preview.diverId,
            dive: _selectedDive,
            siteId: _siteId,
            name: name.isEmpty ? null : name,
            deviceName: _equipmentName,
            equipmentId: _equipmentId,
            sourceFile: preview.sourceFile,
          );
    } on NavTrackParseException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = navTrackParseErrorText(l10n, e);
      });
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.navTrack_review_trackSaveError(e.toString());
      });
      return;
    }
    if (!mounted) return;
    if (widget.returnResult) {
      Navigator.of(
        context,
      ).pop<NavTrackImportResult>((routeId: id, update: null));
      return;
    }
    // Outside the try: the route is written by now, so nothing below may be
    // reported as a failed save (and invite a second, duplicate one).
    if (widget.closeOnSave) {
      return _close(l10n.navTrack_review_trackSavedConfirmation);
    }
    _leaveFor(id, l10n.navTrack_review_trackSavedConfirmation);
  }

  /// Confirms with [message] and closes the page, reporting a save.
  void _close(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    Navigator.of(context).pop<bool>(true);
  }

  /// Leaves the review for the route [id], confirming with [message].
  void _leaveFor(String id, String message) {
    //
    // The messenger is captured before navigating away: ScaffoldMessenger
    // is hoisted above the Navigator, so it keeps showing the snackbar on
    // whatever page ends up on screen next, but `context` itself may no
    // longer resolve to a live Scaffold once this page is popped (#2393:
    // without this, saving gave no confirmation at all, with or without a
    // site set, so it was unclear whether anything had happened).
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(content: Text(message)));
    //
    // Every entry point pushes this page imperatively (on the root
    // navigator from the drop target or share intent, on the shell's
    // otherwise), so a router `go` can neither remove it nor leave the new
    // route anything to return to (#2693). Leave this page itself, then
    // PUSH (not go) so back returns to where the import began (#647).
    //
    // The new route lives in the shell, so anything still on the root
    // navigator above the shell (a page such as Add Buddy that the share
    // intent interrupted, or a dialog) would cover it; close those too.
    final router = GoRouter.of(context);
    final rootNavigator = Navigator.of(context, rootNavigator: true);
    Navigator.of(context).pop();
    rootNavigator.popUntil((route) => route.isFirst);
    router.push(underwaterTrackLocation(id));
  }

  @override
  Widget build(BuildContext context) {
    final units = ref.watch(unitFormatterProvider);
    final l10n = context.l10n;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.navTrack_review_importTrackTitle)),
      body: FutureBuilder<NavTrackImportPreview>(
        future: _previewFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final error = snapshot.error;
          if (error != null) {
            final message = error is NavTrackParseException
                ? navTrackParseErrorText(l10n, error)
                : l10n.navTrack_review_importError(error.toString());
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(message, textAlign: TextAlign.center),
              ),
            );
          }
          final preview = snapshot.data!;
          _initializeDiveChoice(preview);
          return _buildReview(context, l10n, units, preview);
        },
      ),
    );
  }

  Widget _buildReview(
    BuildContext context,
    AppLocalizations l10n,
    UnitFormatter units,
    NavTrackImportPreview preview,
  ) {
    final theme = Theme.of(context);
    final points = preview.parsed.points;
    // An update keeps the stored route's own name, device, dive link and
    // site, so the review offers none of them (issue #4231).
    final updating = _updatesDuplicate(preview);
    final start = DateTime.fromMillisecondsSinceEpoch(
      points.first.timestamp * 1000,
      isUtc: true,
    );
    final end = DateTime.fromMillisecondsSinceEpoch(
      points.last.timestamp * 1000,
      isUtc: true,
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(preview.sourceRef, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          l10n.navTrack_review_sourceLabel,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (!updating) ...[
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
            decoration: InputDecoration(
              labelText: l10n.navTrack_review_nameHint,
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.navTrack_review_equipment,
            style: theme.textTheme.titleSmall,
          ),
          ListTile(
            key: const ValueKey('nav-track-equipment-picker'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.directions_boat_filled_outlined),
            title: Text(
              _equipmentName ?? l10n.navTrack_review_noEquipmentChosen,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _pickEquipment,
          ),
        ],
        const SizedBox(height: 24),
        _SummaryGrid(units: units, preview: preview, start: start, end: end),
        const SizedBox(height: 16),
        Text(
          _segmentSummary(
            l10n,
            units,
            preview.parsed.points,
            preview.segmentation,
          ),
          key: const ValueKey('nav-track-segment-summary'),
          style: theme.textTheme.bodyMedium,
        ),
        if (preview.hasNoMovement) ...[
          const SizedBox(height: 12),
          NavTrackReviewWarningCard(
            key: const ValueKey('nav-track-warning-no-movement'),
            text: l10n.navTrack_review_warningNoMovement,
          ),
        ],
        if (preview.duplicateOfRouteId != null) ...[
          const SizedBox(height: 12),
          NavTrackReviewWarningCard(
            key: const ValueKey('nav-track-warning-duplicate'),
            text: l10n.navTrack_review_trackDuplicateWarning,
          ),
          const SizedBox(height: 8),
          NavTrackDuplicateChoicePicker(
            value: _duplicateChoice,
            onChanged: (choice) => setState(() => _duplicateChoice = choice),
          ),
        ],
        if (!updating) ..._buildLinkFields(context, l10n, units, preview),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        ],
        const SizedBox(height: 24),
        FilledButton(
          key: const ValueKey('nav-track-import-save'),
          onPressed: _busy ? null : () => _save(preview),
          child: Text(
            updating
                ? l10n.navTrack_review_updateAction
                : l10n.navTrack_common_save,
          ),
        ),
      ],
    );
  }

  /// The dive link and site, which only a new track takes: an update keeps
  /// the stored route's own.
  List<Widget> _buildLinkFields(
    BuildContext context,
    AppLocalizations l10n,
    UnitFormatter units,
    NavTrackImportPreview preview,
  ) {
    final theme = Theme.of(context);
    final points = preview.parsed.points;
    return [
      if (!widget.returnResult) ...[
        const SizedBox(height: 24),
        Text(
          l10n.navTrack_review_linkToDive,
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        _DiveLinkPicker(
          candidates: preview.candidateDives,
          nearby: preview.nearbyDives,
          selected: _selectedDive,
          recordingStartSeconds: points.first.timestamp,
          units: units,
          onChanged: _selectDive,
          onChooseAnother: () => _chooseAnotherDive(preview),
        ),
      ],
      const SizedBox(height: 24),
      Text(l10n.navTrack_review_diveSite, style: theme.textTheme.titleSmall),
      const SizedBox(height: 4),
      ListTile(
        key: const ValueKey('nav-track-site-picker'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.place_outlined),
        title: Text(_siteName ?? l10n.navTrack_review_noSiteChosen),
        trailing: const Icon(Icons.chevron_right),
        onTap: _pickSite,
      ),
    ];
  }
}

class _SummaryGrid extends StatelessWidget {
  const _SummaryGrid({
    required this.units,
    required this.preview,
    required this.start,
    required this.end,
  });

  final UnitFormatter units;
  final NavTrackImportPreview preview;
  final DateTime start;
  final DateTime end;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final stats = preview.stats;
    final duration = Duration(seconds: stats.durationSeconds);
    final durationText =
        '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';
    final rows = <(String, String)>[
      (
        l10n.navTrack_review_row_start,
        '${units.formatDate(start)} ${units.formatTime(start)}',
      ),
      (
        l10n.navTrack_review_row_end,
        '${units.formatDate(end)} ${units.formatTime(end)}',
      ),
      (l10n.navTrack_review_row_duration, durationText),
      (
        l10n.navTrack_review_row_distance,
        units.formatDistance(stats.totalDistance),
      ),
      (l10n.navTrack_review_row_maxDepth, units.formatDepth(stats.maxDepth)),
      if (stats.maxSpeed != null)
        (
          l10n.navTrack_review_row_maxSpeed,
          units.formatTrackSpeed(stats.maxSpeed!),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(label),
                Text(
                  value,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DiveLinkPicker extends StatelessWidget {
  const _DiveLinkPicker({
    required this.candidates,
    required this.nearby,
    required this.selected,
    required this.recordingStartSeconds,
    required this.units,
    required this.onChanged,
    required this.onChooseAnother,
  });

  /// How many of [nearby] are offered inline; the rest are one tap away in
  /// the "Choose another dive..." sheet.
  static const int inlineNearbyCount = 5;

  final List<Dive> candidates;
  final List<Dive> nearby;
  final Dive? selected;
  final int recordingStartSeconds;
  final UnitFormatter units;
  final ValueChanged<Dive?> onChanged;
  final VoidCallback onChooseAnother;

  // A minimal inline picker: candidates ordered by NavTrackMatcher's own
  // overlap ranking, plus "leave unlinked". The fuller `DiveLinkPicker`
  // widget (design spec's own name for the shared dive/route picker) is
  // being built by another agent on this branch for the dive detail
  // section and the routes-area detail page; once it exists, this can
  // delegate to it instead of its own RadioListTile column.
  //
  // With no overlap candidate at all (a recording device's clock too far
  // off, issue #2691) it falls back to the dives nearest by start time,
  // each labelled with how far it lies from the recording.
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final fallback = candidates.isEmpty;
    final candidateIds = {for (final dive in candidates) dive.id};
    final offered = fallback ? nearby.take(inlineNearbyCount) : candidates;
    final current = selected;
    final rows = [
      ...offered,
      // The current choice is always visible, even when it came from the
      // sheet or from the caller rather than from the rows above.
      if (current != null && offered.every((d) => d.id != current.id)) current,
    ];
    return RadioGroup<String?>(
      groupValue: selected?.id,
      onChanged: (id) => onChanged(rows.where((d) => d.id == id).firstOrNull),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (fallback && nearby.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                l10n.navTrack_review_noOverlapHint,
                key: const ValueKey('nav-track-link-no-overlap-hint'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          RadioListTile<String?>(
            key: const ValueKey('nav-track-link-unlinked'),
            value: null,
            dense: true,
            title: Text(l10n.navTrack_review_leaveUnlinked),
          ),
          for (final dive in rows)
            RadioListTile<String?>(
              key: ValueKey('nav-track-link-${dive.id}'),
              value: dive.id,
              dense: true,
              title: Text(
                '${units.formatDate(dive.effectiveEntryTime)} '
                '${units.formatTime(dive.effectiveEntryTime)}',
              ),
              subtitle: candidateIds.contains(dive.id)
                  ? null
                  : Text(_offsetFromRecording(l10n, dive)),
            ),
          if (fallback && nearby.length > inlineNearbyCount)
            ListTile(
              key: const ValueKey('nav-track-link-choose-another'),
              dense: true,
              leading: const Icon(Icons.more_horiz),
              title: Text(l10n.navTrack_review_chooseAnotherDive),
              trailing: const Icon(Icons.chevron_right),
              onTap: onChooseAnother,
            ),
        ],
      ),
    );
  }

  /// How far [dive]'s entry lies from the recording's first sample, e.g.
  /// "2h 0min before the recording": a consistent offset across a
  /// diver's imports points at a device clock set wrong.
  String _offsetFromRecording(AppLocalizations l10n, Dive dive) {
    final diveStartSeconds =
        dive.effectiveEntryTime.millisecondsSinceEpoch ~/ 1000;
    final deltaSeconds = diveStartSeconds - recordingStartSeconds;
    final offset = Duration(seconds: deltaSeconds.abs());
    final amount = offset.inDays > 0
        ? l10n.navTrack_review_offsetDays(
            offset.inDays,
            offset.inHours.remainder(24),
          )
        : offset.inHours > 0
        ? l10n.navTrack_list_durationHours(
            offset.inHours,
            offset.inMinutes.remainder(60),
          )
        : l10n.navTrack_list_durationMinutes(offset.inMinutes);
    return deltaSeconds < 0
        ? l10n.navTrack_review_offsetBefore(amount)
        : l10n.navTrack_review_offsetAfter(amount);
  }
}
