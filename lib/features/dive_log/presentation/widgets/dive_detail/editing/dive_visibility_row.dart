import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/effective_visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/utils/visibility_number.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/formatters/visibility_display.dart';
import 'package:submersion/features/dive_log/presentation/providers/visibility_input_mode_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_details_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/visibility_input/visibility_entry.dart';
import 'package:submersion/features/dive_log/presentation/widgets/visibility_input/visibility_input.dart';
import 'package:submersion/features/dive_log/presentation/formatters/visibility_scale_line.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/trip_visibility_scale.dart';
import 'package:submersion/features/trips/presentation/providers/trip_visibility_scale_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/field_text_binding.dart';
import 'package:submersion/shared/widgets/record_editing/record_field_marks.dart';
import 'package:submersion/shared/widgets/record_editing/record_number_row.dart';
import 'package:submersion/shared/widgets/record_editing/reveal_answering.dart';
import 'package:submersion/shared/widgets/record_editing/text_keeping_caret.dart';

/// The visibility input of the Details card: a band or a measured distance,
/// bound to the sitting.
///
/// The sitting holds the visibility as one value ([diveVisibilityField]),
/// and whatever was set last is what is saved. The Range and Precise switch
/// only chooses which input is on show; it sets nothing. That is where this
/// differs from the dive form, in which the input showing at Save decides
/// what is written.
///
/// A distance is typed in the diver's depth unit. A number the row put on
/// show itself stands for the value behind it, so a visibility stored as
/// 12 m and shown as 39 ft is not rewritten by typing 39. Emptying the number means
/// no measurement: a dive stored with a range or a bucket goes back to it.
/// Text that is not a number, a negative one included, never reaches the
/// sitting, and holds the card open until it is fixed.
class DiveVisibilityRow extends ConsumerStatefulWidget {
  const DiveVisibilityRow({super.key, required this.session});

  final EditSession<Dive> session;

  @override
  ConsumerState<DiveVisibilityRow> createState() => _DiveVisibilityRowState();
}

class _DiveVisibilityRowState extends ConsumerState<DiveVisibilityRow>
    with
        RevealAnswering<DiveVisibilityRow>,
        RecordFieldMarks<Dive, DiveVisibilityRow> {
  late UnitFormatter _units = ref.read(unitFormatterProvider);
  late VisibilityInputMode _mode =
      widget.session.valueOf(diveVisibilityField).naturalMode ??
      ref.read(visibilityInputModeProvider);

  /// The text binding, made when the row first needs it. Never made on the
  /// way out: a row that goes before it has built must not start listening
  /// to a sitting that may already have ended.
  FieldTextBinding<Dive, StoredVisibility>? _bound;

  FieldTextBinding<Dive, StoredVisibility> get _binding => _bound ??= _bind();

  /// The distance whose number this row last put on show itself: the one it
  /// opened with, or one that arrived from elsewhere since. Null when that
  /// was no distance, or the diver has only typed.
  double? _onShowMeters;

  @override
  String get markCardId => diveVisibilityField.cardId;

  @override
  String get markFieldId => diveVisibilityField.id;

  FieldTextBinding<Dive, StoredVisibility> _bind() {
    return FieldTextBinding<Dive, StoredVisibility>(
      session: widget.session,
      field: diveVisibilityField,
      format: _show,
      parse: _parse,
      onUnreadableChanged: reportUnreadable,
    );
  }

  /// The text for a value this row is about to put on show.
  String _show(StoredVisibility value) {
    _onShowMeters = value.meters;
    return _format(value);
  }

  /// The measured distance in the diver's unit, or nothing when the dive
  /// has none. At the precision the dive's displays use, so a stored 0.5 m
  /// reopens as "0.5" rather than "1" (issue #5214).
  String _format(StoredVisibility value) {
    final meters = value.meters;
    if (meters == null) return '';
    return _units.visibilityInputText(meters);
  }

  /// The number the row shows for a distance of [meters].
  double? _shownNumber(double meters) =>
      switch (readNumber(_format(StoredVisibility(meters: meters)))) {
        NumberValue(:final value) => value,
        NumberBlank() || NumberInvalid() => null,
      };

  FieldInput<StoredVisibility> _parse(String text) {
    final session = widget.session;
    final current = session.valueOf(diveVisibilityField);
    final stored = StoredVisibility.of(session.stored);
    switch (readNumber(text, allowNegative: false)) {
      case NumberBlank():
        // An empty field while the sitting holds no measurement is no
        // change. Emptying one means no measurement.
        return FieldValue(
          current.meters == null
              ? current
              : visibilityWithNoMeasurement(stored),
        );
      case NumberInvalid():
        return const FieldUnreadable();
      case NumberValue(value: final typed):
        return FieldValue(
          StoredVisibility(
            meters: storedValueOfTyped(
              typed,
              onShow: _onShowMeters,
              stored: stored.meters,
              shownNumber: _shownNumber,
              fromDisplay: _units.depthToMeters,
            ),
          ),
        );
    }
  }

  void _setMode(VisibilityInputMode mode) {
    if (mode == _mode) return;
    // Text that is not a number was never a value, and once its input is
    // off screen there is nothing left to fix: show the sitting's value
    // again, which also withdraws the mark.
    if (_binding.isUnreadable) {
      _binding.controller.replaceTextKeepingCaret(
        _show(widget.session.valueOf(diveVisibilityField)),
      );
    }
    setState(() => _mode = mode);
  }

  /// What the sitting holds that the input on show cannot say: the band a
  /// distance falls in, the range a band stands for, the range or bucket
  /// the dive keeps, or, in Range, a measured distance. No band can show
  /// that last one, and it is what Save will write.
  String? _caption(
    StoredVisibility value,
    VisibilityBand? band,
    VisibilityScale scale,
    UnitFormatter units,
  ) {
    final meters = value.meters;
    if (_mode == VisibilityInputMode.range && meters != null) {
      return formatMeasuredVisibility(meters, scale, context.l10n, units);
    }
    return visibilityEntryCaption(
      mode: _mode,
      preciseMeters: meters,
      band: band,
      preciseTouched: false,
      rangeTouched: false,
      original: value,
      scale: scale,
      l10n: context.l10n,
      units: units,
    );
  }

  @override
  void didUpdateWidget(DiveVisibilityRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session == widget.session) return;
    // Another sitting: its own text, and the input its own value opens in.
    withdrawMark();
    _bound?.dispose();
    _bound = null;
    _mode = widget.session.valueOf(diveVisibilityField).naturalMode ?? _mode;
  }

  @override
  void dispose() {
    _bound?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The unit the number is typed in can change underneath the row.
    ref.listen(unitFormatterProvider, (_, units) {
      _units = units;
      _bound?.resync();
    });
    final units = ref.watch(unitFormatterProvider);
    // For a pick, which can come after this row is gone: a window resized
    // past the two-column breakpoint replaces it under the open sheet, and
    // [ref] goes with it.
    final container = ProviderScope.containerOf(context, listen: false);
    final presets = ref.watch(settingsProvider.select(diverVisibilityPresets));
    final session = widget.session;
    return ListenableBuilder(
      listenable: session,
      // A Consumer, so the trip's scale is watched in a build of its own
      // rather than from this builder callback (issue #2367's trap).
      builder: (context, _) => Consumer(
        builder: (context, ref, _) {
          final (:scale, :fromTrip, :waterType) = _resolveScale(
            session,
            ref.watch,
          );
          final value = session.valueOf(diveVisibilityField);
          final range = value.range;
          // The band whose range the sitting holds. A range stored under
          // another scale matches none, and the row shows it as it is.
          final band = range == null ? null : scale.bandMatching(range);
          return VisibilityInput(
            mode: _mode,
            onModeChanged: _setMode,
            controller: _binding.controller,
            depthSymbol: units.depthSymbol,
            inputValidator: numberValidator(context, allowNegative: false),
            // The binding listens to the controller itself.
            onPreciseChanged: (_) {},
            band: band,
            // On the scale of the moment of the pick, not of this build: the
            // trip's may have been read since.
            onBandChanged: (picked) => session.set(
              diveVisibilityField,
              visibilityForBand(
                picked,
                _resolveScale(session, container.read).scale,
              ),
            ),
            caption: _caption(value, band, scale, units),
            scaleLine: visibilityScaleLine(
              context.l10n,
              fromTrip: fromTrip,
              ownPreset: diverVisibilityPreset(presets, waterType),
            ),
          );
        },
      ),
    );
  }

  /// The scale the sitting's bands read on, and where it comes from. The
  /// trip the sitting holds lends its scale (issue #5543), else the water
  /// type the sitting holds, else its site's (issue #5212).
  static ({
    VisibilityScale scale,
    TripScaleResolution? fromTrip,
    WaterType? waterType,
  })
  _resolveScale(
    EditSession<Dive> session,
    T Function<T>(ProviderListenable<T> provider) read,
  ) {
    final trip = session.valueOf(diveTripField);
    // Until the stored trip and its parent are read, the picked trip's own
    // scale stands in, so a band picked right after picking a trip already
    // saves that trip's metres.
    final resolution = trip == null
        ? null
        : read(tripScaleResolutionProvider(trip.id));
    final fromTrip = (trip == null || resolution == null)
        ? null
        : resolution.hasValue
        ? resolution.value
        : _pickedTripScale(trip);
    final waterType =
        session.valueOf(diveWaterTypeField) ??
        session.valueOf(diveSiteField)?.waterType;
    return (
      scale: effectiveVisibilityScale(
        diverScales: read(settingsProvider.select((s) => s.visibilityScales)),
        waterType: waterType,
        tripScale: fromTrip?.scale,
      ),
      fromTrip: fromTrip,
      waterType: waterType,
    );
  }

  /// The resolution [trip] lends from its own fields, or null: stands in
  /// while [tripScaleResolutionProvider] reads the stored trip.
  static TripScaleResolution? _pickedTripScale(Trip trip) {
    final scale = trip.visibilityScale;
    final preset = trip.visibilityScalePreset;
    if (scale == null || preset == null) return null;
    return (
      scale: scale,
      preset: preset,
      source: VisibilityScaleSource.trip,
      tripName: trip.name,
    );
  }
}
