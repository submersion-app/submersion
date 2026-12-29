import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/core/domain/visibility/effective_visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_day/presentation/debrief/debrief_answers.dart';
import 'package:submersion/features/dive_day/presentation/debrief/debrief_question_pages.dart';
import 'package:submersion/features/dive_day/presentation/debrief/debrief_store.dart';
import 'package:submersion/features/dive_day/presentation/debrief/dive_owner_visibility_scales.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_tap_guard.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/formatters/swell_display.dart';
import 'package:submersion/features/dive_log/presentation/formatters/visibility_display.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_visibility_scale_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The least height of the debrief's Back and Skip buttons: smaller than an
/// answer, still easy to hit (issue #6052).
const double _navMinHeight = 56;

/// The few questions about a dive just made (issue #6052): visibility,
/// current, swell and a rating, each one tap, then an optional note.
///
/// Each answer is saved as it is tapped, so nothing is lost if the phone is
/// locked part-way. The diver's "after editing" rules run once, when the
/// debrief closes, for all the answers together.
class DiveDebriefView extends ConsumerStatefulWidget {
  const DiveDebriefView({
    super.key,
    required this.diveId,
    required this.onClose,
  });

  final String diveId;

  /// Called once when the debrief ends while it is still on the page. A
  /// debrief the page takes down itself has no one left to tell.
  final VoidCallback onClose;

  @override
  ConsumerState<DiveDebriefView> createState() => _DiveDebriefViewState();
}

class _DiveDebriefViewState extends ConsumerState<DiveDebriefView> {
  final _log = LoggerService.forClass(DiveDebriefView);

  Dive? _dive;
  int _index = 0;

  /// Whether a save is in flight: a second tap waits its turn.
  bool _saving = false;
  bool _wroteAnything = false;
  bool _closed = false;
  bool _rulesRun = false;

  /// Runs the after-edit rules; taken when the debrief opens.
  Future<Future<void> Function()>? _rules;

  /// What is typed for the note. Held here rather than by the note's own
  /// question, so it is still there after a Back to an earlier question.
  final _note = TextEditingController();

  DebriefQuestion get _question => DebriefQuestion.values[_index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _open();
    });
  }

  @override
  void dispose() {
    // Taken down without closing (a dive entered from the lock screen, a
    // tap on another page of the app): the answers already saved still get
    // their rules. A save still in flight runs them when it lands.
    if (!_closed) {
      _closed = true;
      if (!_saving) unawaited(_runRules());
    }
    _note.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    // Before the first write, as the rules compare against the dive as it
    // stands now.
    _rules = ref.read(debriefRulesCaptureProvider)(context, ref, widget.diveId);
    final gone = context.l10n.diveDay_debrief_gone;
    final unread = context.l10n.common_error_tryAgain;
    final messenger = ScaffoldMessenger.of(context);
    Dive? dive;
    var readFailed = false;
    try {
      dive = await ref.read(debriefStoreProvider).read(widget.diveId);
    } catch (e, stackTrace) {
      readFailed = true;
      _log.error('Failed to read a dive', error: e, stackTrace: stackTrace);
    }
    if (!mounted) return;
    if (dive == null) {
      // A read that failed is not a dive that is gone.
      messenger.showSnackBar(
        SnackBar(content: Text(readFailed ? unread : gone)),
      );
      await _close();
      return;
    }
    setState(() => _dive = dive);
  }

  /// Runs the after-edit rules for the answers saved, once. Uses nothing
  /// of the tree, so it also runs for a debrief that has left it.
  Future<void> _runRules() async {
    final rules = _rules;
    if (_rulesRun || !_wroteAnything || rules == null) return;
    _rulesRun = true;
    try {
      await (await rules)();
    } catch (e, stackTrace) {
      // The answers are saved: a rule that fails must not undo that or
      // keep the debrief open.
      _log.error(
        'Failed to run rules after a debrief',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Waits for the before check taken when the debrief opened. One that
  /// failed is logged when the rules are run, not here.
  Future<void> _beforeCheck() async {
    try {
      await _rules;
    } catch (_) {}
  }

  Future<void> _close() async {
    if (_closed) return;
    // Nothing more to show or tap, whatever the page does with onClose.
    setState(() => _closed = true);
    // A save still in flight runs them when it lands, after its own write.
    if (!_saving) await _runRules();
    // The page may have taken the debrief down, or gone itself, while the
    // rules ran.
    if (mounted) widget.onClose();
  }

  void _next() {
    if (_index + 1 >= DebriefQuestion.values.length) {
      _close();
    } else {
      setState(() => _index++);
    }
  }

  void _back() {
    if (_index == 0) {
      _close();
    } else {
      setState(() => _index--);
    }
  }

  /// Saves one answer and moves on; a failure says so and ends the debrief.
  Future<void> _answer(Dive Function(Dive stored) apply) async {
    if (_saving || _closed) return;
    final failed = context.l10n.diveDay_saveFailed;
    final messenger = ScaffoldMessenger.of(context);
    final store = ref.read(debriefStoreProvider);
    final cardId = debriefCardId(_question);
    setState(() => _saving = true);
    try {
      // The rules' before check reads the dive as it stands. An answer
      // written while it is still reading would be taken for how the dive
      // stood before the debrief, and the rules it calls for would not run.
      await _beforeCheck();
      final changed = await store.save(widget.diveId, apply, cardId);
      if (changed) _wroteAnything = true;
      if (_closed) {
        // Closed, or taken down, while this answer was being saved: its
        // rules were not run then.
        await _runRules();
        return;
      }
      // The answer is saved. A re-read that fails must not read as a save
      // that failed: the diver would be told the answer was lost. The dive
      // as last read stands in until the next answer reads it again.
      Dive? fresh;
      try {
        fresh = await store.read(widget.diveId);
      } catch (e, stackTrace) {
        _log.error(
          'Failed to read a dive back after a debrief answer',
          error: e,
          stackTrace: stackTrace,
        );
      }
      if (_closed) {
        await _runRules();
        return;
      }
      setState(() {
        _dive = fresh ?? _dive;
        _saving = false;
      });
      _next();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save a debrief answer',
        error: e,
        stackTrace: stackTrace,
      );
      messenger.showSnackBar(SnackBar(content: Text(failed)));
      if (_closed) {
        // Closed or taken down meanwhile: the earlier answers' rules are
        // still owed.
        await _runRules();
        return;
      }
      setState(() => _saving = false);
      await _close();
    }
  }

  String _title(AppLocalizations l10n) => switch (_question) {
    DebriefQuestion.visibility => l10n.diveDay_debrief_visibility,
    DebriefQuestion.current => l10n.diveDay_debrief_current,
    DebriefQuestion.swell => l10n.diveDay_debrief_swell,
    DebriefQuestion.rating => l10n.diveDay_debrief_rating,
    DebriefQuestion.note => l10n.diveDay_debrief_note,
  };

  /// The scale [dive]'s visibility reads on, or null while its trip's scale
  /// is still being read: a tile must not save the wrong scale's metres.
  ///
  /// The diver's own scales are those of the dive's owner. A dive left open
  /// by one diver can be surfaced after switching to another, and the
  /// active diver's bands would then save the wrong metres on it.
  VisibilityScale? _visibilityScale(Dive dive) {
    final owner = dive.diverId;
    final VisibilityScales scales;
    if (owner == null || owner == ref.watch(currentDiverIdProvider)) {
      scales = ref.watch(settingsProvider.select((s) => s.visibilityScales));
    } else {
      final read = ref.watch(diveOwnerVisibilityScalesProvider(owner));
      if (read.isLoading && !read.hasValue) return null;
      // An owner whose settings cannot be read is rated on the defaults,
      // which are theirs until they choose otherwise.
      scales = read.value ?? const AppSettings().visibilityScales;
    }
    final tripId = dive.tripId ?? dive.trip?.id;
    VisibilityScale? tripScale;
    if (tripId != null) {
      final read = ref.watch(tripScaleResolutionProvider(tripId));
      if (read.isLoading && !read.hasValue) return null;
      tripScale = read.value?.scale;
    }
    return effectiveVisibilityScale(
      diverScales: scales,
      waterType: dive.waterType ?? dive.site?.waterType,
      tripScale: tripScale,
    );
  }

  Widget _questionBody(Dive dive, AppLocalizations l10n, UnitFormatter units) {
    switch (_question) {
      case DebriefQuestion.visibility:
        final scale = _visibilityScale(dive);
        if (scale == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final shown = shownVisibilityBand(dive, scale);
        return DebriefChoiceGrid(
          choices: [
            for (final band in VisibilityBand.values)
              (
                label: visibilityBandName(band, l10n),
                caption: formatVisibilityRange(
                  scale.rangeFor(band),
                  l10n,
                  units,
                ),
                selected: band == shown,
                onTap: () => _answer((d) => withVisibilityBand(d, scale, band)),
              ),
          ],
        );
      case DebriefQuestion.current:
        return DebriefChoiceGrid(
          choices: [
            for (final strength in CurrentStrength.values)
              (
                label: strength.localizedName(l10n),
                caption: null,
                selected: dive.currentStrength == strength,
                onTap: () => _answer((d) => withCurrent(d, strength)),
              ),
          ],
        );
      case DebriefQuestion.swell:
        final unit = units.settings.depthUnit;
        final shown = shownSwellBand(dive, unit);
        return DebriefChoiceGrid(
          choices: [
            for (final band in SwellBand.values)
              (
                label: swellBandName(band, l10n),
                caption: formatSwellRange(band.range, l10n, units),
                selected: band == shown,
                onTap: () => _answer((d) => withSwellBand(d, band, unit)),
              ),
          ],
        );
      case DebriefQuestion.rating:
        return DebriefRating(
          rating: dive.rating == 0 ? null : dive.rating,
          onRate: (stars) => _answer((d) => withRating(d, stars)),
        );
      case DebriefQuestion.note:
        return DebriefNote(
          controller: _note,
          addsToExisting: dive.notes.trim().isNotEmpty,
          onDone: (text) => _answer((d) => withNoteAdded(d, text)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final dive = _dive;
    final navStyle = OutlinedButton.styleFrom(
      minimumSize: const Size(0, _navMinHeight),
    );
    return PopScope(
      // The back gesture leaves the debrief, not the page under it.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: _closed
          ? const SizedBox.shrink()
          : dive == null
          ? const Center(child: CircularProgressIndicator())
          // One scroll view whatever the height, so the note's field keeps
          // its text and focus as the keyboard comes and goes. The question
          // sits at the top; Back and Skip fill what is left and sit at its
          // bottom, in the same place for every question, and scroll with
          // the rest only when the page is too short to hold it all.
          : CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: Spacing.s12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.diveDay_debrief_progress(
                                      _index + 1,
                                      DebriefQuestion.values.length,
                                    ),
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: Spacing.s4),
                                  Text(
                                    _title(l10n),
                                    style: theme.textTheme.headlineSmall,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: l10n.diveDay_debrief_close,
                              icon: const Icon(Icons.close),
                              onPressed: _close,
                            ),
                          ],
                        ),
                        const SizedBox(height: Spacing.s16),
                        AbsorbPointer(
                          absorbing: _saving,
                          // Nor on the next question's tile, drawn where
                          // the one just tapped was.
                          child: DiveDayTapGuard(
                            token: _index,
                            child: _questionBody(dive, l10n, units),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: Spacing.s16,
                      ),
                      // Back and Skip are in the same place for every
                      // question too: the second half of a double tap must
                      // not skip the next one as well, or go back twice and
                      // close the debrief.
                      child: DiveDayTapGuard(
                        token: _index,
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                style: navStyle,
                                onPressed: _saving ? null : _back,
                                child: Text(l10n.diveDay_debrief_back),
                              ),
                            ),
                            const SizedBox(width: Spacing.s12),
                            Expanded(
                              child: OutlinedButton(
                                style: navStyle,
                                onPressed: _saving ? null : _next,
                                child: Text(l10n.diveDay_debrief_skip),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
