part of 'tank_editor.dart';

/// The tank editor's surface supply row (issue #5753): a hose from the
/// surface is no cylinder, so the editor asks only for what a hose has.
extension _HoseRow on _TankEditorState {
  /// Whether this row is a hose: its role is Surface Supply and the editor
  /// shows that role. A template whose role the host hides (bulk edit's
  /// role by position) stays a cylinder, since per-position roles replace
  /// its own and its size still goes to every selected tank.
  bool get _isHose => widget.showRole && !_role.isCylinder;

  /// The tank a hose row reports: the hose's gas, role, name and
  /// regulators, and the computer identity it came with; none of a
  /// cylinder's data. The fields keep what was typed, so switching the role
  /// back within the edit restores it.
  DiveTank _hoseTank() => DiveTank(
    id: widget.tank.id,
    name: widget.tank.name,
    gasMix: _currentGasMix(),
    role: _role,
    roleSource: _role == widget.tank.role ? widget.tank.roleSource : null,
    order: widget.tank.order,
    computerId: widget.tank.computerId,
    sourceId: widget.tank.sourceId,
    sourceTankIndex: widget.tank.sourceTankIndex,
    sharedComputerIds: widget.tank.sharedComputerIds,
    usageDuration: widget.tank.usageDuration,
    hasPressureSeries: widget.tank.hasPressureSeries,
  ).withRegulators(_regulatorIds);
}
