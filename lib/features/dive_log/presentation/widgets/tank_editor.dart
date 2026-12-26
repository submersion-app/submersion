import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_template_display.dart';
import 'package:submersion/core/constants/gas_templates.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/utils/unit_formatter_settings.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_fill.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_pairing.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_pairing_providers.dart';
import 'package:submersion/features/cylinder_passports/domain/services/passport_resolver.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_passport_providers.dart';
import 'package:submersion/features/cylinder_passports/presentation/utils/scan_cylinder_tag.dart';
import 'package:submersion/features/cylinder_passports/presentation/widgets/passport_scan_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/tank_presets/domain/services/tank_preset_size_match.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/computer_recorded_tank.dart';
import 'package:submersion/features/dive_log/domain/services/logged_tank_mod.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_surface_breathing_field.dart';
import 'package:submersion/features/dive_log/presentation/widgets/computer_mix_note.dart';
import 'package:submersion/features/dive_log/presentation/widgets/own_cylinder_picker_sheet.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_editor_header.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_field_grid.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_mnd_field.dart';
import 'package:submersion/features/dive_log/domain/services/fill_card_rules.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_fill_card_picker.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_preset_dropdown.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_regulator_pickers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_role_option.dart';
import 'package:submersion/features/dive_log/presentation/widgets/twin_set_choice_dialog.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/cylinder_passports/presentation/utils/import_tag_fill.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip_cylinder_state.dart';
import 'package:submersion/features/trips/domain/services/trip_cylinder_tank_link.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_cylinder_display.dart';

part 'tank_editor_hose.dart';

final _log = LoggerService.forClass(TankEditor);

/// Callback when tank data changes
typedef TankChangeCallback = void Function(DiveTank tank);

/// Widget for editing a single tank's configuration
class TankEditor extends ConsumerStatefulWidget {
  final DiveTank tank;
  final int tankNumber;
  final TankChangeCallback onChanged;
  final VoidCallback? onRemove;
  final bool canRemove;

  /// Hide the start/end pressure inputs. Used where the editor describes a
  /// cylinder rather than one dive's use of it, such as the bulk spec update
  /// (#797), which never writes pressures.
  final bool showPressures;

  /// Hide the role picker, letting the preset take the whole row. Used by the
  /// bulk spec update when roles are set per tank position (issue #4412),
  /// where a single template role would read as if it still applied.
  final bool showRole;

  /// Whether a Surface Supply role makes this a hose row (issue #5753);
  /// off for a bulk template, whose size goes to every tank it reaches.
  final bool hoseAware;

  /// Replaces the numbered "Tank N" header with this title and a stacked
  /// icon. Used where the editor is a template written to many tanks, such
  /// as the bulk spec update, where "Tank 1" read as only the first tank
  /// (#3367). Null keeps the number.
  final String? headerTitle;

  /// Called with the diver's own cylinder when its tag is scanned (issue
  /// #2335) or it is picked from "My cylinders" (issue #2599), so the host
  /// can add it to the dive's gear. Awaited, so a failed add is reported
  /// like any other failure. The tank itself never records the link:
  /// `DiveTank.equipmentId` belongs to the transmitter registry. Null hides
  /// the "My cylinders" picker and the cylinders in the preset dropdown
  /// (issue #163), whose point is that gear add.
  final Future<void> Function(EquipmentItem item)? onOwnCylinderUsed;

  /// Called with a tag scan or cylinder pick that has started resolving,
  /// including the [onOwnCylinderUsed] call it may make. A host that saves
  /// (the dive edit page) waits for it, so Save cannot outrun it.
  final void Function(Future<void> scan)? onScanPending;

  /// The day of the dive, for the twin set pairing a picked cylinder was in
  /// then (issue #4242). Null means today.
  final DateTime? diveDate;

  /// The dive's trip cylinders as they stood when the dive started (the
  /// page watches them): when there are any, a picker links this tank to
  /// one of them. Null (no trip) hides the picker.
  final List<TripCylinderState>? tripCylinderStates;

  /// Slots other tanks on this dive already hold: not offered, since two
  /// tanks cannot breathe from one cylinder. Only tanks from this tank's
  /// computer count ([tripCylinderIdsTakenFor]): another computer's tank
  /// may be its copy of the same cylinder (issue #2661).
  final Set<String> takenTripCylinderIds;

  /// The link was preselected as a suggestion, so the picker says so until
  /// the diver changes it or the dive is saved.
  final bool suggested;

  /// The fill cards the diver could have filled this tank from (issue
  /// #6093), with what is left of each; null hides the picker.
  final FillCardChoices? fillCards;

  /// The saved dive this tank belongs to, so a tank its dive computer
  /// recorded can say which mix the computer logged and restore it (issue
  /// #3021). Null while creating a dive, and in bulk edits.
  final String? diveId;

  /// How the dive is breathed, which settles the ppO2 limit a diluent's MOD
  /// is shown at (issue #3752). Open circuit where the editor has no dive.
  final DiveMode diveMode;

  /// Draws the editor on its own card. False where the host already frames
  /// it, such as the outlined `TankRow` of the Cylinders card: a card inside
  /// that outline left a phone too little width (issue #4962).
  final bool framed;

  const TankEditor({
    super.key,
    required this.tank,
    required this.tankNumber,
    required this.onChanged,
    this.onRemove,
    this.canRemove = true,
    this.showPressures = true,
    this.showRole = true,
    this.hoseAware = true,
    this.headerTitle,
    this.onOwnCylinderUsed,
    this.diveDate,
    this.onScanPending,
    this.tripCylinderStates,
    this.takenTripCylinderIds = const {},
    this.suggested = false,
    this.fillCards,
    this.diveId,
    this.diveMode = DiveMode.oc,
    this.framed = true,
  });

  @override
  ConsumerState<TankEditor> createState() => _TankEditorState();
}

class _TankEditorState extends ConsumerState<TankEditor> {
  late TextEditingController _volumeController;
  late TextEditingController _workingPressureController;
  late TextEditingController _startPressureController;
  late TextEditingController _endPressureController;
  late TextEditingController _o2Controller;
  late TextEditingController _heController;
  late TankRole _role;
  late TankMaterial? _material;
  TankPresetEntity? _selectedPreset;

  /// Counts the diver's spec choices: a preset, a cylinder, a scan or a trip
  /// cylinder slot. A cylinder or a scan fills the tank only once its
  /// database work is done, and only if no newer choice came in meanwhile,
  /// which it would otherwise overwrite.
  int _specChoice = 0;

  /// The regulators breathed from this cylinder (v202; more than one from
  /// v312, issue #3375): the first, then the extras. Empty until the diver
  /// picks one or a preset prefills them from the last pairing.
  List<String> _regulatorIds = const [];

  /// The tagged cylinder this tank came from (issue #2650). Set by a scan
  /// or a cylinder pick, cleared by a preset or a trip slot, kept by hand
  /// edits.
  String? _passportId;

  /// Minutes breathed on the surface after the computer stopped (#2930).
  Duration? _surfaceBreathing;

  /// Whether the minutes field shows: only on a breathing cylinder with no
  /// transmitter log, whose end pressure was read off the gauge (#2930), and
  /// whose pressure measures the gas breathed, which an Avelo Hydrotank's
  /// does not (#4657).
  bool get _showsSurfaceBreathing =>
      _role.pressureMeasuresGasUse && !widget.tank.hasPressureSeries;

  /// The partner's passport id when this tank is a twin set (issue #4242).
  String? _twinPassportId;

  /// The last O2/He value each field actually parsed to, tracked separately
  /// from [widget.tank]: `_notifyChange` fires on every keystroke, so a
  /// diver clearing a field to retype it round-trips a blank-default 0.0
  /// through the parent and back into `widget.tank.gasMix` before they
  /// finish typing. Falling back to that value for a following invalid
  /// keystroke would still turn a mistyped trimix into air; falling back to
  /// these instead means the fallback is always something the diver
  /// actually typed, not a transient intermediate state (#1900 review).
  late double _lastValidO2;
  late double _lastValidHe;

  /// The last mix the O2/He fields described that can be a gas (issue
  /// #4714), which [_currentGasMix] reports while they describe one that
  /// cannot, such as a typed 1000% O2. Kept apart from [_lastValidO2] and
  /// [_lastValidHe], which are remembered field by field and so can pair up
  /// into a mix no gas can have. Null until there is one: a cylinder stored
  /// impossible has nothing to fall back to.
  GasMix? _lastPossibleMix;

  /// The spec and pressure fields' last readable values, in display units,
  /// for the same reason as [_lastValidO2]: a mistype reports what the diver
  /// last typed, never null, while the field shows its error.
  late LiveNumber _volume;
  late LiveNumber _workingPressure;
  late LiveNumber _startPressure;
  late LiveNumber _endPressure;

  /// Each number field as it was first filled from the tank: the text it
  /// showed and the stored value behind it. A field that still reads so
  /// keeps that value exactly. Its text is rounded (a transmitter's 206.84
  /// bar shows as 207), and writing the rounding back would change a value
  /// the diver never touched, which the dive page's Save then marks as set
  /// by hand (issue #5057).
  late ({String text, double? value}) _shownVolume;
  late ({String text, double? value}) _shownWorkingPressure;
  late ({String text, double? value}) _shownStartPressure;
  late ({String text, double? value}) _shownEndPressure;

  @override
  void initState() {
    super.initState();
    _initializeControllers();
  }

  void _initializeControllers() {
    final settings = ref.read(settingsProvider);
    final units = UnitFormatter(settings);

    // For tank volume: imperial uses gas capacity (cuft), metric uses water volume (liters).
    // When working pressure is missing, cuft conversion is impossible — fall
    // back to showing the raw liters value with an "L" suffix.
    String volumeText = '';
    if (widget.tank.volume != null) {
      if (settings.volumeUnit == VolumeUnit.cubicFeet &&
          widget.tank.workingPressure != null) {
        // Use manufacturer's rated cuft if this matches a known preset,
        // otherwise fall back to ideal gas calculation
        final match = TankPresets.matchBySpecs(
          widget.tank.volume!,
          widget.tank.workingPressure!,
        );
        final cuft =
            match?.ratedCapacityCuft ??
            (widget.tank.volume! * widget.tank.workingPressure!) / 28.3168;
        volumeText = formatRoundedForInput(cuft, 1);
      } else {
        volumeText = formatRoundedForInput(
          widget.tank.volume!,
          UnitFormatter.tankVolumeLiterDecimals(widget.tank.volume!),
        );
      }
    }

    _volumeController = TextEditingController(text: volumeText);
    _workingPressureController = TextEditingController(
      text: widget.tank.workingPressure != null
          ? formatRoundedForInput(
              units.convertPressure(widget.tank.workingPressure!),
              0,
            )
          : '',
    );
    _startPressureController = TextEditingController(
      text: widget.tank.startPressure != null
          ? formatRoundedForInput(
              units.convertPressure(widget.tank.startPressure!),
              0,
            )
          : '',
    );
    _endPressureController = TextEditingController(
      text: widget.tank.endPressure != null
          ? formatRoundedForInput(
              units.convertPressure(widget.tank.endPressure!),
              0,
            )
          : '',
    );
    _o2Controller = TextEditingController(
      text: formatDecimalForInput(widget.tank.gasMix.o2),
    );
    _heController = TextEditingController(
      text: formatDecimalForInput(widget.tank.gasMix.he),
    );
    _lastValidO2 = widget.tank.gasMix.o2;
    _lastValidHe = widget.tank.gasMix.he;
    // Reset on every read, not only set: a re-read for another tank stored
    // impossible must not fall back to the previous tank's mix.
    _lastPossibleMix = widget.tank.gasMix.isPossible
        ? widget.tank.gasMix
        : null;
    _volume = LiveNumber(null)..resolve(_volumeController.text);
    _workingPressure = LiveNumber(null)
      ..resolve(_workingPressureController.text);
    _startPressure = LiveNumber(null)..resolve(_startPressureController.text);
    _endPressure = LiveNumber(null)..resolve(_endPressureController.text);
    _shownVolume = (text: _volumeController.text, value: widget.tank.volume);
    _shownWorkingPressure = (
      text: _workingPressureController.text,
      value: widget.tank.workingPressure,
    );
    _shownStartPressure = (
      text: _startPressureController.text,
      value: widget.tank.startPressure,
    );
    _shownEndPressure = (
      text: _endPressureController.text,
      value: widget.tank.endPressure,
    );
    _role = widget.tank.role;
    _material = widget.tank.material;
    _regulatorIds = widget.tank.regulatorIds;
    _passportId = widget.tank.passportId;
    _surfaceBreathing = widget.tank.surfaceBreathingDuration;
    _twinPassportId = widget.tank.twinPassportId;
    // Initialize selected preset from tank's presetName: a built-in one,
    // else the diver's own preset of that name and the tank's size, if the
    // presets are loaded (build resolves it once they arrive).
    // Reset on every read, not only set: a re-read after a fill from a
    // slot with no preset must not keep the old preset, or the next
    // keystroke would write it (and in cuft its volume) back.
    _leftStoredPreset = false;
    final builtIn = widget.tank.presetName == null
        ? null
        : TankPresets.byName(widget.tank.presetName!);
    _selectedPreset = builtIn == null
        ? _ownPresetOf(ref.read(tankPresetsProvider).value)
        : TankPresetEntity.fromBuiltIn(builtIn);
  }

  /// Whether the diver moved off the preset the tank was read with: typed a
  /// new size, chose no preset, or took a size from a cylinder or tag. Until
  /// then the tank keeps naming its preset even while [_selectedPreset] is
  /// unresolved (the diver's own presets still loading, or one resized
  /// since), and a preset that loads later may still claim the fields.
  bool _leftStoredPreset = false;

  /// The diver's own preset [widget.tank] names, when it is still that
  /// preset's size. It resolves like a built-in one (issue #800): its exact
  /// litres stand behind a cuft field, and Save as preset keeps its rating.
  TankPresetEntity? _ownPresetOf(List<TankPresetEntity>? presets) =>
      ownPresetFor(
        widget.tank.presetName,
        widget.tank.volume,
        widget.tank.workingPressure,
        presets,
      );

  @override
  void didUpdateWidget(TankEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new tank, or a link set by the page (a suggestion, the log-dive
    // shortcut, a trip change) that also filled the fields: re-read them,
    // or the next keystroke would write the old text back over the fill.
    if (oldWidget.tank.id != widget.tank.id ||
        oldWidget.tank.tripCylinderId != widget.tank.tripCylinderId) {
      _disposeControllers();
      _initializeControllers();
    }
  }

  void _disposeControllers() {
    _volumeController.dispose();
    _workingPressureController.dispose();
    _startPressureController.dispose();
    _endPressureController.dispose();
    _o2Controller.dispose();
    _heController.dispose();
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  /// Compute the volume suffix based on current state: "cuft" only when
  /// imperial mode AND working pressure is available, otherwise "L".
  String _effectiveVolumeSuffix(UnitFormatter units) {
    final settings = ref.read(settingsProvider);
    final wp = _workingPressure.resolve(_workingPressureController.text);
    if (settings.volumeUnit == VolumeUnit.cubicFeet && wp != null && wp > 0) {
      return units.volumeSymbol;
    }
    return 'L';
  }

  /// Current volume (liters) and working pressure (bar) parsed from the
  /// controllers and converted from the user's units to metric. Shared by
  /// [_notifyChange] and [_saveAsPreset] so both agree on the conversion.
  ({double? volumeLiters, double? workingPressureBar}) _metricSpecs() {
    final settings = ref.read(settingsProvider);
    final units = UnitFormatter(settings);
    // Blank is "not set", as before.
    final volumeDisplay = _volume.resolve(_volumeController.text);
    final workingPressureDisplay = _workingPressure.resolve(
      _workingPressureController.text,
    );
    // Convert working pressure to bar first (needed for cuft->liters).
    final workingPressureUnchanged =
        _workingPressureController.text == _shownWorkingPressure.text;
    final workingPressureBar = workingPressureUnchanged
        ? _shownWorkingPressure.value
        : workingPressureDisplay != null
        ? units.pressureToBar(workingPressureDisplay)
        : null;
    // Tank volume: convert cuft (gas capacity) back to liters (water volume).
    double? volumeLiters;
    if (volumeDisplay != null) {
      if (settings.volumeUnit == VolumeUnit.cubicFeet) {
        if (_selectedPreset != null) {
          // Use the preset's authoritative water volume -- the rated cuft
          // can't be accurately reverse-converted via ideal gas law because
          // it includes compressibility and other manufacturer factors.
          volumeLiters = _selectedPreset!.volumeLiters;
        } else if (workingPressureBar != null && workingPressureBar > 0) {
          volumeLiters = (volumeDisplay * 28.3168) / workingPressureBar;
        } else {
          // Without a working pressure the field is in liters (see
          // _effectiveVolumeSuffix and _initializeControllers).
          volumeLiters = volumeDisplay;
        }
      } else {
        // Metric: value is already in liters.
        volumeLiters = volumeDisplay;
      }
    }
    // A size still reading as it was shown is the stored one: in cubic feet
    // only while its working pressure is too, since the litres follow it.
    if (_volumeController.text == _shownVolume.text &&
        (settings.volumeUnit != VolumeUnit.cubicFeet ||
            workingPressureUnchanged)) {
      volumeLiters = _shownVolume.value;
    }
    return (volumeLiters: volumeLiters, workingPressureBar: workingPressureBar);
  }

  /// Saves the tank's current specs (volume, working pressure, material) as a
  /// reusable custom preset, then selects it.
  Future<void> _saveAsPreset() async {
    final specs = _metricSpecs();
    final volumeLiters = specs.volumeLiters;
    final workingPressureBar = specs.workingPressureBar;
    if (volumeLiters == null ||
        volumeLiters <= 0 ||
        workingPressureBar == null ||
        workingPressureBar <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.diveLog_tank_saveAsPreset_needSpecs),
        ),
      );
      return;
    }

    final displayName = (await _promptPresetName())?.trim();
    if (displayName == null || displayName.isEmpty) return;

    final preset = TankPresetEntity.create(
      id: const Uuid().v4(),
      name: TankPresetEntity.generateSlug(displayName),
      displayName: displayName,
      volumeLiters: volumeLiters,
      workingPressureBar: workingPressureBar,
      material: _material ?? TankMaterial.aluminum,
      // Still on a preset, the fields show its specs (an edit clears it), so
      // its maker's rating holds for the copy (issue #800).
      ratedCapacityCuft: _selectedPreset?.ratedCapacityCuft,
    );
    try {
      final saved = await ref
          .read(tankPresetListNotifierProvider.notifier)
          .addPreset(preset);
      if (!mounted) return;
      setState(() => _selectedPreset = saved);
      _notifyChange();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.diveLog_tank_saveAsPreset_saved(saved.displayName),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.tankPresets_edit_errorSaving(e.toString()),
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<String?> _promptPresetName() => showDialog<String>(
    context: context,
    builder: (_) => _PresetNameDialog(initialName: widget.tank.name),
  );

  /// The gas mix implied by the O2/He fields right now.
  ///
  /// Blank text means "not set" and defaults to air, same as before. Text
  /// that fails to parse (a diver typing "." where the locale expects ",",
  /// say) is NOT the same as blank: falling back to the same 21/0 default
  /// would silently turn a mistyped trimix into air. Falling back to
  /// [_lastValidO2]/[_lastValidHe] instead means a typo shows the
  /// validator's error without corrupting the stored gas the moment it
  /// fires (#1900) -- deliberately NOT `widget.tank.gasMix`, which
  /// `_notifyChange` overwrites on every keystroke including a blank
  /// intermediate one, so clearing a field to retype it would otherwise
  /// round-trip a stale 0.0 back in as the "last known good" value.
  ///
  /// A mix no gas can have, such as a typed 1000% O2, reports the last one
  /// that could instead, for the same reason: the field's error says why,
  /// and a gas the diver had is not replaced by one the dive cannot have
  /// (issue #4714). A cylinder stored impossible has no such mix, so there
  /// the typed one is reported and each edit lands.
  GasMix _currentGasMix() {
    final typed = _typedGasMix();
    return typed.isPossible ? typed : (_lastPossibleMix ?? typed);
  }

  /// The mix the O2/He fields spell out, possible or not.
  GasMix _typedGasMix() {
    final o2Text = _o2Controller.text;
    final heText = _heController.text;
    final o2 = switch (readNumber(o2Text)) {
      NumberValue(:final value) => value,
      NumberBlank() => 21.0,
      NumberInvalid() => _lastValidO2,
    };
    final he = switch (readNumber(heText)) {
      NumberValue(:final value) => value,
      NumberBlank() => 0.0,
      NumberInvalid() => _lastValidHe,
    };
    return GasMix(o2: o2, he: he);
  }

  /// The tank as the fields describe it now.
  DiveTank _currentTank() {
    final settings = ref.read(settingsProvider);
    final units = UnitFormatter(settings);
    final specs = _metricSpecs();

    final startPressureDisplay = _startPressure.resolve(
      _startPressureController.text,
    );
    final endPressureDisplay = _endPressure.resolve(
      _endPressureController.text,
    );
    if (_isHose) return _hoseTank();

    return DiveTank(
      id: widget.tank.id,
      name: widget.tank.name,
      volume: specs.volumeLiters,
      workingPressure: specs.workingPressureBar,
      startPressure: _startPressureController.text == _shownStartPressure.text
          ? _shownStartPressure.value
          : startPressureDisplay != null
          ? units.pressureToBar(startPressureDisplay)
          : null,
      endPressure: _endPressureController.text == _shownEndPressure.text
          ? _shownEndPressure.value
          : endPressureDisplay != null
          ? units.pressureToBar(endPressureDisplay)
          : null,
      gasMix: _currentGasMix(),
      role: _role,
      // A role the diver picks here is theirs; one left alone keeps the
      // computer's source (issue #2595).
      roleSource: _role == widget.tank.role ? widget.tank.roleSource : null,
      material: _material,
      order: widget.tank.order,
      presetName:
          _selectedPreset?.name ??
          (_leftStoredPreset ? null : widget.tank.presetName),
      // Preserve source-computer attribution and transmitter identity
      // through edits; only consolidation/unlink flows may change them.
      computerId: widget.tank.computerId,
      transmitterSerial: widget.tank.transmitterSerial,
      // Computer-owned like the two above: which download and parsed tank
      // the row came from, so the computer-recorded mix note keeps reading
      // the right one after an edit (issue #3021).
      sourceId: widget.tank.sourceId,
      sourceTankIndex: widget.tank.sourceTankIndex,
      sharedComputerIds: widget.tank.sharedComputerIds,
      // Only the trip cylinder picker changes the link; every other edit
      // carries it, or updateDive would wipe it on the next save.
      tripCylinderId: widget.tank.tripCylinderId,
      // The fill card picker's alone, carried for the same reason.
      fillCardId: widget.tank.fillCardId,
      fillCardFills: widget.tank.fillCardFills,
      // Only a cylinder choice changes it; a hand edit is the same metal.
      passportId: _passportId,
      twinPassportId: _twinPassportId,
      // Import-owned (issue #1496): carried so the edited tank still
      // reports what the source log recorded.
      usageDuration: widget.tank.usageDuration,
      // Only a cylinder that shows the field keeps it.
      surfaceBreathingDuration: _showsSurfaceBreathing
          ? _surfaceBreathing
          : null,
      hasPressureSeries: widget.tank.hasPressureSeries,
    ).withRegulators(_regulatorIds);
  }

  void _notifyChange({bool dropTripLink = false}) {
    final typed = _typedGasMix();
    if (typed.isPossible) _lastPossibleMix = typed;
    final tank = _currentTank();
    widget.onChanged(
      dropTripLink ? tank.copyWith(clearTripCylinderId: true) : tank,
    );
  }

  @override
  Widget build(BuildContext context) {
    final units = ref.watch(unitFormatterProvider);
    // The diver's own presets load after the first frame: resolve the
    // tank's preset then, unless the size was edited in the meantime.
    ref.listen(tankPresetsProvider, (_, next) {
      if (_selectedPreset != null || _leftStoredPreset) return;
      final own = _ownPresetOf(next.value);
      if (own != null) setState(() => _selectedPreset = own);
    });

    final gasMix = _currentGasMix();

    final content = Padding(
      padding: widget.framed
          ? const EdgeInsets.all(16)
          : const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with tank number, gas name, and remove button
          _buildHeader(gasMix),
          const SizedBox(height: 16),

          // Tank preset and role
          _buildPresetAndRoleRow(units),
          const SizedBox(height: 16),

          // Size and its preset save: a cylinder's, never a hose's (#5753).
          if (!_isHose) ...[
            _buildTankSpecsRow(units),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _saveAsPreset,
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: Text(context.l10n.diveLog_tank_saveAsPreset),
              ),
            ),
          ],
          const SizedBox(height: 12),

          // Regulator breathed from this cylinder (v202), so high-O2
          // contact reaches the regulator's service clocks.
          if (widget.tripCylinderStates case final states? when !_isHose)
            _buildTripCylinderPicker(states),
          if (widget.fillCards case final choices?)
            TankFillCardPicker(
              tank: widget.tank,
              choices: choices,
              diveDate: widget.diveDate ?? DateTime.now(),
              units: units,
              onChanged: (card, fills) => widget.onChanged(
                card == null
                    ? _currentTank().copyWith(clearFillCard: true)
                    : _currentTank().copyWith(
                        fillCardId: card,
                        fillCardFills: fills,
                      ),
              ),
            ),
          TankRegulatorPickers(
            regulatorIds: _regulatorIds,
            onChanged: (ids) {
              setState(() => _regulatorIds = ids);
              _notifyChange();
            },
          ),
          const SizedBox(height: 12),

          // Gas mix with templates
          _buildGasMixSection(),

          // MND input for trimix planning
          if (gasMix.he > 0) ...[
            const SizedBox(height: 8),
            // One column of the O2 / He / N2 row above.
            TankFieldGrid(
              slots: 3,
              spacing: 16,
              children: [
                TankMndField(
                  gas: gasMix,
                  units: units,
                  onHeChanged: _setHeFromMnd,
                ),
              ],
            ),
          ],

          if (widget.showPressures && !_isHose) ...[
            const SizedBox(height: 16),

            // Start/end pressure
            _buildPressureRow(units),

            // Breathed after the computer stopped logging (issue #2930); a
            // suit inflation bottle is not breathed, and a transmitter's
            // last reading holds none of that gas.
            if (_showsSurfaceBreathing) ...[
              const SizedBox(height: 12),
              TankSurfaceBreathingField(
                value: _surfaceBreathing,
                onChanged: (value) {
                  _surfaceBreathing = value;
                  _notifyChange();
                },
              ),
            ],
          ],

          // MOD display: a suit inflation bottle is not breathed, so it
          // has no MOD (issue #4243).
          if (_role.isBreathingGas)
            _buildModInfo(gasMix, units, units.settings),
        ],
      ),
    );
    return widget.framed ? Card(child: content) : content;
  }

  Widget _buildHeader(GasMix gasMix) {
    final onContainer = Theme.of(context).colorScheme.onPrimaryContainer;
    final headerTitle = widget.headerTitle;
    final onRemove = widget.onRemove;
    return TankEditorHeader(
      leading: CircleAvatar(
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
        child: headerTitle != null
            ? Icon(Icons.layers_outlined, color: onContainer)
            : Text(
                '${widget.tankNumber}',
                style: TextStyle(
                  color: onContainer,
                  fontWeight: FontWeight.bold,
                ),
              ),
      ),
      title: headerTitle ?? _numberOrRoleTitle,
      subtitle: gasMix.localizedName(context.l10n),
      actions: [
        // The bridge from the diver's gear to this tank (issue #2599): only
        // offered where the host records the cylinder as dive gear too.
        // Retired and sold cylinders count too: the picker offers them on
        // request, for a dive that used one (#3210).
        if (!_isHose &&
            widget.onOwnCylinderUsed != null &&
            (_ownCylinders().isNotEmpty || _leftKitCylinders().isNotEmpty))
          TankHeaderAction(
            key: const Key('tank-from-own-cylinder'),
            icon: Icons.inventory_2_outlined,
            label: context.l10n.diveLog_tank_fromOwnCylinder,
            onPressed: _pickOwnCylinder,
          ),
        if (!_isHose)
          TankHeaderAction(
            key: const Key('tank-scan-tag'),
            icon: Icons.qr_code_scanner,
            label: context.l10n.passport_scan_title,
            onPressed: _scanCylinder,
          ),
        if (widget.canRemove && onRemove != null)
          TankHeaderAction(
            key: const Key('tank-remove'),
            icon: Icons.delete_outline,
            label: context.l10n.diveLog_tank_tooltip_remove,
            onPressed: onRemove,
            destructive: true,
          ),
      ],
    );
  }

  Widget _buildPresetAndRoleRow(UnitFormatter units) {
    return TankFieldGrid(
      spacing: 16,
      children: [
        if (!_isHose)
          TankPresetDropdown(
            key: const Key('tank-preset-dropdown'),
            presetName: _selectedPreset?.name ?? widget.tank.presetName,
            // Like the "My cylinders" button, only where the host records
            // the cylinder as dive gear too.
            cylinders: widget.onOwnCylinderUsed == null
                ? const []
                : cylindersWithSpec(_ownCylinders()),
            onPresetChanged: (preset) {
              if (preset != null) {
                _applyPreset(preset);
              } else {
                _specChoice++;
                _leftStoredPreset = true;
                setState(() {
                  _selectedPreset = null;
                  _nameCylinders(null);
                });
                _notifyChange();
              }
            },
            onCylinderChosen: _chooseOwnCylinder,
          ),
        if (widget.showRole) _buildRoleDropdown(),
      ],
    );
  }

  Widget _buildRoleDropdown() {
    return DropdownButtonFormField<TankRole>(
      // Keyed by the role, so a role set by a twin set pick (issue
      // #4242) shows; initialValue is read once per field.
      key: ValueKey('tank-role-${_role.name}'),
      initialValue: _role,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: context.l10n.diveLog_tank_label_role,
        isDense: true,
      ),
      items: TankRole.values
          .map(
            (role) => DropdownMenuItem(
              value: role,
              child: TankRoleOption(role: role),
            ),
          )
          .toList(),
      onChanged: (value) {
        if (value != null) {
          final dropTripLink = _regainsTakenSlot(_role, value);
          setState(() {
            _role = value;
            // A CCR oxygen supply cylinder feeds pure O2 into the loop
            // by definition, so there's nothing to analyze -- default
            // it instead of making the diver enter 100% by hand (#726).
            if (value == TankRole.oxygenSupply) {
              _lastValidO2 = 100.0;
              _lastValidHe = 0.0;
              _o2Controller.text = formatDecimalForInput(_lastValidO2);
              _heController.text = formatDecimalForInput(_lastValidHe);
            }
          });
          _notifyChange(dropTripLink: dropTripLink);
        }
      },
    );
  }

  Widget _buildTripCylinderPicker(List<TripCylinderState> all) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final linked = widget.tank.tripCylinderId;
    // Slots other tanks hold are left out; this tank's own link always
    // stays in the list.
    final states = [
      for (final s in all)
        if (s.cylinder.id == linked ||
            !widget.takenTripCylinderIds.contains(s.cylinder.id))
          s,
    ];
    final known = states.any((s) => s.cylinder.id == linked);
    // A link to a slot the list no longer has (deleted, or not on this
    // trip) stays visible as such, so the diver sees it will not be kept.
    final missing = linked != null && !known;
    if (states.isEmpty && !missing) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String?>(
        key: const Key('tank-trip-cylinder-picker'),
        initialValue: linked,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: l10n.diveLog_tank_tripCylinderLabel,
          helperText: widget.suggested && known
              ? l10n.diveLog_tank_tripCylinderSuggested
              : null,
          isDense: true,
        ),
        items: [
          DropdownMenuItem<String?>(
            value: null,
            child: Text(l10n.diveLog_tank_tripCylinderNone),
          ),
          if (missing)
            DropdownMenuItem<String?>(
              value: linked,
              child: Text(l10n.diveLog_tank_tripCylinderMissing),
            ),
          for (final s in states)
            DropdownMenuItem<String?>(
              value: s.cylinder.id,
              child: Text(
                tripCylinderPickerLabel(l10n, units, s),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (id) => _pickTripCylinder(states, id),
      ),
    );
  }

  /// Links the tank to the slot [id] and fills it from that slot (decided
  /// 2026-09-28), or clears only the link for None. The page's new tank
  /// comes back through didUpdateWidget, which re-reads the fields.
  void _pickTripCylinder(List<TripCylinderState> states, String? id) {
    // The dropdown reports the current item again when it is re-picked;
    // refilling from the slot would overwrite the fields behind the
    // diver's back (on an existing dive, from a state that includes it).
    if (id == widget.tank.tripCylinderId) return;
    // A slot fills the spec too: a newer choice than a cylinder or scan
    // still resolving.
    _specChoice++;
    final current = _currentTank();
    final slot = states.where((s) => s.cylinder.id == id).firstOrNull;
    widget.onChanged(
      slot == null
          // None only unlinks the slot, keeping any tagged cylinder; a slot
          // replaces it (issue #2650).
          ? current.copyWith(clearTripCylinderId: true)
          : tankFromTripCylinder(current, slot),
    );
  }

  Widget _buildTankSpecsRow(UnitFormatter units) {
    return TankFieldGrid(
      children: [
        // Volume
        NumberField(
          controller: _volumeController,
          decoration: InputDecoration(
            labelText: context.l10n.diveLog_tank_label_volume,
            suffixText: _effectiveVolumeSuffix(units),
            isDense: true,
          ),
          onChanged: (_) {
            _clearPreset();
            _notifyChange();
          },
        ),
        // Material
        DropdownButtonFormField<TankMaterial?>(
          key: ValueKey(_material?.name),
          initialValue: _material,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: context.l10n.diveLog_tank_label_material,
            isDense: true,
          ),
          items: [
            DropdownMenuItem<TankMaterial?>(
              value: null,
              child: Text(context.l10n.diveLog_edit_notSpecified),
            ),
            ...TankMaterial.values.map(
              (mat) => DropdownMenuItem(
                value: mat,
                child: Text(mat.localizedName(context.l10n)),
              ),
            ),
          ],
          onChanged: (value) {
            setState(() => _material = value);
            _clearPreset();
            _notifyChange();
          },
        ),
        // Working pressure
        NumberField(
          controller: _workingPressureController,
          decoration: InputDecoration(
            labelText: context.l10n.diveLog_tank_label_workingPressure,
            suffixText: units.pressureSymbol,
            isDense: true,
          ),
          onChanged: (_) {
            _clearPreset();
            _notifyChange();
          },
        ),
      ],
    );
  }

  Widget _buildGasMixSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.diveLog_tank_section_gasMix,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        // Gas template chips
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ...GasTemplates.recreational.map(_buildGasChip),
            ...GasTemplates.deco.map(_buildGasChip),
            ...GasTemplates.technical.take(2).map(_buildGasChip),
          ],
        ),
        const SizedBox(height: 12),
        // Manual gas entry
        TankFieldGrid(
          spacing: 16,
          children: [
            TextFormField(
              controller: _o2Controller,
              decoration: InputDecoration(
                labelText: context.l10n.diveLog_tank_label_o2,
                suffixText: '%',
                isDense: true,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: _validateGasPercent,
              onChanged: (value) {
                if (readNumber(value) case NumberValue(:final value)) {
                  _lastValidO2 = value;
                }
                setState(() {});
                _notifyChange();
              },
            ),
            TextFormField(
              controller: _heController,
              decoration: InputDecoration(
                labelText: context.l10n.diveLog_tank_label_he,
                suffixText: '%',
                isDense: true,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: _validateGasPercent,
              onChanged: (value) {
                if (readNumber(value) case NumberValue(:final value)) {
                  _lastValidHe = value;
                }
                setState(() {});
                _notifyChange();
              },
            ),
            // N2 display (computed)
            InputDecorator(
              decoration: InputDecoration(
                labelText: context.l10n.diveLog_tank_label_n2,
                suffixText: '%',
                isDense: true,
              ),
              child: Text(_currentGasMix().n2.toStringAsFixed(0)),
            ),
          ],
        ),
        ComputerMixNote(
          diveId: widget.diveId,
          tank: widget.tank,
          currentMix: _currentGasMix(),
          onRestore: _setGasMix,
        ),
      ],
    );
  }

  /// Empty is "not set" (fine, `_currentGasMix` defaults it); anything else
  /// must parse (#1900) -- a mistyped percentage otherwise silently becomes
  /// whatever the tank's last saved mix was, with no sign anything was wrong.
  /// A readable share, and with the other field a mix that can be a gas.
  String? _validateGasPercent(String? value) => numberValidator(
    context,
    check: (_) => _typedGasMix().isPossible
        ? null
        : context.l10n.diveLog_tank_error_impossibleMix,
  )(value);

  Widget _buildGasChip(GasTemplate template) {
    final currentMix = _currentGasMix();
    final isSelected =
        currentMix.o2 == template.o2 && currentMix.he == template.he;

    return FilterChip(
      label: Text(template.localizedDisplayName(context.l10n)),
      selected: isSelected,
      onSelected: (_) => _applyGasTemplate(template),
    );
  }

  Widget _buildPressureRow(UnitFormatter units) {
    return TankFieldGrid(
      spacing: 16,
      children: [
        NumberField(
          controller: _startPressureController,
          decoration: InputDecoration(
            labelText: context.l10n.diveLog_tank_label_startPressure,
            suffixText: units.pressureSymbol,
            isDense: true,
          ),
          onChanged: (_) => _notifyChange(),
        ),
        NumberField(
          controller: _endPressureController,
          decoration: InputDecoration(
            labelText: context.l10n.diveLog_tank_label_endPressure,
            suffixText: units.pressureSymbol,
            isDense: true,
          ),
          onChanged: (_) => _notifyChange(),
        ),
      ],
    );
  }

  /// Puts the He an MND worked out in the He field and reports the tank.
  void _setHeFromMnd(double he) {
    setState(() {
      _lastValidHe = he;
      _heController.text = formatDecimalForInput(he);
    });
    _notifyChange();
  }

  Widget _buildModInfo(
    GasMix gasMix,
    UnitFormatter units,
    UnitFormatterSettings settings,
  ) {
    // The limit the role picked above calls for on this dive (issue #3752).
    final modPpO2 = modLimitPpO2(
      loggedTankModLimit(_role, gasMix, widget.diveMode),
      bottomPpO2: settings.ppO2MaxWorking,
      decoPpO2: settings.ppO2MaxDeco,
      diluentPpO2: settings.ccrDiluentModPpO2,
    );
    final modDepth = units.formatDepthFloor(
      gasMix.mod(ppO2: modPpO2),
      decimals: 0,
    );
    final mndValue = gasMix.mnd(
      endLimit: settings.endLimit,
      o2Narcotic: settings.o2Narcotic,
    );
    final mndDepth = mndValue.isFinite
        ? units.formatDepthFloor(mndValue, decimals: 0)
        : '--';

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Icon(
              Icons.warning_amber,
              size: 16,
              color: Theme.of(context).colorScheme.tertiary,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Semantics(
              label:
                  'Maximum operating depth: $modDepth. '
                  'Maximum narcotic depth: $mndDepth',
              child: Text(
                context.l10n.diveLog_tank_modMndInfo(
                  modDepth,
                  formatFixedForDisplay(modPpO2, 1),
                  mndDepth,
                ),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.tertiary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Prefill the regulators from the last dive that paired any with this
  /// preset, but never overwrite a choice already made on this tank. Only
  /// the active diver's dives: another diver's regulator was not theirs.
  /// Dropped once a newer spec choice than this preset came in while it
  /// loaded: a lookup for a preset the diver has since left must not land
  /// on the tank they picked after it. Skipped when the diver has turned
  /// the suggestion off (issue #5569): they fill the field in themselves.
  void _prefillRegulatorFor(String presetName) {
    if (_regulatorIds.isNotEmpty) return;
    if (!ref.read(settingsProvider).suggestRegulatorFromLastDive) return;
    final choice = _specChoice;
    // A convenience, not a requirement: a host without a database (widget
    // tests, previews) must not break preset selection.
    Future<List<String>> lookup;
    try {
      final repository = ref.read(equipmentRepositoryProvider);
      lookup = ref
          .read(validatedCurrentDiverIdProvider.future)
          .then(
            (diverId) => repository.getLastRegulatorsForPreset(
              presetName,
              diverId: diverId,
            ),
          );
    } catch (_) {
      return;
    }
    lookup
        .then((regs) {
          if (!mounted || choice != _specChoice) return;
          if (regs.isEmpty || _regulatorIds.isNotEmpty) return;
          setState(() => _regulatorIds = regs);
          _notifyChange();
        })
        .catchError((Object _) {});
  }

  List<EquipmentItem> _ownCylinders() => ownCylinders(
    ref.watch(activeEquipmentProvider).value ?? const <EquipmentItem>[],
  );

  List<EquipmentItem> _leftKitCylinders() => ownCylinders(
    ref.watch(leftKitEquipmentProvider).value ?? const <EquipmentItem>[],
  );

  Future<void> _pickOwnCylinder() async {
    final item = await showOwnCylinderPicker(context);
    if (item == null || !mounted) return;
    await _chooseOwnCylinder(item);
  }

  /// Fills the tank from [item], picked from "My cylinders" or chosen in the
  /// preset dropdown (issue #163).
  Future<void> _chooseOwnCylinder(EquipmentItem item) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final choice = ++_specChoice;
    // Like a scan, the cylinder reaches the dive's gear through database
    // work Save must wait for.
    final use = _fillFromOwnCylinder(item, choice, messenger, l10n);
    widget.onScanPending?.call(use);
    await use;
  }

  /// Fills the tank from a picked [item], unless a newer spec choice than
  /// [choice] came in while its fills loaded: then the diver changed their
  /// mind, and the cylinder neither fills the tank nor joins the gear. Never
  /// throws: a failure is logged and reported.
  Future<void> _fillFromOwnCylinder(
    EquipmentItem item,
    int choice,
    ScaffoldMessengerState messenger,
    AppLocalizations l10n,
  ) async {
    try {
      final fills = await ref.read(fillsForEquipmentProvider(item.id).future);
      // Already resolved for the fills above.
      final passportId = await ref.read(passportIdProvider(item.id).future);
      if (!mounted || choice != _specChoice) return;
      await _useOwnCylinder(item, fills, passportId, choice, messenger, l10n);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to fill a tank from an own cylinder',
        error: e,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.diveLog_tank_ownCylinderFailed)),
      );
    }
  }

  Future<void> _scanCylinder() async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final text = await ref.read(passportScanLauncherProvider)(context);
    if (text == null || !mounted) return;
    final choice = ++_specChoice;
    // From here the scan is database work the host may need to wait for:
    // Save must not run before the scanned cylinder reaches the dive.
    final scan = _fillFromTag(text, choice, messenger, l10n);
    widget.onScanPending?.call(scan);
    await scan;
  }

  /// Resolves a scanned [text] and fills the tank from it, unless a newer
  /// spec choice than [choice] came in while it resolved: then the tag
  /// neither fills the tank nor adds its cylinder to the gear. A fill the
  /// tag carries is still recorded, since it is the cylinder's history, not
  /// a choice about this tank. Never throws: a failure is logged and
  /// reported with a snack bar.
  Future<void> _fillFromTag(
    String text,
    int choice,
    ScaffoldMessengerState messenger,
    AppLocalizations l10n,
  ) async {
    try {
      final resolution = await resolveScannedTag(ref, text);
      // The tank card closed while the tag was looked up: fill nothing.
      if (!mounted) return;
      switch (resolution) {
        case OwnCylinder(:final equipmentId, :final tag):
          final item = await ref
              .read(equipmentRepositoryProvider)
              .getEquipmentById(equipmentId);
          if (!mounted) return;
          // A fill the tag carries joins the history first, so a newer one
          // is the mix used below (spec section 11).
          await importTagFill(ref, tag: tag, equipmentId: equipmentId);
          if (!mounted) return;
          final fills = await ref
              .read(cylinderFillRepositoryProvider)
              .getForCylinder(
                passportId: tag.passportId,
                equipmentId: equipmentId,
              );
          if (!mounted || choice != _specChoice) return;
          // The passport lookup found it, but the row is gone (deleted on
          // another device): say so rather than do nothing.
          if (item == null) {
            throw StateError('Scanned cylinder $equipmentId has no row');
          }
          await _useOwnCylinder(
            item,
            fills,
            tag.passportId,
            choice,
            messenger,
            l10n,
          );
        case ForeignCylinder(:final tag):
          if (choice != _specChoice) return;
          final filled = _applyScannedSpec(
            passportId: tag.passportId,
            volumeL: tag.volumeL,
            workingPressureBar: tag.workingPressureBar?.toDouble(),
            material: tag.material,
            mix: tag.fill?.gasMix,
          );
          final name = tag.name ?? l10n.passport_foreign_defaultName;
          // A rental used before is recognised (issue #2650).
          final earlier = filled ? await _earlierUses(tag.passportId) : 0;
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                !filled
                    ? l10n.passport_foreign_noDetails
                    : earlier > 0
                    ? l10n.passport_scan_filledFromUsed(name, earlier)
                    : l10n.passport_scan_filledFrom(name),
              ),
            ),
          );
        case NotACylinderTag():
          messenger.showSnackBar(
            SnackBar(content: Text(l10n.passport_tag_linkInvalid)),
          );
      }
    } catch (e, stackTrace) {
      _log.error(
        'Failed to fill a tank from a scanned tag',
        error: e,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.passport_scan_openFailed)),
      );
    }
  }

  /// How many of the active diver's other dives used the cylinder whose
  /// passport id is [passportId] (issue #2650); this dive does not count.
  /// Zero when the lookup fails: the fill already happened, and a count is
  /// not worth reporting it as a failure.
  Future<int> _earlierUses(String passportId) async {
    try {
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      final dives = await ref
          .read(passportUsageRepositoryProvider)
          .usageFor(passportId, diverId: diverId, excludeDiveId: widget.diveId);
      return dives.length;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to count earlier uses of a cylinder',
        error: e,
        stackTrace: stackTrace,
      );
      return 0;
    }
  }

  /// The diver's own cylinder, scanned or picked, fills the tank with its
  /// spec, the mix of the newest of [fills] while the tank is still on air
  /// (issue #5509), and [passportId] (issue #2650), then goes to the host to
  /// join the dive's gear: a copy, never a link (`DiveTank.equipmentId`
  /// belongs to the transmitter registry). Throws what the host's gear add
  /// throws. Like its callers, it stops when a newer spec choice than
  /// [choice] comes in while it reads the pairing.
  Future<void> _useOwnCylinder(
    EquipmentItem item,
    List<CylinderFill> fills,
    String? passportId,
    int choice,
    ScaffoldMessengerState messenger,
    AppLocalizations l10n,
  ) async {
    final partner = await _twinPartnerOf(item);
    if (!mounted || choice != _specChoice) return;
    // A pair with a cylinder of unknown size has no volume to log, so it is
    // not offered; the pick is the cylinder alone.
    final pairOffered =
        partner != null && twinPairVolume(item, partner) != null;
    if (pairOffered) {
      final kind = await askTwinSetChoice(
        context,
        ref.read(unitFormatterProvider),
        picked: item,
        partner: partner,
      );
      if (kind == null || !mounted || choice != _specChoice) return;
      if (kind == TwinSetChoice.twinSet) {
        await _useTwinSet(
          item,
          partner,
          fills,
          passportId,
          choice,
          messenger,
          l10n,
        );
        return;
      }
    }
    // A cylinder marked as a suit inflation bottle sets the tank's role to
    // match (issue #4243). The mark is a default for the pick, so a tank
    // already in that role is left alone and nothing else is unset.
    if (item.isSuitInflationCylinder && _role != TankRole.suitInflation) {
      setState(() => _role = TankRole.suitInflation);
      _notifyChange();
    }
    final filled = _applyScannedSpec(
      passportId: passportId,
      volumeL: item.volumeL,
      workingPressureBar: item.workingPressureBar,
      material: item.tankMaterial,
      mix: fills.isEmpty ? null : fills.first.gasMix,
    );
    // Doubles kept as one gear item (issue #4641) default the tank to the
    // Twin Set role the same way. It runs after the cylinders are named,
    // since naming one cylinder ends a linked pair's Twin Set (#4242). A
    // cylinder linked in a pair has just been asked about, and "this
    // cylinder alone" is the answer to keep.
    if (item.isWornAsTwinSet &&
        !item.isSuitInflationCylinder &&
        !pairOffered &&
        _role != TankRole.twinSet) {
      setState(() => _role = TankRole.twinSet);
      _notifyChange();
    }
    // The cylinder joins the dive's gear even when it records no spec.
    await widget.onOwnCylinderUsed?.call(item);
    if (filled) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.passport_scan_filledFrom(item.name))),
      );
    }
  }

  /// The cylinder [item] was paired with on the dive's day (issue #4242), or
  /// null when it was not paired then.
  Future<EquipmentItem?> _twinPartnerOf(EquipmentItem item) async {
    // Read once at pick time, straight from the repository: nothing here
    // watches the pairing.
    final pairing = await ref
        .read(cylinderPairingRepositoryProvider)
        .pairingOn(item.id, calendarDay(widget.diveDate ?? DateTime.now()));
    if (pairing == null) return null;
    return ref.read(equipmentItemProvider(pairing.partnerOf(item.id)).future);
  }

  /// Fills the tank as the twin set of [item] and [partner] (issue #4242):
  /// the Twin Set role, the pair's volume and lower working pressure, the
  /// picked cylinder's material and newest fill, both passports named, and
  /// both cylinders handed to the host for the dive's gear.
  Future<void> _useTwinSet(
    EquipmentItem item,
    EquipmentItem partner,
    List<CylinderFill> fills,
    String? passportId,
    int choice,
    ScaffoldMessengerState messenger,
    AppLocalizations l10n,
  ) async {
    final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
    final passports = ref.read(cylinderPassportRepositoryProvider);
    // Both cylinders need a passport id for each to count the dive.
    final pickedPassportId =
        passportId ??
        await passports.ensurePassportId(item.id, diverId: diverId);
    final partnerPassportId = await passports.ensurePassportId(
      partner.id,
      diverId: diverId,
    );
    if (!mounted || choice != _specChoice) return;
    setState(() => _role = TankRole.twinSet);
    _applyScannedSpec(
      passportId: pickedPassportId,
      twinPassportId: partnerPassportId,
      volumeL: twinPairVolume(item, partner),
      workingPressureBar: twinPairWorkingPressure(item, partner),
      material: item.tankMaterial,
      mix: fills.isEmpty ? null : fills.first.gasMix,
    );
    _notifyChange();
    await widget.onOwnCylinderUsed?.call(item);
    await widget.onOwnCylinderUsed?.call(partner);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          l10n.passport_scan_filledFrom(
            l10n.twinSet_pairNames(item.name, partner.name),
          ),
        ),
      ),
    );
  }

  /// Fills the spec fields (and the mix, when given and the tank is still on
  /// air) the way choosing a preset does, in the diver's units, and records
  /// [passportId], the cylinder they came from (issue #2650), then reports
  /// the tank. Returns false, changing only the passport id, when the source
  /// carries nothing to fill: a tag that carries only its identity must not
  /// clear the tank's preset.
  bool _applyScannedSpec({
    required String? passportId,
    String? twinPassportId,
    double? volumeL,
    double? workingPressureBar,
    TankMaterial? material,
    GasMix? mix,
  }) {
    final idChanged =
        passportId != _passportId || twinPassportId != _twinPassportId;
    setState(() => _nameCylinders(passportId, twin: twinPassportId));
    // The fill's mix only goes into a tank still on air, the new-tank
    // default. A computer logged what this tank breathed (issue #3021), and
    // a nitrox or trimix typed or imported is the diver's: the cylinder adds
    // its size, not an older or later fill (issue #5509).
    final fillMix =
        isComputerRecordedTank(widget.tank) || !_currentGasMix().isAir
        ? null
        : mix;
    // What the source carries, not what the tank takes: a fill kept out of
    // a nitrox tank is still more than the tag's identity.
    if (volumeL == null &&
        workingPressureBar == null &&
        material == null &&
        mix == null) {
      // Nothing to fill, but the tag still says which cylinder this is.
      if (idChanged) _notifyChange();
      return false;
    }
    final settings = ref.read(settingsProvider);
    final units = UnitFormatter(settings);
    // The cylinder after the scan: the tag's size where it gives one, the
    // tank's current size where it does not. In cubic feet the volume field
    // depends on both, so it is rewritten from these whenever either
    // changes; otherwise a new pressure would reread the old cuft figure as
    // a different water volume.
    final current = _metricSpecs();
    final liters = volumeL ?? current.volumeLiters;
    final pressureBar = workingPressureBar ?? current.workingPressureBar;
    final match = liters != null && pressureBar != null
        ? TankPresets.matchBySpecs(liters, pressureBar)
        : null;
    // The preset follows the size; a tag that leaves the size alone leaves it.
    final sizeChanged = volumeL != null || workingPressureBar != null;
    if (sizeChanged) _leftStoredPreset = true;
    setState(() {
      if (sizeChanged) {
        _selectedPreset = match == null
            ? null
            : TankPresetEntity.fromBuiltIn(match);
      }
      if (sizeChanged && liters != null) {
        if (settings.volumeUnit == VolumeUnit.cubicFeet) {
          // Gas capacity needs a pressure. With none, the field is in
          // liters, as _metricSpecs reads it, and a small bottle keeps its
          // two decimals there too (issue #4243).
          final hasPressure = pressureBar != null && pressureBar > 0;
          final value =
              match?.volumeCuft ??
              (hasPressure ? liters * pressureBar / 28.3168 : liters);
          _showVolume(
            formatRoundedForInput(
              value,
              hasPressure ? 1 : UnitFormatter.tankVolumeLiterDecimals(liters),
            ),
            liters,
          );
        } else {
          _showVolume(
            formatRoundedForInput(
              liters,
              UnitFormatter.tankVolumeLiterDecimals(liters),
            ),
            liters,
          );
        }
      }
      if (workingPressureBar != null) {
        _showWorkingPressure(
          formatRoundedForInput(units.convertPressure(workingPressureBar), 0),
          workingPressureBar,
        );
      }
      if (material != null) _material = material;
      if (fillMix != null) {
        _o2Controller.text = formatDecimalForInput(fillMix.o2);
        _heController.text = formatDecimalForInput(fillMix.he);
        _lastValidO2 = fillMix.o2;
        _lastValidHe = fillMix.he;
      }
    });
    _notifyChange();
    return true;
  }

  /// Names the cylinders the tank is: [passportId], and [twin] for the
  /// second cylinder of a twin set (issue #4242). Every pick, scan and
  /// preset goes through here, so the two ids change together, and a tank a
  /// twin set pick made is back gas again once its twin is gone. Only a tank
  /// that named a twin passport: doubles kept as one gear item keep the role
  /// the diver set. Call inside setState.
  void _nameCylinders(String? passportId, {String? twin}) {
    if (_twinPassportId != null && twin == null && _role == TankRole.twinSet) {
      _role = TankRole.backGas;
    }
    _passportId = passportId;
    _twinPassportId = twin;
  }

  void _applyPreset(TankPresetEntity preset) {
    _specChoice++;
    final settings = ref.read(settingsProvider);
    final units = UnitFormatter(settings);
    _prefillRegulatorFor(preset.name);

    setState(() {
      // A preset describes a size, not this cylinder (issue #2650).
      _nameCylinders(null);
      _selectedPreset = preset;
      // For volume: use cuft (gas capacity) for imperial, liters (water volume) for metric
      // This is because "tank size" in imperial is rated by gas capacity (e.g., AL80 = 80 cuft),
      // while metric uses physical water volume (e.g., 11.1L)
      _showVolume(
        settings.volumeUnit == VolumeUnit.cubicFeet
            ? formatRoundedForInput(preset.volumeCuft, 1)
            : formatRoundedForInput(
                preset.volumeLiters,
                UnitFormatter.tankVolumeLiterDecimals(preset.volumeLiters),
              ),
        preset.volumeLiters,
      );
      _showWorkingPressure(
        formatRoundedForInput(
          units.convertPressure(preset.workingPressureBar),
          0,
        ),
        preset.workingPressureBar,
      );
      // Don't overwrite startPressure with workingPressure — a tank's rated
      // pressure is its physical spec, not the actual fill pressure for a dive.
      // Profile data or user entry should set start pressure instead.
      _material = preset.material;
    });
    _notifyChange();
  }

  /// Puts [text] in the size field with [liters] behind it. A preset, a
  /// cylinder or a tag writes the size rounded, and the text may read as the
  /// stored size did; the exact value it came from must then stand behind
  /// it, not the stored one. Call inside setState.
  void _showVolume(String text, double liters) {
    _volumeController.text = text;
    _shownVolume = (text: text, value: liters);
  }

  /// [_showVolume] for the working pressure, [bar] behind [text].
  void _showWorkingPressure(String text, double bar) {
    _workingPressureController.text = text;
    _shownWorkingPressure = (text: text, value: bar);
  }

  /// Clears the selected preset when tank specs are manually modified
  void _clearPreset() {
    _leftStoredPreset = true;
    if (_selectedPreset != null) {
      setState(() => _selectedPreset = null);
    }
  }

  void _applyGasTemplate(GasTemplate template) =>
      _setGasMix(GasMix(o2: template.o2, he: template.he));

  /// Puts [mix] in the O2/He fields and reports the tank.
  void _setGasMix(GasMix mix) {
    setState(() {
      _o2Controller.text = formatDecimalForInput(mix.o2);
      _heController.text = formatDecimalForInput(mix.he);
      _lastValidO2 = mix.o2;
      _lastValidHe = mix.he;
    });
    _notifyChange();
  }
}

/// Small dialog that asks for a name for a new tank preset. Owns its text
/// controller so it is disposed cleanly after the dialog closes.
class _PresetNameDialog extends StatefulWidget {
  const _PresetNameDialog({this.initialName});

  final String? initialName;

  @override
  State<_PresetNameDialog> createState() => _PresetNameDialogState();
}

class _PresetNameDialogState extends State<_PresetNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.l10n.diveLog_tank_saveAsPreset_nameTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          hintText: context.l10n.diveLog_tank_saveAsPreset_nameHint,
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(context.l10n.common_action_save),
        ),
      ],
    );
  }
}
