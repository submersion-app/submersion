part of 'tank_editor.dart';

/// The tank editor's surface supply row (issue #5753): a hose from the
/// surface is no cylinder, so the editor asks only for what a hose has.
extension _HoseRow on _TankEditorState {
  /// Whether this row is a hose: its role is Surface Supply, the editor
  /// shows that role, and the host wants hose rows ([TankEditor.hoseAware]).
  /// A bulk template stays a cylinder either way, since its role applies
  /// only when ticked or is replaced by per-position roles, and its size
  /// still goes to every selected tank.
  bool get _isHose => widget.hoseAware && widget.showRole && !_role.isCylinder;

  /// Whether turning this row from [from] into [to] gives a cylinder back a
  /// trip slot another tank took while it was a hose: the hose carries its
  /// link until the save, but no longer counts as holding it
  /// ([tripCylinderIdsTakenFor]), so the slot may have gone meanwhile and
  /// two tanks must not share it.
  bool _regainsTakenSlot(TankRole from, TankRole to) {
    final link = widget.tank.tripCylinderId;
    return !from.isCylinder &&
        to.isCylinder &&
        link != null &&
        widget.takenTripCylinderIds.contains(link);
  }

  /// The header title with no host title: a hose by its role, not as a
  /// numbered cylinder.
  String get _numberOrRoleTitle => _isHose
      ? _role.localizedName(context.l10n)
      : context.l10n.diveLog_tank_title(widget.tankNumber);

  /// The tank a hose row reports: the hose's gas, role, name and
  /// regulators, and the computer identity it came with; none of a
  /// cylinder's data. The fields keep what was typed, so switching the role
  /// back within the edit restores it.
  ///
  /// The trip slot link is carried, not cleared: the page hands each report
  /// back, and a link change reads to the editor's didUpdateWidget as the
  /// page filling the row, which would reload every field from the hose and
  /// lose them. Saving a hose clears the link (the storage rule).
  DiveTank _hoseTank() => DiveTank(
    id: widget.tank.id,
    name: widget.tank.name,
    gasMix: _currentGasMix(),
    role: _role,
    roleSource: _role == widget.tank.role ? widget.tank.roleSource : null,
    order: widget.tank.order,
    tripCylinderId: widget.tank.tripCylinderId,
    // Carried so switching back restores it; saving a hose clears it too.
    fillCardId: widget.tank.fillCardId,
    fillCardFills: widget.tank.fillCardFills,
    computerId: widget.tank.computerId,
    sourceId: widget.tank.sourceId,
    sourceTankIndex: widget.tank.sourceTankIndex,
    sharedComputerIds: widget.tank.sharedComputerIds,
    usageDuration: widget.tank.usageDuration,
    hasPressureSeries: widget.tank.hasPressureSeries,
  ).withRegulators(_regulatorIds);
}
