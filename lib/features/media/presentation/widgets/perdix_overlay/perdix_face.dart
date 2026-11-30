import 'package:flutter/material.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/theme/foreground_on.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/utils/unit_formatter_settings.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver.dart';

/// Perdix-style dive computer face. Pure presentation: renders one
/// [PerdixFaceData] snapshot with real-device layout and color conventions
/// (no Shearwater branding).
///
/// Layout mirrors the recreational Perdix screen: a large top row of
/// DEPTH | NDL | TIME, then MAX | TEMP | GAS, then CYL | CNS | PPO2. When
/// the sample carries a deco obligation the NDL cell becomes STOP (ceiling
/// rounded up to the next stop increment) and MAX becomes TTS, as on the
/// real device. Cells without data are omitted; empty rows collapse. On a
/// dive with two or more cylinders carrying pressure data, the CYL cell gives
/// way to a CYLINDERS row with every cylinder's pressure.
///
/// Every value sits on one line and shrinks to fit its cell rather than
/// wrapping, with its unit drawn small beside the number, as a dive computer
/// draws it.
class PerdixFace extends StatelessWidget {
  const PerdixFace({
    super.key,
    required this.data,
    required this.settings,
    this.width = defaultWidth,
    this.showDragHandle = false,
  });

  /// The face's width when none is given, in logical pixels.
  static const double defaultWidth = 300;

  final PerdixFaceData data;
  final UnitFormatterSettings settings;
  final double width;

  /// Draws a grabber bar above the readout. Set by [DraggablePerdixOverlay];
  /// nothing about the face is draggable on its own, so the affordance must
  /// not appear where the face is rendered statically.
  final bool showDragHandle;

  /// Identifies the grabber bar for tests.
  static const dragHandleKey = Key('perdix-face-drag-handle');

  /// Identifies the CYLINDERS heading for tests.
  static const cylinderHeadingKey = Key('perdix-face-cylinders');

  /// The face's width over a photo or video (#5142: was 300).
  static const defaultWidth = 248.0;

  static const perdixGreen = Color(0xFF35D43C);
  static const perdixYellow = Color(0xFFFFD83A);
  static const perdixRed = Color(0xFFFF4A3A);
  static const perdixCyan = Color(0xFF9ADCF0);
  static const _panelColor = Color(0x8C000000); // black at 55% opacity

  /// Pressure of a cylinder that is not being breathed: white at 60%.
  static const _dimmedValue = Color(0x99FFFFFF);

  /// A faint white line round the panel, so the face reads on bright,
  /// sunlit photos.
  static const _hairline = BorderSide(color: Color(0x2EFFFFFF), width: 0.5);

  /// Type sizes of the face. A dive computer screen at overlay size, so they
  /// sit off the app's type scale on purpose.
  static const _largeValueSize = 22.0;
  static const _valueSize = 13.0;
  static const _labelSize = 9.0;

  /// Share of its number's size a unit is drawn at.
  static const _unitScale = 0.55;

  static const _padding = EdgeInsets.fromLTRB(
    Spacing.s12,
    Spacing.s6,
    Spacing.s12,
    Spacing.s8,
  );

  /// Width and height of the grabber bar.
  static const _handleSize = Size(28, 3);

  @override
  Widget build(BuildContext context) {
    final units = UnitFormatter(settings);
    final styles = _FaceStyles.of(context);
    final rows = [
      _topRow(context, units, styles),
      _middleRow(context, units, styles),
      _bottomRow(context, units, styles),
    ].where((cells) => cells.isNotEmpty).toList();

    return Container(
      width: width,
      padding: _padding,
      decoration: BoxDecoration(
        color: _panelColor,
        borderRadius: BorderRadius.circular(Radii.r8),
        border: const Border.fromBorderSide(_hairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDragHandle) ...[
            Container(
              key: dragHandleKey,
              width: _handleSize.width,
              height: _handleSize.height,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(Radii.r2),
              ),
            ),
            const SizedBox(height: Spacing.s6),
          ],
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: Spacing.s6),
            _row(rows[i]),
          ],
          if (data.cylinders.isNotEmpty)
            ..._cylinderSection(context, units, styles),
        ],
      ),
    );
  }

  /// Every cylinder with pressure data under a CYLINDERS heading, three to a
  /// row, the breathed one's label inverted and the others' values dimmed
  /// (#5142). Each pressure carries its own label, so none reads as the
  /// breathed gas's when it is not (#4006).
  List<Widget> _cylinderSection(
    BuildContext context,
    UnitFormatter units,
    _FaceStyles styles,
  ) {
    final l10n = context.l10n;
    final anyActive = data.cylinders.any((c) => c.isActive);
    final cells = [
      for (final cylinder in data.cylinders)
        // Selected, so the breathed cylinder is not marked by colour alone.
        Semantics(
          selected: cylinder.isActive,
          child: _cellWith(
            _cylinderLabel(
              styles,
              _cylinderName(l10n, cylinder),
              active: cylinder.isActive,
            ),
            _pressure(
              styles,
              units,
              cylinder.pressureBar,
              anyActive && !cylinder.isActive ? _dimmedValue : Colors.white,
            ),
          ),
        ),
    ];
    return [
      const SizedBox(height: Spacing.s8),
      Container(
        key: cylinderHeadingKey,
        width: double.infinity,
        padding: const EdgeInsets.only(top: Spacing.s4),
        decoration: const BoxDecoration(border: Border(top: _hairline)),
        child: _fit(
          Text(
            l10n.media_perdixOverlay_labelCylinders,
            maxLines: 1,
            softWrap: false,
            style: styles.label,
          ),
        ),
      ),
      for (var i = 0; i < cells.length; i += 3) ...[
        const SizedBox(height: Spacing.s4),
        _row(cells.sublist(i, i + 3 > cells.length ? cells.length : i + 3)),
      ],
    ];
  }

  static String _cylinderName(
    AppLocalizations l10n,
    PerdixCylinderReading cylinder,
  ) {
    final name = switch (cylinder.kind) {
      PerdixCylinderKind.left => l10n.media_perdixOverlay_cylinderLeft,
      PerdixCylinderKind.right => l10n.media_perdixOverlay_cylinderRight,
      PerdixCylinderKind.oxygen => l10n.media_perdixOverlay_cylinderOxygen,
      PerdixCylinderKind.diluent => l10n.media_perdixOverlay_cylinderDiluent,
      PerdixCylinderKind.gas =>
        cylinder.gasLabel ?? l10n.media_perdixOverlay_labelTank,
      PerdixCylinderKind.unknown => l10n.media_perdixOverlay_labelTank,
    };
    final number = cylinder.duplicateNumber;
    return number == null ? name : '$name $number';
  }

  /// A cylinder's label; the breathed cylinder's is inverted.
  static Widget _cylinderLabel(
    _FaceStyles styles,
    String text, {
    required bool active,
  }) {
    if (!active) {
      return Text(text, maxLines: 1, softWrap: false, style: styles.label);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.s2),
      decoration: BoxDecoration(
        color: perdixCyan,
        borderRadius: BorderRadius.circular(Radii.r2),
      ),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        style: styles.label.copyWith(color: blackOrWhiteOn(perdixCyan)),
      ),
    );
  }

  /// Three equal columns with a gap between them; a short row keeps its
  /// cells where a full row would put them.
  static Widget _row(List<Widget> cells) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: Spacing.s8,
    children: [
      for (final cell in cells) Expanded(child: cell),
      for (var j = cells.length; j < 3; j++) const Expanded(child: SizedBox()),
    ],
  );

  List<Widget> _topRow(
    BuildContext context,
    UnitFormatter units,
    _FaceStyles styles,
  ) {
    final l10n = context.l10n;
    final ndlSeconds = data.ndlSeconds;
    final ceiling = data.ceilingMeters;
    return [
      _cell(
        styles,
        l10n.media_perdixOverlay_labelDepth,
        _value(
          styles,
          units.formatDepth(data.depthMeters ?? 0),
          Colors.white,
          large: true,
          unit: units.depthSymbol,
        ),
      ),
      if (data.inDeco && ceiling != null)
        _cell(
          styles,
          l10n.media_perdixOverlay_labelStop,
          _value(
            styles,
            units.formatDepth(_stopDepthMeters(ceiling), decimals: 0),
            perdixRed,
            large: true,
            unit: units.depthSymbol,
          ),
        )
      else if (ndlSeconds != null)
        _cell(
          styles,
          l10n.media_perdixOverlay_labelNdl,
          _value(
            styles,
            '${ndlSeconds ~/ 60}',
            _ndlColor(ndlSeconds),
            large: true,
          ),
        )
      else
        const SizedBox(),
      _cell(
        styles,
        l10n.media_perdixOverlay_labelTime,
        _value(
          styles,
          _formatMinSec(data.diveTimeSeconds),
          Colors.white,
          large: true,
        ),
      ),
    ];
  }

  List<Widget> _middleRow(
    BuildContext context,
    UnitFormatter units,
    _FaceStyles styles,
  ) {
    final l10n = context.l10n;
    final tts = data.ttsSeconds;
    final runningMax = data.runningMaxDepthMeters;
    return [
      if (data.inDeco && tts != null)
        _cell(
          styles,
          l10n.media_perdixOverlay_labelTts,
          _value(styles, '${tts ~/ 60}', Colors.white),
        )
      else if (!data.inDeco && runningMax != null)
        _cell(
          styles,
          l10n.media_perdixOverlay_labelMax,
          _value(
            styles,
            units.formatDepth(runningMax),
            Colors.white,
            unit: units.depthSymbol,
          ),
        ),
      if (data.temperatureCelsius != null)
        _cell(
          styles,
          l10n.media_perdixOverlay_labelTemp,
          _value(
            styles,
            units.formatTemperature(data.temperatureCelsius),
            Colors.white,
            unit: units.temperatureSymbol,
          ),
        ),
      if (data.gasLabel != null)
        _cell(
          styles,
          l10n.media_perdixOverlay_labelGas,
          _value(styles, data.gasLabel!, Colors.white),
        ),
    ];
  }

  List<Widget> _bottomRow(
    BuildContext context,
    UnitFormatter units,
    _FaceStyles styles,
  ) {
    final l10n = context.l10n;
    final cns = data.cnsPercent;
    final ppO2 = data.ppO2Bar;
    return [
      if (data.cylinders.isEmpty &&
          (data.tankPressureBar != null || data.tankPressureMissing))
        _cell(
          styles,
          l10n.media_perdixOverlay_labelTank,
          _pressure(styles, units, data.tankPressureBar, Colors.white),
        ),
      if (cns != null)
        _cell(
          styles,
          l10n.media_perdixOverlay_labelCns,
          _value(styles, '${cns.round()}%', _cnsColor(cns)),
        ),
      if (ppO2 != null)
        _cell(
          styles,
          l10n.media_perdixOverlay_labelPpo2,
          _value(styles, ppO2.toStringAsFixed(2), _ppO2Color(ppO2)),
        ),
    ];
  }

  /// A pressure with its unit drawn small; the formatter writes a space
  /// before the unit, which stays part of the unit span.
  static Widget _pressure(
    _FaceStyles styles,
    UnitFormatter units,
    double? bar,
    Color color,
  ) => _value(
    styles,
    units.formatPressure(bar),
    color,
    unit: ' ${units.pressureSymbol}',
  );

  /// Ceiling rounded UP to the next stop increment: 3 m metric, 10 ft
  /// imperial (matching real-device stop conventions).
  double _stopDepthMeters(double ceilingMeters) {
    if (settings.depthUnit == DepthUnit.feet) {
      const feetPerMeter = 3.280839895;
      final stopFeet = (ceilingMeters * feetPerMeter / 10).ceil() * 10;
      return stopFeet / feetPerMeter;
    }
    return ((ceilingMeters / 3).ceil() * 3).toDouble();
  }

  Color _ndlColor(int seconds) {
    if (seconds <= 0) return perdixRed;
    if (seconds <= 5 * 60) return perdixYellow;
    return perdixGreen;
  }

  Color _ppO2Color(double bar) {
    if (bar >= 1.6) return perdixRed;
    if (bar >= 1.4) return perdixYellow;
    return Colors.white;
  }

  Color _cnsColor(double percent) {
    if (percent >= 80) return perdixRed;
    if (percent >= 50) return perdixYellow;
    return Colors.white;
  }

  static String _formatMinSec(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  static Widget _cell(_FaceStyles styles, String label, Widget value) =>
      _cellWith(
        Text(label, maxLines: 1, softWrap: false, style: styles.label),
        value,
      );

  static Widget _cellWith(Widget label, Widget value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [_fit(label), _fit(value)],
    );
  }

  /// Keeps [child] on one line, shrinking it when it is wider than its cell.
  static Widget _fit(Widget child) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: child,
  );

  /// [text] as the unit formatter wrote it, with a trailing [unit] drawn at
  /// [_unitScale] of the number's size. The plain text stays exactly the
  /// formatter's, so it reads the same to a screen reader.
  static Widget _value(
    _FaceStyles styles,
    String text,
    Color color, {
    bool large = false,
    String? unit,
  }) {
    final style = (large ? styles.largeValue : styles.value).copyWith(
      color: color,
    );
    final splits =
        unit != null &&
        unit.isNotEmpty &&
        text.length > unit.length &&
        text.endsWith(unit);
    return Text.rich(
      splits
          ? TextSpan(
              children: [
                TextSpan(text: text.substring(0, text.length - unit.length)),
                TextSpan(
                  text: unit,
                  style: TextStyle(
                    fontSize: style.fontSize! * _unitScale,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            )
          : TextSpan(text: text),
      style: style,
      maxLines: 1,
      softWrap: false,
    );
  }
}

/// The face's text styles: the app's own font with fixed-width digits, so
/// the face looks the same on every platform and numbers do not shift
/// sideways as they tick during a video.
class _FaceStyles {
  const _FaceStyles({
    required this.label,
    required this.value,
    required this.largeValue,
  });

  factory _FaceStyles.of(BuildContext context) {
    final base = (Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
        .copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
          height: 1.1,
          letterSpacing: 0,
        );
    return _FaceStyles(
      label: base.copyWith(
        fontSize: PerdixFace._labelSize,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.6,
        color: PerdixFace.perdixCyan,
      ),
      value: base.copyWith(
        fontSize: PerdixFace._valueSize,
        fontWeight: FontWeight.w700,
      ),
      largeValue: base.copyWith(
        fontSize: PerdixFace._largeValueSize,
        fontWeight: FontWeight.w700,
        height: 1.05,
      ),
    );
  }

  final TextStyle label;
  final TextStyle value;
  final TextStyle largeValue;
}
