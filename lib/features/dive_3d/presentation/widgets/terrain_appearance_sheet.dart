import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/async_value_extensions.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_3d/domain/spatial/vertical_exaggeration.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/terrain_controls_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// Opens the settings of the 3D terrain views (issue #6207): the terrain's
/// appearance, and the controls. [lakeRenderer] says which renderer the view
/// draws with, for the gestures explained there. [siteId],
/// when given, shows the per-site vertical-exaggeration section (issue
/// #2141 follow-up) -- omitted for views with no persistent site (e.g. the
/// single-dive spatial page), where exaggeration does not apply.
///
/// [isolatePaths] must match whatever `SiteTerrainPane.playbackContext`
/// implies for the caller's own `siteSeascapeProvider` watch (issue #3571):
/// a mismatch mints a second, separately-cached scene just for this sheet,
/// repeating the every-other-dive reconstruction the caller's own isolated
/// scene was built to skip, and reintroduces the vertical-exaggeration
/// slider's startup flicker (see `_ExaggerationSection`'s own doc comment)
/// since that second fetch starts out loading while the caller's is
/// already ready. No default: a caller with no site of its own (so
/// [siteId] is also omitted) can pass either value with no effect, but a
/// caller that DOES have a site must consciously pick one instead of
/// silently inheriting a default that happens to be wrong for it.
///
/// [automaticExaggeration] is the exaggeration the caller draws without an
/// override, when it is not the seascape's own (the lake renderer draws
/// true to scale): the slider then starts there and the seascape is not
/// built just to read it.
void showTerrainAppearanceSheet(
  BuildContext context, {
  String? siteId,
  required bool isolatePaths,
  required bool lakeRenderer,
  double? automaticExaggeration,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // A scroll-controlled sheet grows to whatever its content asks for, and
    // this content is taller than a phone. Left alone it reached y=0, putting
    // the drag handle inside Android's notification-shade swipe zone -- so
    // pulling the sheet down opened the system shade instead of closing it,
    // and the sheet could not be dismissed at all (issue #1188). The safe
    // area keeps it clear of the status bar; the height cap leaves a strip of
    // scrim above it so tapping outside stays an obvious way out.
    useSafeArea: true,
    showDragHandle: true,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.of(context).size.height * _maxHeightFraction,
    ),
    // The custom-level rows open a keypad. Without a viewInsets pad the sheet
    // keeps its full height, so the lower rows and the add button sit behind
    // the keyboard with no scroll extent left to bring them up (issue #1094).
    // Not redundant with useSafeArea: that inserts SafeArea(bottom: false),
    // so the sheet deliberately runs to the bottom edge of the screen. This
    // one supplies the bottom inset the outer one skips, keeping the last
    // control clear of the home indicator. Nothing is applied twice -- a
    // SafeArea strips the padding it consumes out of the MediaQuery, so the
    // horizontal insets are already zero by the time this one reads them.
    builder: (sheetContext) => SafeArea(
      child: Padding(
        key: const ValueKey('terrainAppearanceSheetInsets'),
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SheetHeader(onClose: () => Navigator.of(sheetContext).pop()),
            // Loose fit: the sheet still hugs short content, but a body
            // taller than the cap scrolls under the pinned header instead of
            // pushing it (and the close action) off the screen.
            Flexible(
              child: SingleChildScrollView(
                child: TerrainAppearanceSheet(
                  siteId: siteId,
                  isolatePaths: isolatePaths,
                  lakeRenderer: lakeRenderer,
                  automaticExaggeration: automaticExaggeration,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Share of the screen the sheet may occupy at most.
const double _maxHeightFraction = 0.85;

/// Title plus an explicit way out. The drag handle alone is not enough on
/// Android, where a downward drag near the top edge belongs to the system.
class _SheetHeader extends StatelessWidget {
  final VoidCallback onClose;

  const _SheetHeader({required this.onClose});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.l10n.dive3d_seascape_viewSettings,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          TextButton(
            key: const ValueKey('terrainAppearanceCloseButton'),
            onPressed: onClose,
            child: Text(context.l10n.common_action_close),
          ),
        ],
      ),
    );
  }
}

/// Issue #1065 knobs: ramp depth range, banded gradient, contour mode with
/// a custom level editor, line thickness, steep-wall angle. Every change
/// writes straight through SettingsNotifier (device-local persistence),
/// so both seascape pages and their providers react immediately.
class TerrainAppearanceSheet extends ConsumerWidget {
  /// The site this sheet was opened for; null hides the vertical-
  /// exaggeration section (issue #2141 follow-up), which only makes sense
  /// for a persistent site, not the single-dive spatial page.
  final String? siteId;

  /// See [showTerrainAppearanceSheet]'s doc comment.
  final bool isolatePaths;

  /// See [showTerrainAppearanceSheet]'s doc comment.
  final bool lakeRenderer;

  /// See [showTerrainAppearanceSheet]'s doc comment.
  final double? automaticExaggeration;

  const TerrainAppearanceSheet({
    super.key,
    this.siteId,
    required this.isolatePaths,
    required this.lakeRenderer,
    this.automaticExaggeration,
  });

  static const List<int?> _palette = [
    null, // default ink
    0xFFEF4444,
    0xFFF97316,
    0xFFFDE047,
    0xFF10B981,
    0xFF3B82F6,
    0xFFA855F7,
  ];
  static const double _defaultRampMaxMeters = 40.0;

  /// Seed for a newly added custom level, in DISPLAY units: the editor rows
  /// read in the diver's unit, so a fixed metric seed would greet a feet
  /// diver with 32.8 rather than a round number.
  static const double _defaultNewLevelDisplay = 10.0;

  /// Vertical rhythm. The sheet stacks segmented buttons, switches, sliders
  /// and a row editor, each of which brings its own padding, so the gaps are
  /// named here to keep one consistent scale instead of ad-hoc spacers.
  static const _labelGap = SizedBox(height: 8);
  static const _controlGap = SizedBox(height: 16);
  static const _sectionRule = Divider(height: 40);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final appearance = ref.watch(
      settingsProvider.select((s) => s.seascapeAppearance),
    );
    final depthUnit = ref.watch(settingsProvider.select((s) => s.depthUnit));
    final unitInMeters = depthUnit == DepthUnit.feet ? 0.3048 : 1.0;
    final notifier = ref.read(settingsProvider.notifier);
    void update(SeascapeAppearance next) =>
        notifier.setSeascapeAppearance(next);

    String depthText(double meters) =>
        '${_formatDisplay(meters / unitInMeters)} ${depthUnit.symbol}';

    final rampMax = appearance.rampMaxDepthMeters;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.dive3d_seascape_appearance,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          _labelGap,
          Text(l10n.dive3d_seascape_appearance_surface),
          _labelGap,
          SegmentedButton<SeascapeSurfaceMode>(
            key: const ValueKey('seascapeSurfaceModeSegments'),
            segments: [
              ButtonSegment(
                value: SeascapeSurfaceMode.depth,
                label: Text(l10n.dive3d_seascape_appearance_surfaceDepth),
              ),
              ButtonSegment(
                value: SeascapeSurfaceMode.imagery,
                label: Text(l10n.dive3d_seascape_appearance_surfaceImagery),
              ),
              ButtonSegment(
                value: SeascapeSurfaceMode.blend,
                label: Text(l10n.dive3d_seascape_appearance_surfaceBlend),
              ),
            ],
            selected: {appearance.surfaceMode},
            onSelectionChanged: (sel) =>
                update(appearance.copyWith(surfaceMode: sel.single)),
          ),
          _controlGap,
          SwitchListTile(
            key: const ValueKey('seascapeRampRangeSwitch'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.dive3d_seascape_appearance_rampRange),
            value: rampMax != null,
            onChanged: (on) => update(
              on
                  ? appearance.copyWith(
                      rampMaxDepthMeters: _defaultRampMaxMeters,
                    )
                  : appearance.copyWith(clearRampMax: true),
            ),
          ),
          if (rampMax != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.dive3d_seascape_appearance_rampMax),
              subtitle: Slider(
                key: const ValueKey('seascapeRampMaxSlider'),
                min: 5,
                max: 200,
                value: (rampMax / unitInMeters).clamp(5.0, 200.0),
                onChanged: AppHaptics.of(context).slider(
                  (v) => update(
                    appearance.copyWith(
                      rampMaxDepthMeters: v.roundToDouble() * unitInMeters,
                    ),
                  ),
                  min: 5,
                  max: 200,
                ),
              ),
              trailing: Text(depthText(rampMax)),
            ),
          SwitchListTile(
            key: const ValueKey('seascapeBandedSwitch'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.dive3d_seascape_appearance_banded),
            value: appearance.rampBanded,
            onChanged: (on) => update(appearance.copyWith(rampBanded: on)),
          ),
          _sectionRule,
          Text(l10n.dive3d_seascape_appearance_contours),
          _labelGap,
          SegmentedButton<SeascapeContourMode>(
            key: const ValueKey('seascapeContourModeSegments'),
            segments: [
              ButtonSegment(
                value: SeascapeContourMode.auto,
                label: Text(l10n.dive3d_seascape_appearance_contourAuto),
              ),
              ButtonSegment(
                value: SeascapeContourMode.custom,
                label: Text(l10n.dive3d_seascape_appearance_contourCustom),
              ),
            ],
            selected: {appearance.contourMode},
            onSelectionChanged: (sel) =>
                update(appearance.copyWith(contourMode: sel.single)),
          ),
          if (appearance.contourMode == SeascapeContourMode.custom) ...[
            _labelGap,
            for (var i = 0; i < appearance.customLevels.length; i++)
              _LevelRow(
                key: ValueKey('seascapeLevelRow$i'),
                index: i,
                level: appearance.customLevels[i],
                unitInMeters: unitInMeters,
                unitSymbol: depthUnit.symbol,
                notifier: notifier,
              ),
            TextButton.icon(
              key: const ValueKey('seascapeAddLevelButton'),
              icon: const Icon(Icons.add),
              label: Text(l10n.dive3d_seascape_appearance_addLevel),
              onPressed: () => update(
                appearance.copyWith(
                  customLevels: [
                    ...appearance.customLevels,
                    SeascapeContourLevel(
                      depthMeters: _defaultNewLevelDisplay * unitInMeters,
                    ),
                  ],
                ),
              ),
            ),
          ],
          _sectionRule,
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.dive3d_seascape_appearance_wallAngle),
            subtitle: Slider(
              key: const ValueKey('seascapeWallAngleSlider'),
              min: 5,
              max: 90,
              divisions: 85,
              value: appearance.wallAngleDeg.clamp(5.0, 90.0),
              onChanged: AppHaptics.of(context).slider(
                (v) => update(
                  appearance.copyWith(wallAngleDeg: v.roundToDouble()),
                ),
                min: 5,
                max: 90,
                stepped: true,
              ),
            ),
            trailing: Text('${appearance.wallAngleDeg.round()}°'),
          ),
          Text(
            l10n.dive3d_seascape_appearance_wallAngleNote,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (siteId != null)
            _ExaggerationSection(
              siteId: siteId!,
              isolatePaths: isolatePaths,
              automaticExaggeration: automaticExaggeration,
            ),
          _sectionRule,
          TerrainControlsSection(lakeRenderer: lakeRenderer),
        ],
      ),
    );
  }
}

/// Manual override of the site terrain's vertical exaggeration (issue
/// #2141 follow-up), starting from whatever value the terrain is
/// currently rendered with (automatic or already overridden).
///
/// The readout follows the thumb, and the override is written once it is let
/// go: each new value builds the terrain again, and a lake view starts over
/// from its first camera position with it.
///
/// A separate stateful widget so it can remember the last READY exaggeration
/// across the provider's own transient rebuilds: [siteSeascapeProvider]
/// watches the override, so each write rebuilds it. Reading `.valueOrNull`
/// straight off that rebuild would drop to null while it is (re)computing
/// and snap the slider to 1.0x and back (Copilot review) -- [_lastKnownAuto]
/// bridges those gaps instead of depending on how long Riverpod happens to
/// keep the previous AsyncValue around.
class _ExaggerationSection extends ConsumerStatefulWidget {
  final String siteId;

  /// Matches whichever SiteSeascapeRequest.isolatePaths the sheet's caller
  /// is already using for its own base-scene watch (issue #3571), so this
  /// section's siteSeascapeProvider read shares that one cache entry
  /// instead of forcing a second, redundant site-wide reconstruction.
  final bool isolatePaths;

  /// See [showTerrainAppearanceSheet]'s doc comment.
  final double? automaticExaggeration;

  const _ExaggerationSection({
    required this.siteId,
    required this.isolatePaths,
    this.automaticExaggeration,
  });

  @override
  ConsumerState<_ExaggerationSection> createState() =>
      _ExaggerationSectionState();
}

class _ExaggerationSectionState extends ConsumerState<_ExaggerationSection> {
  double? _lastKnownAuto;

  /// Where the thumb is while it is held; null once it is let go.
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final override = ref.watch(
      settingsProvider.select(
        (s) => s.seascapeVerticalExaggerationOverrides[widget.siteId],
      ),
    );
    // axisInputs.verticalExaggeration is identical whether the scene is
    // isolated or not (issue #3571's isolatePaths only changes which dive
    // paths get reconstructed, not terrain/appearance) -- matching
    // widget.isolatePaths here is purely so this shares the SAME cache
    // entry the sheet's opener is already using, instead of minting a
    // second, separately-cached scene (see the class doc comment).
    final fixedAuto = widget.automaticExaggeration;
    if (fixedAuto != null) {
      _lastKnownAuto = fixedAuto;
    } else {
      final seascapeState = ref
          .watch(
            siteSeascapeProvider((
              siteId: widget.siteId,
              isolatePaths: widget.isolatePaths,
            )),
          )
          .valueOrNull;
      if (seascapeState is SiteSeascapeReady) {
        _lastKnownAuto = seascapeState.axisInputs.verticalExaggeration;
      }
    }
    // Clamped once, here, so the thumb, the drag label and the trailing
    // readout can never disagree: an out-of-range stored override used to
    // move the thumb to the end of the track while both texts printed the
    // raw value (Copilot review).
    final effective = clampManualVerticalExaggeration(
      _dragging ?? override ?? _lastKnownAuto ?? minManualVerticalExaggeration,
    );
    void setOverride(double? factor) => ref
        .read(settingsProvider.notifier)
        .setSeascapeVerticalExaggerationOverride(widget.siteId, factor);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TerrainAppearanceSheet._sectionRule,
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.dive3d_seascape_verticalExaggeration),
          subtitle: Slider(
            key: const ValueKey('seascapeExaggerationSlider'),
            min: minManualVerticalExaggeration,
            max: maxManualVerticalExaggeration,
            value: effective,
            label: '${effective.toStringAsFixed(1)}×',
            onChanged: AppHaptics.of(context).slider(
              (v) => setState(() => _dragging = v),
              min: minManualVerticalExaggeration,
              max: maxManualVerticalExaggeration,
            ),
            onChangeEnd: (v) {
              setState(() => _dragging = null);
              setOverride(v);
            },
          ),
          trailing: Text('${effective.toStringAsFixed(1)}×'),
        ),
        if (override != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const ValueKey('seascapeExaggerationReset'),
              icon: const Icon(Icons.replay, size: 16),
              label: Text(l10n.dive3d_seascape_verticalExaggerationReset),
              onPressed: () => setOverride(null),
            ),
          ),
      ],
    );
  }
}

/// Depth in the diver's unit, trimmed to a whole number when it is one and
/// written with the diver's decimal separator so the field can be read back
/// (#1091).
String _formatDisplay(double display) => formatRoundedForInput(display, 1);

/// One custom contour level. Stateful because the depth box owns a controller:
/// a decimal keypad offers no submit key, so the row commits when the field
/// loses focus and again if the sheet is dismissed with an edit still pending
/// (issue #1094 — typed levels used to be discarded outright).
///
/// Every mutation reads the CURRENT appearance out of the container rather
/// than a value captured at build time, so a commit that lands after the row
/// is gone cannot resurrect a level the diver just deleted.
class _LevelRow extends StatefulWidget {
  final int index;
  final SeascapeContourLevel level;
  final double unitInMeters;
  final String unitSymbol;
  final SettingsNotifier notifier;

  const _LevelRow({
    super.key,
    required this.index,
    required this.level,
    required this.unitInMeters,
    required this.unitSymbol,
    required this.notifier,
  });

  @override
  State<_LevelRow> createState() => _LevelRowState();
}

class _LevelRowState extends State<_LevelRow> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  /// Captured once so a commit deferred past disposal still has a live handle
  /// to read the settings from; `listen: false` because this runs outside
  /// build. The app-level container outlives the sheet.
  late final ProviderContainer _container;

  double get _display => widget.level.depthMeters / widget.unitInMeters;

  /// Null once the scope is gone. The disposal commit runs during teardown,
  /// which in tests can land after the container has been torn down, and
  /// reading a disposed container throws. Disposing a container disposes its
  /// notifiers too, so the notifier's mounted flag is the public proxy for
  /// "is this container still readable".
  SeascapeAppearance? get _appearance => widget.notifier.mounted
      ? _container.read(settingsProvider).seascapeAppearance
      : null;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    _controller = TextEditingController(text: _formatDisplay(_display));
    _focusNode = FocusNode()..addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant _LevelRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Rows are keyed by index, so a deleted row shifts its neighbours up and a
    // unit switch restates every level. Re-seed whenever the value this row
    // represents actually moved; mid-typing it never does, so this cannot
    // clobber the diver's keystrokes.
    final wasDisplay = oldWidget.level.depthMeters / oldWidget.unitInMeters;
    if ((wasDisplay - _display).abs() > 1e-9) {
      _controller.text = _formatDisplay(_display);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    final pending = _pendingAppearance();
    if (pending != null) {
      // Unmounting runs inside a state-locked finalizeTree, so notifying
      // Riverpod here directly would trip markNeedsBuild. Land it after.
      final notifier = widget.notifier;
      scheduleMicrotask(() {
        if (notifier.mounted) notifier.setSeascapeAppearance(pending);
      });
    }
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (_focusNode.hasFocus || !mounted) return;
    final pending = _pendingAppearance();
    if (pending != null) {
      widget.notifier.setSeascapeAppearance(pending);
    } else {
      // Unparseable or non-positive: put the stored level back on screen
      // rather than leaving a number that will never be adopted.
      _controller.text = _formatDisplay(_display);
    }
  }

  /// The appearance this row's box would produce, or null when the text is
  /// unusable or already matches what is stored.
  SeascapeAppearance? _pendingAppearance() {
    // Read in the diver's locale, matching _formatDisplay. A blanket
    // replaceAll(',', '.') would misread the en_US thousands separator,
    // turning "1,250" into 1.25 (#1091).
    final typed = switch (readNumber(_controller.text)) {
      NumberValue(:final value) => value,
      // Nothing to apply; an unreadable box shows its own error.
      NumberBlank() || NumberInvalid() => null,
    };
    if (typed == null || !typed.isFinite || typed <= 0) return null;
    final appearance = _appearance;
    if (appearance == null || widget.index >= appearance.customLevels.length) {
      return null;
    }
    final current = appearance.customLevels[widget.index];
    // Compare in DISPLAY space at the precision the box actually shows. The
    // box renders one decimal, so 30 m reads as "98.4" ft and parsing that
    // back gives 29.99232 m; a metres comparison would call that an edit and
    // shave the level a little on every blur and every dismissal.
    if (_formatDisplay(current.depthMeters / widget.unitInMeters) ==
        _formatDisplay(typed)) {
      return null;
    }
    final meters = typed * widget.unitInMeters;
    return appearance.copyWith(
      customLevels: _replace(
        appearance,
        SeascapeContourLevel(depthMeters: meters, colorArgb: current.colorArgb),
      ),
    );
  }

  List<SeascapeContourLevel> _replace(
    SeascapeAppearance appearance,
    SeascapeContourLevel? next,
  ) => [
    for (var i = 0; i < appearance.customLevels.length; i++)
      if (i != widget.index) appearance.customLevels[i] else ?next,
  ];

  void _write(SeascapeContourLevel? next) {
    final appearance = _appearance;
    if (appearance == null || widget.index >= appearance.customLevels.length) {
      return;
    }
    widget.notifier.setSeascapeAppearance(
      appearance.copyWith(customLevels: _replace(appearance, next)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      // The boxes carry their own border, so without this the rows read as
      // one dense block rather than a list.
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: TextField(
              key: ValueKey('seascapeLevelField${widget.index}'),
              controller: _controller,
              focusNode: _focusNode,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.done,
              // The bare number read as ambiguous between metres and feet
              // (issue #1094); the box now carries the diver's own unit.
              decoration: InputDecoration(
                suffixText: widget.unitSymbol,
                // Unreadable text used to be ignored without a word (#1900).
                errorText: invalidNumberText(context, _controller.text),
                errorMaxLines: 3,
              ),
              // Rebuild for the error line as the diver types.
              onChanged: (_) => setState(() {}),
              onTapOutside: (_) => _focusNode.unfocus(),
              onEditingComplete: _focusNode.unfocus,
              onSubmitted: (_) => _focusNode.unfocus(),
            ),
          ),
          const SizedBox(width: 12),
          // Expanded rather than a trailing Spacer: the "default ink" entry is a
          // translated phrase, and a Spacer cannot give back space once the row
          // is full, so a long translation used to overflow a phone row.
          Expanded(
            child: DropdownButton<int?>(
              key: ValueKey('seascapeLevelColor${widget.index}'),
              value: widget.level.colorArgb,
              isExpanded: true,
              items: [
                for (final c in TerrainAppearanceSheet._palette)
                  DropdownMenuItem(
                    value: c,
                    child: c == null
                        ? Text(
                            context
                                .l10n
                                .dive3d_seascape_appearance_defaultColor,
                            overflow: TextOverflow.ellipsis,
                          )
                        : CircleAvatar(radius: 8, backgroundColor: Color(c)),
                  ),
              ],
              onChanged: (c) => _write(
                SeascapeContourLevel(
                  depthMeters: widget.level.depthMeters,
                  colorArgb: c,
                ),
              ),
            ),
          ),
          IconButton(
            key: ValueKey('seascapeLevelRemove${widget.index}'),
            icon: const Icon(Icons.delete_outline),
            onPressed: () {
              // Drop focus first so the row being removed cannot commit its old
              // text back over the shifted list on the way out.
              _focusNode.unfocus();
              _write(null);
            },
          ),
        ],
      ),
    );
  }
}
