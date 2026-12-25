import 'dart:convert';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/first_day_of_week.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/coordinates/coordinate_format.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

typedef _Choice = ({
  String Function(AppSettings) read,
  AppSettings? Function(AppSettings, String) write,
});

/// The settings a view-only browser may choose for itself (issue #4165):
/// units, language and theme.
///
/// They are kept in this browser's preferences and laid over the diver's
/// settings, so the library's row is never written and an update cannot undo
/// them. Every other setting follows the library.
class ViewOnlySettingsOverlay {
  const ViewOnlySettingsOverlay(this._prefs);

  static const _key = 'view_only_settings';

  final SharedPreferences _prefs;

  static final Map<String, _Choice> _choices = {
    'depthUnit': _of(
      DepthUnit.values,
      (s) => s.depthUnit,
      (s, v) => s.copyWith(depthUnit: v),
    ),
    'temperatureUnit': _of(
      TemperatureUnit.values,
      (s) => s.temperatureUnit,
      (s, v) => s.copyWith(temperatureUnit: v),
    ),
    'pressureUnit': _of(
      PressureUnit.values,
      (s) => s.pressureUnit,
      (s, v) => s.copyWith(pressureUnit: v),
    ),
    'volumeUnit': _of(
      VolumeUnit.values,
      (s) => s.volumeUnit,
      (s, v) => s.copyWith(volumeUnit: v),
    ),
    'weightUnit': _of(
      WeightUnit.values,
      (s) => s.weightUnit,
      (s, v) => s.copyWith(weightUnit: v),
    ),
    'altitudeUnit': _of(
      AltitudeUnit.values,
      (s) => s.altitudeUnit,
      (s, v) => s.copyWith(altitudeUnit: v),
    ),
    'distanceUnit': _of(
      DistanceUnit.values,
      (s) => s.distanceUnit,
      (s, v) => s.copyWith(distanceUnit: v),
    ),
    'gasConsumptionDisplay': _of(
      GasConsumptionDisplay.values,
      (s) => s.gasConsumptionDisplay,
      (s, v) => s.copyWith(gasConsumptionDisplay: v),
    ),
    'coordinateFormat': _of(
      CoordinateFormat.values,
      (s) => s.coordinateFormat,
      (s, v) => s.copyWith(coordinateFormat: v),
    ),
    'timeFormat': _of(
      TimeFormat.values,
      (s) => s.timeFormat,
      (s, v) => s.copyWith(timeFormat: v),
    ),
    'dateFormat': _of(
      DateFormatPreference.values,
      (s) => s.dateFormat,
      (s, v) => s.copyWith(dateFormat: v),
    ),
    'firstDayOfWeek': _of(
      FirstDayOfWeek.values,
      (s) => s.firstDayOfWeek,
      (s, v) => s.copyWith(firstDayOfWeek: v),
    ),
    'themeMode': _of(
      ThemeMode.values,
      (s) => s.themeMode,
      (s, v) => s.copyWith(themeMode: v),
    ),
    'themePresetId': (
      read: (s) => s.themePresetId,
      write: (s, v) => s.copyWith(themePresetId: v),
    ),
    'locale': (read: (s) => s.locale, write: (s, v) => s.copyWith(locale: v)),
  };

  static _Choice _of<E extends Enum>(
    List<E> values,
    E Function(AppSettings) read,
    AppSettings Function(AppSettings, E) write,
  ) => (
    read: (s) => read(s).name,
    write: (s, name) {
      final value = values.asNameMap()[name];
      return value == null ? null : write(s, value);
    },
  );

  /// [settings] with this browser's choices over them.
  AppSettings over(AppSettings settings) {
    var shown = settings;
    for (final MapEntry(:key, :value) in _kept().entries) {
      shown = _choices[key]?.write(shown, value) ?? shown;
    }
    return shown;
  }

  /// Keeps the choices that differ between [previous] and [next].
  ///
  /// By what changed, not by what differs from the library: a unit chosen
  /// here stays when the library later moves to it and away again.
  Future<void> keep(AppSettings previous, AppSettings next) async {
    final changed = {
      for (final MapEntry(:key, :value) in _choices.entries)
        if (value.read(previous) != value.read(next)) key: value.read(next),
    };
    if (changed.isEmpty) return;
    await _prefs.setString(_key, jsonEncode({..._kept(), ...changed}));
  }

  /// Damaged choices are passed over: they must never keep the app from
  /// opening.
  Map<String, String> _kept() {
    try {
      final kept = jsonDecode(_prefs.getString(_key) ?? '{}');
      return {
        if (kept is Map<String, Object?>)
          for (final MapEntry(:key, :value) in kept.entries)
            if (value is String) key: value,
      };
    } on Object {
      return const {};
    }
  }
}
