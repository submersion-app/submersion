import 'package:flutter/foundation.dart';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_pose.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/trim_calculator/domain/trim_fixes.dart';
import 'package:submersion/features/trim_calculator/domain/trim_lead_row.dart';

export 'package:submersion/features/trim_calculator/domain/trim_fixes.dart'
    show kTrimTankShiftMaxM;

/// Builds the logged scene at a moment of the dive (null: the rest anchor).
typedef TrimSceneAt = TrimScene Function(int? timestamp);

/// The trim calculator's state (issue #5028): where the diver has moved each
/// element, the sides they gave them, the test items they added, the pose
/// and the moment of the dive. Nothing here is ever written anywhere; it
/// lives as long as the calculator shows one dive.
class TrimTryoutController extends ChangeNotifier {
  TrimTryoutController({
    required TrimSceneAt sceneAt,
    required this.openingTimestamp,
    List<TrimLeadRow>? seedLeadRows,
    double? modelLeadKg,
  }) : _sceneAt = sceneAt,
       _timestamp = openingTimestamp {
    _seed = seedLeadRows ?? TrimLeadRow.fromScene(sceneAt(openingTimestamp));
    _rows = [..._seed];
    _modelLeadKg = modelLeadKg ?? _total(_seed);
  }

  TrimSceneAt _sceneAt;
  TrimSceneAt get sceneAt => _sceneAt;
  final int? openingTimestamp;

  /// The rows the try-out starts from, and Reset returns to: given (From
  /// your gear, renewed with the rig) or the scene's logged weights (From a
  /// dive).
  late List<TrimLeadRow> _seed;

  /// The lead the buoyancy model already weighed: a change to the rows
  /// moves the model's net by the difference.
  late double _modelLeadKg;
  double get modelLeadKg => _modelLeadKg;
  late List<TrimLeadRow> _rows;
  int _nextRow = 0;
  int _nextTest = 0;

  int? _timestamp;
  TrimPose _pose = TrimPose.standard;
  Map<String, ({TrimSpot spot, TrimLateral lateral})> _moves = const {};
  List<TrimElement> _tests = const [];
  double _tankShiftM = 0;
  TrimScene? _scene;
  TrimResult? _result;
  ({double step, List<TrimFix> fixes})? _fixes;

  /// Where a tank may go.
  static const tankSpots = [
    TrimSpot.backTank,
    TrimSpot.sidemount,
    TrimSpot.stageClip,
  ];

  int? get timestamp => _timestamp;
  TrimPose get pose => _pose;

  /// How far back-mounted tanks are slid along the band, metres toward the
  /// feet.
  double get tankShiftM => _tankShiftM;

  /// Whether a tank sits on the back, for the tank height slider to move.
  bool get hasBackTank => scene.elements.any(_slides);

  static bool _slides(TrimElement e) =>
      e.kind == TrimElementKind.tank && e.spot == TrimSpot.backTank;

  /// Your lead, in order.
  List<TrimLeadRow> get leadRows => _rows;
  double get leadTotalKg => _total(_rows);

  static double _total(List<TrimLeadRow> rows) =>
      rows.fold(0.0, (sum, r) => sum + r.kg);

  /// The logged scene at [timestamp] with every move and test item applied.
  TrimScene get scene => _scene ??= _build();
  TrimResult get result => _result ??= scene.trimIn(_pose);

  /// What would level the diver now, lead moving in [leadStepKg]; worked
  /// out once per scene and pose, not on every frame of a drag.
  List<TrimFix> fixes(double leadStepKg) {
    final cached = _fixes;
    if (cached != null && cached.step == leadStepKg) return cached.fixes;
    final found = suggestTrimFixes(scene, _pose, leadStepKg: leadStepKg);
    _fixes = (step: leadStepKg, fixes: found);
    return found;
  }

  TrimScene _build() {
    final base = _sceneAt(_timestamp);
    final placed = [
      for (final e in base.elements)
        if (TrimLeadRow.standsFor(e))
          ...const <TrimElement>[]
        else if (_moves[e.id] case final m?)
          // Its drawing belongs where it was; moved, it shows as its chip.
          TrimElement(
            id: e.id,
            label: e.label,
            kind: e.kind,
            sinkKg: e.sinkKg,
            spot: m.spot,
            lateral: m.lateral,
            itemId: e.itemId,
            weightType: e.weightType,
            color: e.color,
            movableTo: e.movableTo,
            valveSinkKg: e.valveSinkKg,
          )
        else
          e,
      for (final r in _rows)
        if (r.kg > 0) r.toElement(),
      ..._tests,
    ];
    return base.copyWith(
      modelNetKg: base.modelNetKg - (leadTotalKg - _modelLeadKg),
      elements: _tankShiftM == 0
          ? placed
          : [
              for (final e in placed)
                _slides(e) ? e.copyWith(shiftM: _tankShiftM) : e,
            ],
    );
  }

  void _changed() {
    _scene = null;
    _result = null;
    _fixes = null;
    notifyListeners();
  }

  /// The piece picked in the panel or on a diver, by element id (issue
  /// #5249). It is not part of the try-out: picking changes no trim.
  String? get selectedId => _selectedId;
  String? _selectedId;

  /// Picks [id]; the same id again, or null, clears the pick. [fromStage]
  /// says the pick was made on a diver, so the panel brings its row into
  /// sight; a pick made on the row itself leaves the panel alone.
  void select(String? id, {bool fromStage = false}) {
    final next = id == _selectedId ? null : id;
    if (next == _selectedId) return;
    _selectedId = next;
    _selectedOnStage = fromStage && next != null;
    notifyListeners();
  }

  /// Whether the current pick was made on a diver.
  bool get selectedOnStage => _selectedOnStage;
  bool _selectedOnStage = false;

  /// Whether anything differs from where the try-out started, for Reset
  /// to have something to undo.
  bool get isChanged =>
      _moves.isNotEmpty ||
      _tests.isNotEmpty ||
      _tankShiftM != 0 ||
      _pose != TrimPose.standard ||
      _timestamp != openingTimestamp ||
      !_sameRows(_rows, _seed);

  static bool _sameRows(List<TrimLeadRow> a, List<TrimLeadRow> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id ||
          a[i].kg != b[i].kg ||
          a[i].spot != b[i].spot ||
          a[i].lateral != b[i].lateral) {
        return false;
      }
    }
    return true;
  }

  /// Makes [fix]'s change to the try-out (issue #5249): the same edit its
  /// result was worked out with, written back as rows. Lead landing on a
  /// pocket and side that already has a row joins it, else it gets a row
  /// of its own; a row left empty goes. Advice with no edit does nothing.
  void applyFix(TrimFix fix) {
    final edit = fix.edit;
    if (edit == null) return;
    final taken = [
      for (final r in _rows)
        if (edit.take[r.id] case final t?) r.copyWith(kg: r.kg - t) else r,
    ];
    final add = edit.add;
    final at = add == null
        ? -1
        : taken.indexWhere(
            (r) => r.spot == add.spot && r.lateral == add.lateral,
          );
    final placed = [
      for (final (i, r) in taken.indexed)
        i == at ? r.copyWith(kg: r.kg + add!.kg) : r,
      if (add != null && at < 0)
        TrimLeadRow(
          id: 'weight:new-${_nextRow++}',
          label: '',
          kg: add.kg,
          spot: add.spot,
          lateral: add.lateral,
        ),
    ];
    _rows = [
      for (final r in placed)
        if (r.kg > 1e-9) r,
    ];
    if (!_rows.any((r) => r.id == _selectedId) &&
        placed.any((r) => r.id == _selectedId)) {
      _selectedId = null;
    }
    if (edit.tankShiftM != 0) {
      _tankShiftM = (_tankShiftM + edit.tankShiftM).clamp(
        -kTrimTankShiftMaxM,
        kTrimTankShiftMaxM,
      );
    }
    _changed();
  }

  /// Only lead and test items move between spots: they are what a diver
  /// shifts to trim. Gear and cylinders stay where the dive had them (a
  /// back cylinder still slides on its band; see [setTankShift]).
  bool canMove(TrimElement e) =>
      _isWeight(e) && e.spot != TrimSpot.floatPoint && spotsFor(e).length > 1;

  /// Whether [e] may be carried half on each side: lead and test items can
  /// be split between two pockets; a piece of gear is on one side.
  bool canSplit(TrimElement e) => _isWeight(e);

  /// Lead rows and test items: lead built into gear follows the gear.
  static bool _isWeight(TrimElement e) =>
      TrimLeadRow.standsFor(e) || e.kind == TrimElementKind.test;

  /// The spots [e] may be dropped on: a tank's, gear's own (as the gear
  /// figure offers them), anywhere on the body for lead and test items.
  List<TrimSpot> spotsFor(TrimElement e) {
    if (e.spot == TrimSpot.floatPoint) return [e.spot];
    if (e.kind == TrimElementKind.tank) return tankSpots;
    if (e.movableTo case final spots?) {
      return spots.contains(e.spot) ? spots : [e.spot, ...spots];
    }
    return [
      for (final s in TrimSpot.values)
        if (s != TrimSpot.floatPoint) s,
    ];
  }

  TrimElement? _element(String id) {
    for (final e in scene.elements) {
      if (e.id == id) return e;
    }
    return null;
  }

  void move(String id, TrimSpot spot) {
    final e = _element(id);
    if (e == null || !canMove(e) || !spotsFor(e).contains(spot)) return;
    final lateral = spot.sided ? e.lateral : TrimLateral.centre;
    _set(e, spot, lateral);
  }

  /// On a sided spot: split, then left, then right, for lead and test
  /// items; left and right in turn for gear.
  void cycleSide(String id) {
    final e = _element(id);
    if (e == null || !e.spot.sided) return;
    final next = switch (e.lateral) {
      TrimLateral.centre => TrimLateral.left,
      TrimLateral.left => TrimLateral.right,
      TrimLateral.right => canSplit(e) ? TrimLateral.centre : TrimLateral.left,
    };
    _set(e, e.spot, next);
  }

  /// Puts [id] on [lateral] of its sided spot; splitting gear is ignored.
  void setSide(String id, TrimLateral lateral) {
    final e = _element(id);
    if (e == null || !e.spot.sided) return;
    if (lateral == TrimLateral.centre && !canSplit(e)) return;
    _set(e, e.spot, lateral);
  }

  void _set(TrimElement e, TrimSpot spot, TrimLateral lateral) {
    if (TrimLeadRow.standsFor(e)) {
      // Moved, it shows as its chip, not the drawing it was logged with.
      _setRow(
        e.id,
        (r) => r.copyWith(
          spot: spot,
          lateral: lateral,
          pieceIds: spot == r.spot && lateral == r.lateral
              ? r.pieceIds
              : const [],
        ),
      );
      return;
    }
    if (e.kind == TrimElementKind.test) {
      _tests = [
        for (final t in _tests)
          t.id == e.id ? t.copyWith(spot: spot, lateral: lateral) : t,
      ];
    } else {
      _moves = {..._moves, e.id: (spot: spot, lateral: lateral)};
    }
    _changed();
  }

  void _setRow(String id, TrimLeadRow Function(TrimLeadRow) change) {
    _rows = [
      for (final r in _rows)
        if (r.id == id) change(r) else r,
    ];
    _changed();
  }

  /// [id]'s weight, never below 0.
  void setLeadKg(String id, double kg) =>
      _setRow(id, (r) => r.copyWith(kg: kg < 0 ? 0 : kg));

  /// Moves [id] to [spot]; a spot with no sides carries it in the middle.
  /// Moved, it shows as its chip, not the drawing it was logged with.
  void setLeadSpot(String id, TrimSpot spot) => _setRow(
    id,
    (r) => r.copyWith(
      spot: spot,
      lateral: spot.sided ? r.lateral : TrimLateral.centre,
      pieceIds: spot == r.spot ? r.pieceIds : const [],
    ),
  );

  /// Puts [id] on [lateral]; centre splits it evenly on a sided spot.
  void setLeadSide(String id, TrimLateral lateral) => _setRow(
    id,
    (r) => r.copyWith(
      lateral: r.spot.sided ? lateral : TrimLateral.centre,
      pieceIds: lateral == r.lateral ? r.pieceIds : const [],
    ),
  );

  /// A new weight of 0, split between the hip pockets; its id.
  String addLeadRow() {
    final id = 'weight:new-${_nextRow++}';
    _rows = [
      ..._rows,
      TrimLeadRow(
        id: id,
        label: '',
        kg: 0,
        spot: TrimSpot.hipPockets,
        lateral: TrimLateral.centre,
      ),
    ];
    _changed();
    return id;
  }

  void removeLeadRow(String id) {
    if (_selectedId == id) _selectedId = null;
    _rows = [
      for (final r in _rows)
        if (r.id != id) r,
    ];
    _changed();
  }

  void removeTestItem(String id) {
    if (_selectedId == id) _selectedId = null;
    _tests = [
      for (final t in _tests)
        if (t.id != id) t,
    ];
    _changed();
  }

  /// A test item of [kg] named [name], at the waist.
  void addTestItem(String name, double kg) {
    _tests = [
      ..._tests,
      TrimElement(
        id: 'test:${_nextTest++}:$name',
        label: name,
        kind: TrimElementKind.test,
        sinkKg: kg,
        spot: TrimSpot.waist,
      ),
    ];
    _changed();
  }

  void setPose(TrimPose pose) {
    _pose = pose;
    _result = null;
    _fixes = null;
    notifyListeners();
  }

  /// Slides back-mounted tanks [m] along the band (toward the feet when
  /// positive), within [kTrimTankShiftMaxM].
  void setTankShift(double m) {
    _tankShiftM = m.clamp(-kTrimTankShiftMaxM, kTrimTankShiftMaxM);
    _changed();
  }

  /// Builds the scene from [sceneAt] now, whose model weighed
  /// [modelLeadKg] of the rows' lead, keeping every row, move, test item,
  /// pose and time: the rig changed (a cylinder, the water, the body, the
  /// model), not the diver's try-out. [seedLeadRows], when given, is what
  /// Reset returns to from now on: the lead the rig now suggests.
  void rebase(
    TrimSceneAt sceneAt, {
    required double modelLeadKg,
    List<TrimLeadRow>? seedLeadRows,
  }) {
    _sceneAt = sceneAt;
    _modelLeadKg = modelLeadKg;
    if (seedLeadRows != null) _seed = seedLeadRows;
    _changed();
  }

  void setTimestamp(int? timestamp) {
    _timestamp = timestamp;
    _changed();
  }

  void reset() {
    _selectedId = null;
    _rows = [..._seed];
    _moves = const {};
    _tests = const [];
    _tankShiftM = 0;
    _pose = TrimPose.standard;
    _timestamp = openingTimestamp;
    _changed();
  }
}
