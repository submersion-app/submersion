/// An import whose dives come from one dive computer, which the diver can
/// treat as a backup for this import (issue #6410): a dive merged into
/// another computer's then leaves out the cylinders only this one lists.
abstract interface class BackupComputerImportOption {
  /// The diver's choice for this import, else the computer's own setting.
  bool get treatsComputerAsBackup;

  /// Sets the choice for this import only; the computer's setting stays.
  set treatsComputerAsBackup(bool value);
}
